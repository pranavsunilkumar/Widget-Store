import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/notebook.dart';
import 'seed_catalog.dart';

/// Owns the single SQLite database. Bump [_version] and add a step to
/// [_migrate] for every schema change; never edit an existing step.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static const _version = 3;

  /// `updated_at` of the built-in notebooks until a user edits them, so a
  /// real edit made anywhere always beats a fresh install's defaults.
  static final _neverEdited = DateTime.fromMillisecondsSinceEpoch(0);

  static AppDatabase? _instance;

  /// One connection per isolate. The main UI, overlay and capture sheet each
  /// run in their own isolate and open their own connection to the same file.
  static Future<AppDatabase> instance() async => _instance ??= await open();

  static Future<AppDatabase> open() async {
    final path = p.join(await getDatabasesPath(), 'widget_market.db');
    final db = await openDatabase(
      path,
      version: _version,
      singleInstance: true,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        // Several isolates write to this file; wait briefly instead of failing on a lock.
        await db.rawQuery('PRAGMA busy_timeout = 3000');
      },
      onCreate: (db, version) async {
        await _migrate(db, 0, version);
        await _seed(db);
      },
      onUpgrade: _migrate,
    );
    return AppDatabase._(db);
  }

  static Future<void> _migrate(Database db, int from, int to) async {
    await _migrateV1V2(db, from);
    if (from < 3) await _migrateV3(db);
  }

  /// v3: notebook styling, richer notes, editable notebook documents, Study
  /// Mode sessions, and the bookkeeping that sync v2 needs (per-row
  /// `updated_at`, a log of deletions, and sync cursors).
  static Future<void> _migrateV3(Database db) async {
    const notebookColumns = [
      "theme TEXT NOT NULL DEFAULT 'clean_light'",
      "texture TEXT NOT NULL DEFAULT 'plain'",
      "cover_type TEXT NOT NULL DEFAULT 'none'", // none | library | device | color
      'cover_ref TEXT', // library cover id, base64 JPEG for device covers, or a color value
      'updated_at INTEGER NOT NULL DEFAULT 0',
    ];
    const noteColumns = [
      "captured_via TEXT NOT NULL DEFAULT 'share'", // share | study | clipboard | manual
      'session_id TEXT',
      'content_hash TEXT',
      "summary_status TEXT NOT NULL DEFAULT 'done'", // pending | done | failed
      'included_in_notes INTEGER NOT NULL DEFAULT 1',
      'copied_at INTEGER',
      'updated_at INTEGER NOT NULL DEFAULT 0',
    ];
    for (final c in notebookColumns) {
      await db.execute('ALTER TABLE notebooks ADD COLUMN $c');
    }
    for (final c in noteColumns) {
      await db.execute('ALTER TABLE notes ADD COLUMN $c');
    }
    // Existing rows count as last edited when they were created. The two
    // default notebooks keep 0 so that a real edit made on any device wins.
    await db.execute("UPDATE notebooks SET updated_at = created_at WHERE id NOT IN ('nb-general', 'nb-science')");
    await db.execute('UPDATE notes SET updated_at = created_at');

    // One editable markdown document per notebook (the "Notes" view).
    await db.execute('''
      CREATE TABLE notebook_docs (
        notebook_id TEXT PRIMARY KEY REFERENCES notebooks(id) ON DELETE CASCADE,
        body TEXT NOT NULL DEFAULT '',
        tidied_through INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )''');

    // Study Mode sessions. Local only; not synced.
    await db.execute('''
      CREATE TABLE study_sessions (
        id TEXT PRIMARY KEY,
        notebook_id TEXT NOT NULL REFERENCES notebooks(id) ON DELETE CASCADE,
        state TEXT NOT NULL,
        capture_mode TEXT NOT NULL DEFAULT 'direct',
        started_at INTEGER NOT NULL,
        paused_at INTEGER,
        ended_at INTEGER,
        clip_count INTEGER NOT NULL DEFAULT 0
      )''');

    // Sync bookkeeping. Deletions are recorded by triggers so that no code
    // path that deletes a row can forget to tell the cloud about it.
    await db.execute('''
      CREATE TABLE sync_tombstones (
        kind TEXT NOT NULL,
        id TEXT NOT NULL,
        deleted_at INTEGER NOT NULL,
        PRIMARY KEY (kind, id)
      )''');
    await db.execute('CREATE TABLE sync_state (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    const nowMs = "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)";
    const kinds = {'notebooks': 'notebook', 'notes': 'note', 'installed_widgets': 'widget'};
    for (final e in kinds.entries) {
      await db.execute('''
        CREATE TRIGGER trg_${e.key}_deleted AFTER DELETE ON ${e.key}
        BEGIN
          INSERT OR REPLACE INTO sync_tombstones (kind, id, deleted_at) VALUES ('${e.value}', OLD.id, $nowMs);
        END''');
    }
  }

  static Future<void> _migrateV1V2(Database db, int from) async {
    if (from < 1) {
      final batch = db.batch()
        ..execute('''
          CREATE TABLE marketplace_listings (
            id TEXT PRIMARY KEY,
            type TEXT NOT NULL,
            name TEXT NOT NULL,
            description TEXT NOT NULL,
            author TEXT NOT NULL,
            source TEXT NOT NULL,
            config TEXT NOT NULL,
            tags TEXT NOT NULL,
            downloads INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL
          )''')
        ..execute('''
          CREATE TABLE installed_widgets (
            id TEXT PRIMARY KEY,
            type TEXT NOT NULL,
            name TEXT NOT NULL,
            config TEXT NOT NULL,
            placement TEXT NOT NULL,
            enabled INTEGER NOT NULL DEFAULT 1,
            source_listing_id TEXT,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL
          )''')
        ..execute('''
          CREATE TABLE notebooks (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL UNIQUE COLLATE NOCASE,
            color INTEGER NOT NULL,
            icon_key TEXT NOT NULL,
            created_at INTEGER NOT NULL
          )''')
        ..execute('''
          CREATE TABLE notes (
            id TEXT PRIMARY KEY,
            notebook_id TEXT NOT NULL REFERENCES notebooks(id) ON DELETE CASCADE,
            title TEXT NOT NULL,
            content TEXT NOT NULL,
            raw_text TEXT NOT NULL,
            summary TEXT,
            source_app TEXT,
            created_at INTEGER NOT NULL
          )''')
        ..execute('CREATE INDEX idx_notes_notebook ON notes(notebook_id, created_at)');
      await batch.commit(noResult: true);
    }
    if (from < 2) {
      // Runtime state that isn't part of a widget's shareable config
      // (checked steps, reminder bookkeeping).
      await db.execute('''
        CREATE TABLE widget_progress (
          widget_id TEXT PRIMARY KEY REFERENCES installed_widgets(id) ON DELETE CASCADE,
          data TEXT NOT NULL,
          updated_at INTEGER NOT NULL
        )''');
    }
  }

  static Future<void> _seed(Database db) async {
    final batch = db.batch();
    for (final listing in seedListings()) {
      batch.insert('marketplace_listings', listing.toRow());
    }
    final now = DateTime.now();
    for (final nb in [
      Notebook(id: 'nb-general', name: 'General', color: 0xFF0061A4, iconKey: 'book', createdAt: now, updatedAt: _neverEdited),
      Notebook(id: 'nb-science', name: 'Science', color: 0xFF2E7D32, iconKey: 'science', createdAt: now, updatedAt: _neverEdited),
    ]) {
      batch.insert('notebooks', nb.toRow());
    }
    await batch.commit(noResult: true);
  }
}
