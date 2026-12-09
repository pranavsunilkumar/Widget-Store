import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../data/repositories.dart';
import '../../models/notebook.dart';
import '../../services/ai_settings.dart';
import '../../services/note_processor.dart';
import '../../state/app_state.dart';
import '../../state/study_state.dart';
import '../notebook/markdown_lite.dart';
import '../notebook/notebook_style.dart';
import '../study/study_widgets.dart';
import 'ai_settings_screen.dart';
import 'note_screen.dart';
import 'notebook_editor_screen.dart';

enum _Tab { timeline, notes }

/// One notebook: a Timeline of captured clips and an editable Notes page.
///
/// Clips arrive from other isolates (the capture screen), so the screen looks
/// at the database every few seconds. The Notes page saves itself; when a clip
/// is appended while you are typing, your text and the new clip are merged
/// instead of one overwriting the other.
class NotebookWorkspaceScreen extends StatefulWidget {
  const NotebookWorkspaceScreen({super.key, required this.notebookId});

  final String notebookId;

  @override
  State<NotebookWorkspaceScreen> createState() => _NotebookWorkspaceScreenState();
}

class _NotebookWorkspaceScreenState extends State<NotebookWorkspaceScreen> {
  late final NotebookRepository _repo;
  final _controller = TextEditingController();

  _Tab _tab = _Tab.timeline;
  List<Note> _notes = [];
  NotebookDoc? _doc;
  bool _loaded = false;

  bool _editing = false;
  bool _dirty = false;
  bool _saving = false;
  bool _tidying = false;
  String _loadedBody = '';
  DateTime? _loadedAt;
  NotebookDoc? _conflict;

  Timer? _saveTimer;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _repo = context.read<NotebooksState>().repo;
    _reload();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _reload());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _saveTimer?.cancel();
    if (_dirty) {
      // Best effort: keep what was typed even if the screen is closed at once.
      unawaited(_saveMerged(_repo, widget.notebookId, _controller.text, _loadedBody, _loadedAt));
    }
    _controller.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ data

  Future<void> _reload() async {
    final notes = await _repo.notes(widget.notebookId);
    final doc = await _repo.doc(widget.notebookId);
    if (!mounted) return;
    setState(() {
      _notes = notes;
      _doc = doc;
      _loaded = true;
      // Show what changed elsewhere (a new clip, another device) unless the
      // user has unsaved typing, which is merged when it is saved.
      if (!_dirty && _conflict == null && doc?.updatedAt != _loadedAt) {
        _setText(doc?.body ?? '');
        _loadedBody = doc?.body ?? '';
        _loadedAt = doc?.updatedAt;
      }
    });
  }

  void _setText(String text) {
    final offset = _controller.selection.baseOffset;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset < 0 ? 0 : math.min(offset, text.length)),
    );
  }

  /// Saves [body]. If the stored page moved on since it was loaded, text that
  /// was only appended (new clips) is added to [body]; any other change is a
  /// conflict and null is returned. Returns the text that was saved.
  static Future<String?> _saveMerged(
    NotebookRepository repo,
    String notebookId,
    String body,
    String loadedBody,
    DateTime? loadedAt,
  ) async {
    var text = body;
    var base = loadedBody;
    var at = loadedAt;
    for (var i = 0; i < 3; i++) {
      if (await repo.saveDoc(notebookId, text, loadedUpdatedAt: at)) return text;
      final stored = await repo.doc(notebookId);
      if (stored == null) {
        at = null;
        continue;
      }
      final prefix = base.trimRight();
      if (!stored.body.startsWith(prefix)) return null;
      text = text.trimRight() + stored.body.substring(prefix.length);
      base = stored.body;
      at = stored.updatedAt;
    }
    return null;
  }

  void _onChanged(String _) {
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), _saveNow);
  }

  Future<void> _saveNow() async {
    if (_saving) {
      _saveTimer = Timer(const Duration(milliseconds: 400), _saveNow);
      return;
    }
    _saving = true;
    final body = _controller.text;
    try {
      final saved = await _saveMerged(_repo, widget.notebookId, body, _loadedBody, _loadedAt);
      if (!mounted) return;
      if (saved == null) {
        final stored = await _repo.doc(widget.notebookId);
        if (mounted) setState(() => _conflict = stored);
        return;
      }
      final doc = await _repo.doc(widget.notebookId);
      if (!mounted) return;
      setState(() {
        if (saved != body && _controller.text == body) _setText(saved);
        _loadedBody = saved;
        _loadedAt = doc?.updatedAt;
        _doc = doc;
        _dirty = _controller.text != saved;
      });
      if (_dirty) _onChanged('');
    } finally {
      _saving = false;
    }
  }

  Future<void> _flushSave() async {
    _saveTimer?.cancel();
    while (_saving) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (_dirty) await _saveNow();
  }

  // --------------------------------------------------------------- actions

  void _snack(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  Future<void> _toggleEditing() async {
    if (_editing) await _flushSave();
    if (mounted) setState(() => _editing = !_editing);
  }

  Future<void> _tidy() async {
    await _flushSave();
    final body = _controller.text.trim();
    if (body.isEmpty) {
      _snack('There is nothing on the page to tidy yet.');
      return;
    }
    setState(() => _tidying = true);
    String? tidied;
    String? error;
    var needsKey = false;
    try {
      final settings = await AiSettingsStore.load();
      needsKey = !settings.configured;
      tidied = await NoteProcessor(settings).tidy(body);
    } on TidyException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() => _tidying = false);
    if (tidied == null) {
      _snack(
        error ?? 'Could not tidy the page.',
        action: needsKey
            ? SnackBarAction(
                label: 'AI settings',
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AiSettingsScreen())),
              )
            : null,
      );
      return;
    }

    final apply = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tidied notes'),
        content: SizedBox(
          width: double.maxFinite,
          height: 380,
          child: SingleChildScrollView(child: MarkdownLite(tidied!)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Replace my page')),
        ],
      ),
    );
    if (apply != true || !mounted) return;

    final previous = body;
    final previousThrough = _doc?.tidiedThrough ?? 0;
    final newest = _notes.isEmpty ? 0 : _notes.map((n) => n.createdAt.millisecondsSinceEpoch).reduce(math.max);
    final ok = await _repo.saveDoc(widget.notebookId, tidied, loadedUpdatedAt: _loadedAt, tidiedThrough: newest);
    if (!mounted) return;
    if (!ok) {
      _snack('The page changed while tidying, so nothing was replaced. Try again.');
      await _reload();
      return;
    }
    final doc = await _repo.doc(widget.notebookId);
    if (!mounted) return;
    setState(() {
      _setText(tidied!);
      _loadedBody = tidied;
      _loadedAt = doc?.updatedAt;
      _doc = doc;
      _dirty = false;
    });
    _snack(
      'Notes tidied.',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          await _repo.saveDoc(widget.notebookId, previous, loadedUpdatedAt: null, tidiedThrough: previousThrough);
          if (!mounted) return;
          final restored = await _repo.doc(widget.notebookId);
          if (!mounted) return;
          setState(() {
            _setText(previous);
            _loadedBody = previous;
            _loadedAt = restored?.updatedAt;
            _doc = restored;
            _dirty = false;
          });
        },
      ),
    );
  }

  Future<void> _copyPage({required bool plain}) async {
    await _flushSave();
    final body = _controller.text.trim();
    if (body.isEmpty) {
      _snack('The page is empty.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: plain ? MarkdownLite.toPlainText(body) : body));
    if (mounted) _snack(plain ? 'Copied as plain text.' : 'Copied as Markdown.');
  }

  Future<void> _deleteNotebook(Notebook nb) async {
    final state = context.read<NotebooksState>();
    final navigator = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${nb.name}"?'),
        content: Text('This also deletes its ${_notes.length} clip(s) and its Notes page.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      _dirty = false; // nothing to save for a notebook that is going away
      await state.remove(nb.id);
      navigator.pop();
    }
  }

  Future<void> _deleteClip(Note note) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this clip?'),
        content: const Text('It is removed from the timeline. Text already on the Notes page stays there.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await _repo.deleteNote(note.id);
    if (!mounted) return;
    context.read<NotebooksState>().load();
    await _reload();
  }

  Future<void> _retrySummary(Note note) async {
    await _repo.updateNote(note.copyWith(summaryStatus: 'pending'));
    await _reload();
    if (mounted) unawaited(context.read<StudyState>().finishPendingSummaries());
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final nb = context.watch<NotebooksState>().byId(widget.notebookId);
    if (nb == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('This notebook was deleted.')));
    }
    final palette = NotebookPalette.of(nb.theme);
    final base = Theme.of(context);
    final scheme = ColorScheme.fromSeed(
      seedColor: Color(nb.color),
      brightness: palette.dark ? Brightness.dark : Brightness.light,
    );
    final themed = base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: palette.surface,
        foregroundColor: palette.onSurface,
        surfaceTintColor: Colors.transparent,
      ),
      textTheme: base.textTheme.apply(bodyColor: palette.onSurface, displayColor: palette.onSurface, fontFamily: palette.fontFamily),
    );

    return Theme(
      data: themed,
      child: Scaffold(
        appBar: AppBar(
          title: Text(nb.name, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: 'Study this notebook',
              icon: const Icon(Icons.school_outlined),
              onPressed: () => showStudyStartSheet(context, notebookId: nb.id),
            ),
            IconButton(
              tooltip: 'Edit notebook style',
              icon: const Icon(Icons.palette_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => NotebookEditorScreen(notebook: nb))),
            ),
            IconButton(tooltip: 'Delete notebook', icon: const Icon(Icons.delete_outline), onPressed: () => _deleteNotebook(nb)),
          ],
        ),
        body: Stack(
          children: [
            Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: TexturePainter(nb.texture, palette.ink)))),
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: SegmentedButton<_Tab>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: _Tab.timeline, icon: const Icon(Icons.timeline), label: Text('Timeline (${_notes.length})')),
                      const ButtonSegment(value: _Tab.notes, icon: Icon(Icons.article_outlined), label: Text('Notes')),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (s) async {
                      if (_tab == _Tab.notes) await _flushSave();
                      if (mounted) setState(() => _tab = s.first);
                    },
                  ),
                ),
                Expanded(
                  child: !_loaded
                      ? const Center(child: CircularProgressIndicator())
                      : (_tab == _Tab.timeline ? _timeline(nb, palette) : _notesPage(nb, palette)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------- timeline

  static String _dayLabel(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${months[d.month - 1]}${d.year == now.year ? '' : ' ${d.year}'}';
  }

  /// Notes newest first, with a header whenever the session or day changes.
  List<Object> _timelineItems() {
    String keyOf(Note n) => n.sessionId ?? 'day:${n.createdAt.year}-${n.createdAt.month}-${n.createdAt.day}';
    final counts = <String, int>{};
    for (final n in _notes) {
      counts[keyOf(n)] = (counts[keyOf(n)] ?? 0) + 1;
    }
    final items = <Object>[];
    String? current;
    for (final n in _notes) {
      final key = keyOf(n);
      if (key != current) {
        current = key;
        final c = counts[key]!;
        final label = '${n.sessionId != null ? 'Study session · ' : ''}${_dayLabel(n.createdAt)} · $c clip${c == 1 ? '' : 's'}';
        items.add(label);
      }
      items.add(n);
    }
    return items;
  }

  Widget _timeline(Notebook nb, NotebookPalette palette) {
    if (_notes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.inbox_outlined, size: 48, color: palette.muted),
              const SizedBox(height: 12),
              Text('No clips yet', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                'Select text in any app and tap "Send to Notebook", or start Study Mode to collect several in a row.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.muted),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => showStudyStartSheet(context, notebookId: nb.id),
                icon: const Icon(Icons.school),
                label: const Text('Start Study Mode'),
              ),
            ],
          ),
        ),
      );
    }
    final items = _timelineItems();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final item = items[i];
        if (item is String) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(2, 16, 2, 6),
            child: Text(item, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: palette.muted)),
          );
        }
        final note = item as Note;
        return _ClipCard(
          key: ValueKey(note.id),
          note: note,
          palette: palette,
          accent: Color(nb.color),
          onDelete: () => _deleteClip(note),
          onRetry: () => _retrySummary(note),
        );
      },
    );
  }

  // ------------------------------------------------------------ notes page

  Widget _notesPage(Notebook nb, NotebookPalette palette) {
    final through = _doc?.tidiedThrough ?? 0;
    final fresh = _notes.where((n) => n.createdAt.millisecondsSinceEpoch > through).length;
    final hasText = _controller.text.trim().isNotEmpty;

    return Column(
      children: [
        if (_conflict != null) _conflictBanner(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
          child: Row(
            children: [
              if (hasText && fresh > 0)
                Expanded(
                  child: Text(
                    '$fresh new clip${fresh == 1 ? '' : 's'} since the last tidy-up',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: palette.muted),
                  ),
                )
              else
                const Spacer(),
              if (_tidying)
                const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
              else
                TextButton.icon(
                  onPressed: hasText ? _tidy : null,
                  icon: const Icon(Icons.auto_awesome, size: 18),
                  label: const Text('Tidy up'),
                ),
              IconButton(
                tooltip: _editing ? 'Done editing' : 'Edit page',
                icon: Icon(_editing ? Icons.check : Icons.edit_outlined),
                onPressed: _toggleEditing,
              ),
              PopupMenuButton<bool>(
                tooltip: 'Copy or export',
                icon: const Icon(Icons.ios_share),
                onSelected: (plain) => _copyPage(plain: plain),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: false, child: Text('Copy as Markdown')),
                  PopupMenuItem(value: true, child: Text('Copy as plain text')),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _editing
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _controller,
                    onChanged: _onChanged,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    keyboardType: TextInputType.multiline,
                    style: TextStyle(fontFamily: palette.fontFamily, height: 1.45),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      hintText: 'Write your notes here. Clips you save are added at the bottom.',
                    ),
                  ),
                )
              : (!hasText
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.article_outlined, size: 48, color: palette.muted),
                            const SizedBox(height: 12),
                            Text('Your notes page is empty', style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 6),
                            Text(
                              'Every clip you save to this notebook is added here, and you can write on the page too.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: palette.muted),
                            ),
                            const SizedBox(height: 16),
                            OutlinedButton.icon(onPressed: _toggleEditing, icon: const Icon(Icons.edit_outlined), label: const Text('Start writing')),
                          ],
                        ),
                      ),
                    )
                  : SelectionArea(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                        child: MarkdownLite(_controller.text, fontFamily: palette.fontFamily, mutedColor: palette.muted),
                      ),
                    )),
        ),
      ],
    );
  }

  Widget _conflictBanner() {
    final stored = _conflict!;
    return MaterialBanner(
      content: const Text('This page was changed somewhere else while you were editing.'),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            _setText(stored.body);
            _loadedBody = stored.body;
            _loadedAt = stored.updatedAt;
            _dirty = false;
            _conflict = null;
          }),
          child: const Text('Use the other version'),
        ),
        TextButton(
          onPressed: () async {
            await _repo.saveDoc(widget.notebookId, _controller.text, loadedUpdatedAt: null);
            final doc = await _repo.doc(widget.notebookId);
            if (!mounted) return;
            setState(() {
              _loadedBody = _controller.text;
              _loadedAt = doc?.updatedAt;
              _dirty = false;
              _conflict = null;
            });
          },
          child: const Text('Keep mine'),
        ),
      ],
    );
  }
}

class _ClipCard extends StatefulWidget {
  const _ClipCard({super.key, required this.note, required this.palette, required this.accent, required this.onDelete, required this.onRetry});

  final Note note;
  final NotebookPalette palette;
  final Color accent;
  final VoidCallback onDelete;
  final VoidCallback onRetry;

  @override
  State<_ClipCard> createState() => _ClipCardState();
}

class _ClipCardState extends State<_ClipCard> {
  bool _open = false;

  static String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final n = widget.note;
    final p = widget.palette;
    final text = Theme.of(context).textTheme;
    final pending = n.summaryStatus == 'pending';
    final failed = n.summaryStatus == 'failed';
    final preview = n.summary ?? n.rawText;

    return Card(
      elevation: 0,
      color: p.card,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.ink.withValues(alpha: .6))),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(_hm(n.createdAt), style: text.labelLarge?.copyWith(fontWeight: FontWeight.bold)),
                  if (n.sourceApp != null) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: widget.accent.withValues(alpha: .16), borderRadius: BorderRadius.circular(8)),
                        child: Text(n.sourceApp!, style: text.labelSmall?.copyWith(color: widget.accent), overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (pending) Text('Summarizing…', style: text.labelSmall?.copyWith(color: p.muted, fontStyle: FontStyle.italic)),
                  if (failed) Text('Summary failed', style: text.labelSmall?.copyWith(color: Theme.of(context).colorScheme.error)),
                  Icon(_open ? Icons.expand_less : Icons.expand_more, size: 20, color: p.muted),
                ],
              ),
              const SizedBox(height: 6),
              if (!pending && n.title.isNotEmpty) Text(n.title, style: text.titleSmall),
              Text(preview, maxLines: _open ? null : 3, overflow: _open ? null : TextOverflow.ellipsis, style: text.bodyMedium),
              if (_open) ...[
                const SizedBox(height: 10),
                Text('ORIGINAL TEXT', style: text.labelSmall?.copyWith(color: p.muted, letterSpacing: 1)),
                const SizedBox(height: 4),
                SelectableText(n.rawText, style: text.bodySmall),
                const SizedBox(height: 4),
                Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: n.rawText));
                        if (context.mounted) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(const SnackBar(content: Text('Copied')));
                        }
                      },
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('Copy'),
                    ),
                    TextButton.icon(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NoteScreen(note: n))),
                      icon: const Icon(Icons.open_in_full, size: 16),
                      label: const Text('Open'),
                    ),
                    if (failed)
                      TextButton.icon(onPressed: widget.onRetry, icon: const Icon(Icons.refresh, size: 16), label: const Text('Retry summary')),
                    TextButton.icon(
                      onPressed: widget.onDelete,
                      icon: Icon(Icons.delete_outline, size: 16, color: Theme.of(context).colorScheme.error),
                      label: Text('Delete', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
