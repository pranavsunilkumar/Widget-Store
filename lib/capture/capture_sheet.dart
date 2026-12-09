import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_database.dart';
import '../data/repositories.dart';
import '../data/seed_catalog.dart';
import '../data/study_repository.dart';
import '../models/notebook.dart';
import '../models/study_session.dart';
import '../models/widget_type.dart';
import '../services/ai_settings.dart';
import '../services/note_processor.dart';
import '../services/study_capture.dart';
import '../services/study_notification.dart';

/// Processes captured text and saves it into a notebook.
///
/// When the AI (or keyword router) is confident the note is saved right away
/// and the sheet closes itself; otherwise the user confirms the notebook.
class CaptureSheet extends StatefulWidget {
  const CaptureSheet({super.key, required this.text, required this.onDone, this.sourceApp, this.fromClipboard = false});

  final String text;
  final String? sourceApp;

  /// True when [text] was read from the clipboard by the "Capture clipboard" button.
  final bool fromClipboard;

  /// Called with true when a note was saved.
  final ValueChanged<bool> onDone;

  @override
  State<CaptureSheet> createState() => _CaptureSheetState();
}

enum _Phase { processing, confirm, saved, error, studyConfirm, studySaved, skipped }

class _CaptureSheetState extends State<CaptureSheet> {
  _Phase _phase = _Phase.processing;
  late NotebookRepository _notebooks;
  List<Notebook> _books = [];
  ProcessedNote? _result;
  String? _selectedBook;
  Note? _saved;
  String? _savedBlock;
  String? _error;
  Timer? _autoClose;

  // Study Mode
  StudySession? _session;
  Notebook? _target;
  StudyCapture? _study;
  ClipResult? _clip;
  int _clipCount = 0;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _autoClose?.cancel();
    super.dispose();
  }

  Future<void> _run() async {
    try {
      final db = await AppDatabase.instance();
      _notebooks = NotebookRepository(db);
      _books = await _notebooks.all();
      if (_books.isEmpty) {
        await _notebooks.create('General', color: 0xFF0061A4);
        _books = await _notebooks.all();
      }

      // Study Mode: clips go to the session's notebook, no routing, no AI wait.
      final session = await StudyRepository(db).current();
      if (session != null && session.isActive) {
        final target = await _notebooks.byId(session.notebookId);
        if (target != null) {
          _session = session;
          _target = target;
          _study = StudyCapture(_notebooks);
          if (session.captureMode == CaptureMode.direct) {
            await _studySave();
          } else {
            final reason = StudyCapture.skipReason(widget.text);
            if (reason != null) {
              _clip = ClipResult.skipped(reason);
              _closeLater(const Duration(seconds: 3));
              if (mounted) setState(() => _phase = _Phase.skipped);
            } else if (mounted) {
              setState(() => _phase = _Phase.studyConfirm);
            }
          }
          return;
        }
      }

      // Settings come from the user's first active Text Capture widget.
      final widgets = await WidgetRepository(db).all();
      final capture = widgets.where((w) => w.enabled && w.type == WidgetType.textNotebook).firstOrNull;
      final cfg = capture?.config ?? defaultConfigs[WidgetType.textNotebook]!;

      final processor = NoteProcessor(await AiSettingsStore.load());
      final result = await processor.process(
        widget.text,
        notebooks: [for (final b in _books) b.name],
        defaultNotebook: cfg['defaultNotebook'] as String? ?? 'General',
        autoRoute: cfg['autoRoute'] != false,
        summarize: cfg['summarize'] != false,
      );
      if (!mounted) return;
      _result = result;
      _selectedBook = result.notebook;
      if (result.confident) {
        await _save();
      } else {
        setState(() => _phase = _Phase.confirm);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _phase = _Phase.error;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _save() async {
    final r = _result!;
    final book = _books.firstWhere((b) => b.name == _selectedBook, orElse: () => _books.first);
    final terms = r.entities.isEmpty ? '' : '\n\n**Key terms:** ${r.entities.join(', ')}';
    _saved = await _notebooks.addNote(
      notebookId: book.id,
      title: r.title,
      content: '${r.markdown}$terms',
      rawText: widget.text,
      summary: r.summary,
      sourceApp: widget.sourceApp,
      capturedVia: widget.fromClipboard ? CaptureVia.clipboard : CaptureVia.share,
    );
    // Every clip also goes onto the notebook's editable Notes page.
    _savedBlock = StudyCapture.docBlock(widget.text, widget.sourceApp, DateTime.now());
    await _notebooks.appendToDoc(book.id, _savedBlock!);
    if (!mounted) return;
    setState(() => _phase = _Phase.saved);
    _autoClose = Timer(const Duration(seconds: 3), () => widget.onDone(true));
  }

  void _closeLater(Duration after) {
    _autoClose?.cancel();
    _autoClose = Timer(after, () => widget.onDone(_clip?.saved ?? false));
  }

  /// Saves the clip into the Study Mode notebook and shows the result.
  Future<void> _studySave() async {
    final session = _session!;
    final target = _target!;
    final result = await _study!.save(
      session,
      widget.text,
      sourceApp: widget.sourceApp,
      via: widget.fromClipboard ? CaptureVia.clipboard : CaptureVia.study,
    );
    _clip = result;
    if (result.saved) {
      _clipCount = await StudyRepository((await AppDatabase.instance())).clipCount(session.id);
      await StudyNotification.show(session, target.name, _clipCount);
    }
    if (!mounted) return;
    setState(() => _phase = result.saved ? _Phase.studySaved : _Phase.skipped);
    _closeLater(Duration(seconds: result.saved ? 3 : 4));
  }

  Future<void> _studyUndo() async {
    _autoClose?.cancel();
    final clip = _clip;
    if (clip != null) {
      await _study!.undo(clip);
      final count = await StudyRepository((await AppDatabase.instance())).clipCount(_session!.id);
      await StudyNotification.show(_session!, _target!.name, count);
    }
    widget.onDone(false);
  }

  /// Takes the last saved clip back out, including its line on the Notes page.
  Future<void> _removeSaved() async {
    final saved = _saved;
    if (saved == null) return;
    await _notebooks.deleteNote(saved.id);
    if (_savedBlock != null) await _notebooks.removeFromDocTail(saved.notebookId, _savedBlock!);
    _saved = null;
    _savedBlock = null;
  }

  Future<void> _changeNotebook() async {
    _autoClose?.cancel();
    await _removeSaved();
    setState(() => _phase = _Phase.confirm);
  }

  Future<void> _undo() async {
    _autoClose?.cancel();
    await _removeSaved();
    widget.onDone(false);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        child: switch (_phase) {
          _Phase.processing => Row(
              children: [
                const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
                const SizedBox(width: 16),
                Expanded(child: Text('Organizing your note…', style: text.titleMedium)),
              ],
            ),
          _Phase.error => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Could not save the note', style: text.titleMedium),
                const SizedBox(height: 8),
                Text(_error ?? ''),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(onPressed: () => widget.onDone(false), child: const Text('Close')),
                ),
              ],
            ),
          _Phase.saved => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.check_circle, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Saved to $_selectedBook', style: text.titleMedium)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(_result!.title, style: text.bodyLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
                if (_result!.summary != null)
                  Text(_result!.summary!, style: text.bodyMedium, maxLines: 3, overflow: TextOverflow.ellipsis),
                if (_result!.aiError != null) _AiFallbackNote(_result!.aiError!),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: _undo, child: const Text('Undo')),
                    TextButton(onPressed: _changeNotebook, child: const Text('Change notebook')),
                    FilledButton(onPressed: () => widget.onDone(true), child: const Text('Done')),
                  ],
                ),
              ],
            ),
          _Phase.studySaved => Row(
              children: [
                Icon(Icons.check_circle, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Saved to ${_target!.name} · $_clipCount',
                    style: text.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(onPressed: _studyUndo, child: const Text('Undo')),
              ],
            ),
          _Phase.skipped => Row(
              children: [
                Icon(Icons.info_outline, color: Theme.of(context).colorScheme.tertiary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Not saved: ${_clip?.skipReason ?? 'nothing to save'}', style: text.titleMedium),
                ),
                TextButton(onPressed: () => widget.onDone(false), child: const Text('Close')),
              ],
            ),
          _Phase.studyConfirm => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Save to ${_target!.name}?', style: text.titleMedium),
                const SizedBox(height: 4),
                Text('Study Mode is asking each time.', style: text.bodySmall),
                const SizedBox(height: 12),
                Container(
                  constraints: const BoxConstraints(maxHeight: 120),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SingleChildScrollView(child: Text(widget.text, style: text.bodySmall)),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => widget.onDone(false), child: const Text('Cancel')),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _studySave,
                      icon: const Icon(Icons.save_alt),
                      label: Text('Save to ${_target!.name}'),
                    ),
                  ],
                ),
              ],
            ),
          _Phase.confirm => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Which notebook?', style: text.titleMedium),
                const SizedBox(height: 4),
                Text(
                  _result!.usedAi ? 'Not sure where this belongs. Suggested: ${_result!.notebook}' : 'Pick a notebook for this note.',
                  style: text.bodyMedium,
                ),
                if (_result!.aiError != null) _AiFallbackNote(_result!.aiError!),
                const SizedBox(height: 12),
                Container(
                  constraints: const BoxConstraints(maxHeight: 120),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SingleChildScrollView(child: Text(widget.text, style: text.bodySmall)),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final b in _books)
                      ChoiceChip(
                        avatar: CircleAvatar(backgroundColor: Color(b.color), radius: 8),
                        label: Text(b.name),
                        selected: b.name == _selectedBook,
                        onSelected: (_) => setState(() => _selectedBook = b.name),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => widget.onDone(false), child: const Text('Cancel')),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _selectedBook == null ? null : _save,
                      icon: const Icon(Icons.save_alt),
                      label: const Text('Save'),
                    ),
                  ],
                ),
              ],
            ),
        },
      ),
    );
  }
}

class _AiFallbackNote extends StatelessWidget {
  const _AiFallbackNote(this.error);

  final String error;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        'AI unavailable, used offline sorting. ($error)',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
