import 'package:device_bridge/device_bridge.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/study_session.dart';
import '../../state/app_state.dart';
import '../../state/study_state.dart';

/// Opens the sheet that starts Study Mode (or moves it to another notebook).
Future<void> showStudyStartSheet(BuildContext context, {String? notebookId}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _StudyStartSheet(initialNotebookId: notebookId),
  );
}

class _StudyStartSheet extends StatefulWidget {
  const _StudyStartSheet({this.initialNotebookId});

  final String? initialNotebookId;

  @override
  State<_StudyStartSheet> createState() => _StudyStartSheetState();
}

class _StudyStartSheetState extends State<_StudyStartSheet> {
  String? _notebookId;
  CaptureMode _mode = CaptureMode.direct;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    final books = context.read<NotebooksState>().notebooks;
    final study = context.read<StudyState>();
    _notebookId = widget.initialNotebookId ?? study.session?.notebookId ?? (books.isEmpty ? null : books.first.id);
    study.lastMode().then((m) {
      if (mounted && study.session == null) setState(() => _mode = m);
    });
  }

  Future<void> _start() async {
    final id = _notebookId;
    if (id == null) return;
    setState(() => _starting = true);
    final navigator = Navigator.of(context);
    await context.read<StudyState>().start(id, _mode);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final books = context.watch<NotebooksState>().notebooks;
    final running = context.watch<StudyState>().running;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(running ? 'Study Mode is on' : 'Start Study Mode', style: text.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Clips you send to a notebook are saved to the notebook you pick below, '
                'and added to its Notes page.',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 16),
              Text('Notebook', style: text.titleSmall),
              const SizedBox(height: 8),
              if (books.isEmpty)
                const Text('Create a notebook first.')
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final b in books)
                      ChoiceChip(
                        avatar: CircleAvatar(backgroundColor: Color(b.color), radius: 8),
                        label: Text(b.name),
                        selected: b.id == _notebookId,
                        onSelected: (_) => setState(() => _notebookId = b.id),
                      ),
                  ],
                ),
              const SizedBox(height: 16),
              Text('When you send a clip', style: text.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<CaptureMode>(
                showSelectedIcon: false,
                segments: [for (final m in CaptureMode.values) ButtonSegment(value: m, label: Text(m.label))],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              const SizedBox(height: 6),
              Text(
                _mode == CaptureMode.direct
                    ? 'Saved straight away with a message and Undo.'
                    : 'You tap Save for each clip.',
                style: text.bodySmall,
              ),
              const SizedBox(height: 16),
              Card.outlined(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'How to capture: select text and tap "Send to Notebook" (or share to Widget Market). '
                    'To save something you already copied, tap "Capture clipboard" here or in the overlay. '
                    'Android does not let an app watch the clipboard in the background, so copying alone is not enough.',
                    style: text.bodySmall,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _notebookId == null || _starting ? null : _start,
                  icon: const Icon(Icons.school),
                  label: Text(running ? 'Switch to this notebook' : 'Start Study Mode'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Always visible while Study Mode runs, so capture is never silent without
/// a clear sign. Sits above the bottom navigation bar.
class StudyBanner extends StatelessWidget {
  const StudyBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final study = context.watch<StudyState>();
    final session = study.session;
    final notebook = study.notebook;
    if (session == null || notebook == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final paused = session.isPaused;
    return Material(
      color: paused ? scheme.surfaceContainerHigh : scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
        child: Row(
          children: [
            Icon(paused ? Icons.pause_circle_outline : Icons.fiber_manual_record,
                size: 14, color: paused ? scheme.outline : const Color(0xFF2E7D32)),
            const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                onTap: () => showStudyStartSheet(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      paused ? 'Study Mode paused' : 'Study Mode · ${notebook.name}',
                      style: Theme.of(context).textTheme.labelLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${study.clips} clip${study.clips == 1 ? '' : 's'}'
                      '${paused ? ' · not saving' : session.captureMode == CaptureMode.confirm ? ' · asking each time' : ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Capture clipboard',
              icon: const Icon(Icons.content_paste_go),
              onPressed: paused ? null : () => DeviceBridge.captureClipboard(),
            ),
            IconButton(
              tooltip: paused ? 'Resume' : 'Pause',
              icon: Icon(paused ? Icons.play_arrow : Icons.pause),
              onPressed: paused ? study.resume : study.pause,
            ),
            IconButton(tooltip: 'Stop Study Mode', icon: const Icon(Icons.stop_circle_outlined), onPressed: study.stop),
          ],
        ),
      ),
    );
  }
}
