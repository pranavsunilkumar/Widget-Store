import 'package:flutter/foundation.dart';

import '../data/repositories.dart';
import 'ai_settings.dart';
import 'note_processor.dart';

/// Adds titles and summaries to clips that were saved instantly in Study Mode.
///
/// Saving never waits for the AI: a clip is stored first and summarised here
/// afterwards, one at a time, so a slow or failing request can only ever delay
/// a summary, never lose or block a clip.
class SummaryWorker {
  SummaryWorker(this._notebooks);

  final NotebookRepository _notebooks;
  bool _running = false;

  /// Summarises up to [batch] waiting clips. Returns how many were finished.
  Future<int> run({int batch = 5}) async {
    if (_running) return 0;
    _running = true;
    var done = 0;
    try {
      final pending = await _notebooks.pendingSummaries(limit: batch);
      if (pending.isEmpty) return 0;
      final processor = NoteProcessor(await AiSettingsStore.load());
      for (final note in pending) {
        final book = await _notebooks.byId(note.notebookId);
        if (book == null) continue;
        try {
          final r = await processor.process(
            note.rawText,
            notebooks: [book.name],
            defaultNotebook: book.name,
            autoRoute: false,
            summarize: true,
          );
          // Re-read: the user may have edited or deleted the clip meanwhile.
          final fresh = await _notebooks.noteById(note.id);
          if (fresh == null || fresh.summaryStatus != 'pending') continue;
          await _notebooks.updateNote(fresh.copyWith(
            title: r.title,
            content: r.markdown,
            summary: r.summary ?? fresh.summary,
            // AI configured but failed: keep the offline result and mark it
            // so the timeline can offer a retry.
            summaryStatus: r.aiError != null ? 'failed' : 'done',
          ));
          done++;
        } catch (e) {
          debugPrint('Summary failed for ${note.id}: $e');
        }
      }
    } finally {
      _running = false;
    }
    return done;
  }
}
