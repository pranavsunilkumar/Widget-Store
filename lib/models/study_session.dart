enum StudySessionState { active, paused, ended;
  static StudySessionState fromName(String? n) =>
      StudySessionState.values.firstWhere((s) => s.name == n, orElse: () => StudySessionState.ended);
}

/// How clips are saved while Study Mode is active.
enum CaptureMode {
  /// Save straight into the notebook; show a toast with Undo.
  direct('direct', 'Direct'),

  /// Ask "Save to the notebook?" for every clip.
  confirm('confirm', 'Ask each time');

  const CaptureMode(this.id, this.label);
  final String id;
  final String label;

  static CaptureMode fromId(String? id) => CaptureMode.values.firstWhere((m) => m.id == id, orElse: () => CaptureMode.direct);
}

/// A period of Study Mode aimed at one notebook. Stored locally only.
class StudySession {
  const StudySession({
    required this.id,
    required this.notebookId,
    required this.state,
    required this.captureMode,
    required this.startedAt,
    this.pausedAt,
    this.endedAt,
  });

  final String id;
  final String notebookId;
  final StudySessionState state;
  final CaptureMode captureMode;
  final DateTime startedAt;
  final DateTime? pausedAt;
  final DateTime? endedAt;

  bool get isActive => state == StudySessionState.active;
  bool get isPaused => state == StudySessionState.paused;

  factory StudySession.fromRow(Map<String, Object?> row) => StudySession(
        id: row['id'] as String,
        notebookId: row['notebook_id'] as String,
        state: StudySessionState.fromName(row['state'] as String?),
        captureMode: CaptureMode.fromId(row['capture_mode'] as String?),
        startedAt: DateTime.fromMillisecondsSinceEpoch(row['started_at'] as int),
        pausedAt: row['paused_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(row['paused_at'] as int),
        endedAt: row['ended_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(row['ended_at'] as int),
      );
}
