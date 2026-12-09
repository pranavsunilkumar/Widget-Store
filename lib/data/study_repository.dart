import 'package:uuid/uuid.dart';

import '../models/study_session.dart';
import 'app_database.dart';

const _uuid = Uuid();

/// Study Mode sessions. At most one session is active or paused at a time.
class StudyRepository {
  StudyRepository(this._db);

  final AppDatabase _db;

  /// A session nobody has touched for this long is ended automatically, so a
  /// forgotten Study Mode cannot keep filing clips into a notebook all week.
  static const idleLimit = Duration(hours: 6);

  /// The running (active or paused) session, or null. Ends an idle one.
  Future<StudySession?> current() async {
    final rows = await _db.db.query(
      'study_sessions',
      where: "state IN ('active', 'paused')",
      orderBy: 'started_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final session = StudySession.fromRow(rows.first);

    final lastClip = await _db.db.rawQuery(
      'SELECT MAX(created_at) AS t FROM notes WHERE session_id = ?',
      [session.id],
    );
    final times = <int>[
      session.startedAt.millisecondsSinceEpoch,
      if (session.pausedAt != null) session.pausedAt!.millisecondsSinceEpoch,
      if (lastClip.first['t'] != null) lastClip.first['t'] as int,
    ];
    final lastActivity = DateTime.fromMillisecondsSinceEpoch(times.reduce((a, b) => a > b ? a : b));
    if (DateTime.now().difference(lastActivity) > idleLimit) {
      await stop(session.id);
      return null;
    }
    return session;
  }

  /// How many clips the session has saved (derived, so it can never drift).
  Future<int> clipCount(String sessionId) async {
    final rows = await _db.db.rawQuery('SELECT COUNT(*) AS c FROM notes WHERE session_id = ?', [sessionId]);
    return (rows.first['c'] as int?) ?? 0;
  }

  /// The capture mode of the most recent session, so the next one starts the
  /// way the user last chose.
  Future<CaptureMode> lastMode() async {
    final rows = await _db.db.query('study_sessions', columns: ['capture_mode'], orderBy: 'started_at DESC', limit: 1);
    return rows.isEmpty ? CaptureMode.direct : CaptureMode.fromId(rows.first['capture_mode'] as String?);
  }

  Future<StudySession> start(String notebookId, CaptureMode mode) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = _uuid.v4();
    await _db.db.transaction((txn) async {
      await txn.update(
        'study_sessions',
        {'state': StudySessionState.ended.name, 'ended_at': now},
        where: "state IN ('active', 'paused')",
      );
      await txn.insert('study_sessions', {
        'id': id,
        'notebook_id': notebookId,
        'state': StudySessionState.active.name,
        'capture_mode': mode.id,
        'started_at': now,
      });
    });
    return (await current())!;
  }

  Future<void> pause(String id) => _db.db.update(
        'study_sessions',
        {'state': StudySessionState.paused.name, 'paused_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<void> resume(String id) => _db.db.update(
        'study_sessions',
        {'state': StudySessionState.active.name, 'paused_at': null},
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<void> stop(String id) => _db.db.update(
        'study_sessions',
        {'state': StudySessionState.ended.name, 'ended_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [id],
      );

  /// Moves a running session to another notebook. Clips already saved stay put.
  Future<void> switchNotebook(String id, String notebookId) => _db.db.update(
        'study_sessions',
        {'notebook_id': notebookId},
        where: 'id = ?',
        whereArgs: [id],
      );
}
