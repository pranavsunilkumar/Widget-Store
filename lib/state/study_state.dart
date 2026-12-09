import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/repositories.dart';
import '../data/study_repository.dart';
import '../models/notebook.dart';
import '../models/study_session.dart';
import '../services/study_notification.dart';
import '../services/summary_worker.dart';

/// Study Mode as the app UI sees it. Clips arrive from other isolates (the
/// capture sheet, the overlay), so while a session runs this polls the
/// database every few seconds to keep the count honest.
class StudyState extends ChangeNotifier {
  StudyState(this._repo, this._notebooks, this._summaries);

  final StudyRepository _repo;
  final NotebookRepository _notebooks;
  final SummaryWorker _summaries;

  StudySession? session;
  Notebook? notebook;
  int clips = 0;
  Timer? _poll;

  bool get running => session != null;

  Future<void> refresh() async {
    final s = await _repo.current();
    session = s;
    notebook = s == null ? null : await _notebooks.byId(s.notebookId);
    clips = s == null ? 0 : await _repo.clipCount(s.id);
    if (s != null && notebook != null) {
      await StudyNotification.show(s, notebook!.name, clips);
      _poll ??= Timer.periodic(const Duration(seconds: 4), (_) => _tick());
    } else {
      _poll?.cancel();
      _poll = null;
      await StudyNotification.cancel();
    }
    notifyListeners();
  }

  Future<void> _tick() async {
    await refresh();
    // Fill in summaries for clips captured since the last look.
    if (running) unawaited(_summaries.run());
  }

  /// Summaries for clips left pending (for example after the session ended).
  Future<void> finishPendingSummaries() => _summaries.run();

  Future<CaptureMode> lastMode() => _repo.lastMode();

  Future<void> start(String notebookId, CaptureMode mode) async {
    await _repo.start(notebookId, mode);
    await refresh();
  }

  Future<void> pause() async {
    final s = session;
    if (s == null) return;
    await _repo.pause(s.id);
    await refresh();
  }

  Future<void> resume() async {
    final s = session;
    if (s == null) return;
    await _repo.resume(s.id);
    await refresh();
  }

  Future<void> stop() async {
    final s = session;
    if (s == null) return;
    await _repo.stop(s.id);
    await refresh();
  }

  Future<void> switchNotebook(String notebookId) async {
    final s = session;
    if (s == null) return;
    await _repo.switchNotebook(s.id, notebookId);
    await refresh();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }
}
