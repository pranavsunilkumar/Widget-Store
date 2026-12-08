/// Visual themes a notebook can use. `id` is what is stored and synced; an
/// id this app version does not know falls back to [NotebookTheme.cleanLight].
enum NotebookTheme {
  cleanLight('clean_light', 'Clean Light'),
  editorial('editorial', 'Editorial'),
  tactical('tactical', 'Tactical'),
  warmPaper('warm_paper', 'Warm Paper');

  const NotebookTheme(this.id, this.label);
  final String id;
  final String label;

  static NotebookTheme fromId(String? id) =>
      NotebookTheme.values.firstWhere((t) => t.id == id, orElse: () => NotebookTheme.cleanLight);
}

enum NotebookTexture {
  plain('plain', 'Plain'),
  ruled('ruled', 'Ruled'),
  dotGrid('dot_grid', 'Dot grid'),
  grain('grain', 'Grain');

  const NotebookTexture(this.id, this.label);
  final String id;
  final String label;

  static NotebookTexture fromId(String? id) =>
      NotebookTexture.values.firstWhere((t) => t.id == id, orElse: () => NotebookTexture.plain);
}

/// How a notebook's cover picture is stored in [Notebook.coverRef].
enum CoverType {
  none,
  library, // id of a built-in cover
  device, // base64 JPEG picked from the phone, already resized
  color; // ARGB int as a string

  static CoverType fromName(String? name) =>
      CoverType.values.firstWhere((t) => t.name == name, orElse: () => CoverType.none);
}

class Notebook {
  Notebook({
    required this.id,
    required this.name,
    required this.color,
    required this.iconKey,
    required this.createdAt,
    DateTime? updatedAt,
    this.theme = NotebookTheme.cleanLight,
    this.texture = NotebookTexture.plain,
    this.coverType = CoverType.none,
    this.coverRef,
    this.noteCount = 0,
  }) : updatedAt = updatedAt ?? createdAt;

  final String id;
  final String name;
  final int color;
  final String iconKey;
  final DateTime createdAt;

  /// Last edit, used to resolve conflicts between devices (newest wins).
  final DateTime updatedAt;
  final NotebookTheme theme;
  final NotebookTexture texture;
  final CoverType coverType;
  final String? coverRef;

  /// Populated by queries that join notes; not stored.
  final int noteCount;

  Notebook copyWith({
    String? name,
    int? color,
    String? iconKey,
    DateTime? updatedAt,
    NotebookTheme? theme,
    NotebookTexture? texture,
    CoverType? coverType,
    String? coverRef,
    bool clearCover = false,
  }) =>
      Notebook(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        iconKey: iconKey ?? this.iconKey,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        theme: theme ?? this.theme,
        texture: texture ?? this.texture,
        coverType: clearCover ? CoverType.none : (coverType ?? this.coverType),
        coverRef: clearCover ? null : (coverRef ?? this.coverRef),
        noteCount: noteCount,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'name': name,
        'color': color,
        'icon_key': iconKey,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'theme': theme.id,
        'texture': texture.id,
        'cover_type': coverType.name,
        'cover_ref': coverRef,
      };

  factory Notebook.fromRow(Map<String, Object?> row) => Notebook(
        id: row['id'] as String,
        name: row['name'] as String,
        color: row['color'] as int,
        iconKey: row['icon_key'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch((row['updated_at'] as int?) ?? (row['created_at'] as int)),
        theme: NotebookTheme.fromId(row['theme'] as String?),
        texture: NotebookTexture.fromId(row['texture'] as String?),
        coverType: CoverType.fromName(row['cover_type'] as String?),
        coverRef: row['cover_ref'] as String?,
        noteCount: (row['note_count'] as int?) ?? 0,
      );
}

/// How a note got into a notebook.
enum CaptureVia { share, study, clipboard, manual;
  static CaptureVia fromName(String? n) => CaptureVia.values.firstWhere((v) => v.name == n, orElse: () => CaptureVia.share);
}

/// A captured piece of text, stored as markdown after pre-processing.
class Note {
  Note({
    required this.id,
    required this.notebookId,
    required this.title,
    required this.content,
    required this.rawText,
    required this.createdAt,
    DateTime? updatedAt,
    this.summary,
    this.sourceApp,
    this.capturedVia = CaptureVia.share,
    this.sessionId,
    this.contentHash,
    this.summaryStatus = 'done',
    this.includedInNotes = true,
    this.copiedAt,
  }) : updatedAt = updatedAt ?? createdAt;

  final String id;
  final String notebookId;
  final String title;

  /// Structured markdown (headings, entities) produced by pre-processing.
  final String content;

  /// The original captured text, kept so it can be re-processed later.
  final String rawText;
  final String? summary;
  final String? sourceApp;
  final DateTime createdAt;
  final DateTime updatedAt;
  final CaptureVia capturedVia;

  /// Study Mode session this clip belongs to, if any.
  final String? sessionId;

  /// Hash of the normalized raw text, used to skip duplicate clips.
  final String? contentHash;

  /// `pending` while a background summary is still being produced.
  final String summaryStatus;

  /// False when the user hid the clip from the Notes view.
  final bool includedInNotes;
  final DateTime? copiedAt;

  Note copyWith({
    String? title,
    String? content,
    String? summary,
    String? summaryStatus,
    bool? includedInNotes,
    String? notebookId,
    DateTime? updatedAt,
  }) =>
      Note(
        id: id,
        notebookId: notebookId ?? this.notebookId,
        title: title ?? this.title,
        content: content ?? this.content,
        rawText: rawText,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        summary: summary ?? this.summary,
        sourceApp: sourceApp,
        capturedVia: capturedVia,
        sessionId: sessionId,
        contentHash: contentHash,
        summaryStatus: summaryStatus ?? this.summaryStatus,
        includedInNotes: includedInNotes ?? this.includedInNotes,
        copiedAt: copiedAt,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'notebook_id': notebookId,
        'title': title,
        'content': content,
        'raw_text': rawText,
        'summary': summary,
        'source_app': sourceApp,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'captured_via': capturedVia.name,
        'session_id': sessionId,
        'content_hash': contentHash,
        'summary_status': summaryStatus,
        'included_in_notes': includedInNotes ? 1 : 0,
        'copied_at': copiedAt?.millisecondsSinceEpoch,
      };

  factory Note.fromRow(Map<String, Object?> row) => Note(
        id: row['id'] as String,
        notebookId: row['notebook_id'] as String,
        title: row['title'] as String,
        content: row['content'] as String,
        rawText: row['raw_text'] as String,
        summary: row['summary'] as String?,
        sourceApp: row['source_app'] as String?,
        createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch((row['updated_at'] as int?) ?? (row['created_at'] as int)),
        capturedVia: CaptureVia.fromName(row['captured_via'] as String?),
        sessionId: row['session_id'] as String?,
        contentHash: row['content_hash'] as String?,
        summaryStatus: (row['summary_status'] as String?) ?? 'done',
        includedInNotes: ((row['included_in_notes'] as int?) ?? 1) == 1,
        copiedAt: row['copied_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(row['copied_at'] as int),
      );
}

/// The editable "Notes" page of a notebook: one markdown document.
class NotebookDoc {
  const NotebookDoc({
    required this.notebookId,
    required this.body,
    required this.updatedAt,
    this.tidiedThrough = 0,
  });

  final String notebookId;
  final String body;

  /// `created_at` (ms) of the newest clip already merged into [body] by
  /// "Tidy up"; clips after it are shown as new.
  final int tidiedThrough;
  final DateTime updatedAt;

  Map<String, Object?> toRow() => {
        'notebook_id': notebookId,
        'body': body,
        'tidied_through': tidiedThrough,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory NotebookDoc.fromRow(Map<String, Object?> row) => NotebookDoc(
        notebookId: row['notebook_id'] as String,
        body: row['body'] as String,
        tidiedThrough: (row['tidied_through'] as int?) ?? 0,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at'] as int),
      );
}
