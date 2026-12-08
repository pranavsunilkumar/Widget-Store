import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../data/api_client.dart';
import '../data/api_exception.dart';
import '../data/app_database.dart';
import '../models/notebook.dart';
import 'auth_service.dart';

/// What the profile screen shows about the last sync attempt.
class SyncStatus {
  const SyncStatus({this.syncing = false, this.lastSynced, this.error});

  final bool syncing;
  final DateTime? lastSynced;
  final String? error;
}

/// Syncs widgets, notebooks, notes and notebook documents with the user's
/// account on the backend (sync v2).
///
/// Rules:
///  * Every row has an `updated_at`; when the same row differs between this
///    device and the cloud, the newest edit wins.
///  * Deletions are recorded by database triggers in `sync_tombstones`, sent
///    on the next push, and applied to other devices on their next pull. A row
///    edited after it was deleted elsewhere survives the deletion.
///  * Pushes send only rows changed since the last successful push; pulls ask
///    only for changes since the last pull. Nothing is replaced wholesale, so
///    one device can never wipe another device's data.
class CloudSyncService {
  static final CloudSyncService _instance = CloudSyncService._internal();
  factory CloudSyncService() => _instance;
  CloudSyncService._internal();

  final ValueNotifier<SyncStatus> status = ValueNotifier(const SyncStatus());

  /// Set by main(); reloads the in-memory app state after the database was
  /// changed by a pull or by [clearLocalData].
  Future<void> Function()? onLocalDataChanged;

  Timer? _debounce;
  Timer? _periodic;
  bool _started = false;
  bool _pulledThisSession = false;
  bool _busy = false;
  bool _runAgain = false;

  static const _tableForKind = {
    'notebook': 'notebooks',
    'note': 'notes',
    'widget': 'installed_widgets',
  };

  /// Notebooks every fresh install starts with (mirrors AppDatabase's seed).
  /// `updatedAt` 0 so a real edit made anywhere always wins over these.
  static final _defaultNotebooks = [
    Notebook(id: 'nb-general', name: 'General', color: 0xFF0061A4, iconKey: 'book', createdAt: DateTime.now(), updatedAt: DateTime.fromMillisecondsSinceEpoch(0)),
    Notebook(id: 'nb-science', name: 'Science', color: 0xFF2E7D32, iconKey: 'science', createdAt: DateTime.now(), updatedAt: DateTime.fromMillisecondsSinceEpoch(0)),
  ];

  /// Starts syncing for the signed-in user: one full sync now, then a sync
  /// every 30 seconds and a push shortly after local changes. Notes captured
  /// from other apps are written by a different isolate and are only noticed
  /// by the periodic sync.
  Future<void> start() async {
    _started = true;
    _periodic?.cancel();
    _periodic = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_started) _run(pull: true);
    });
    await sync();
  }

  /// Stops all background work and forgets the session. Call this before
  /// touching local data on logout so an emptied database is never pushed.
  void stop() {
    _started = false;
    _pulledThisSession = false;
    _debounce?.cancel();
    _periodic?.cancel();
    _debounce = null;
    _periodic = null;
    status.value = const SyncStatus();
  }

  /// Pushes soon, coalescing bursts of changes.
  void schedulePush({Duration delay = const Duration(seconds: 2)}) {
    if (!_started) return;
    _debounce?.cancel();
    _debounce = Timer(delay, () => _run(pull: !_pulledThisSession));
  }

  /// Pull then push. Returns an error message, or null on success.
  Future<String?> sync() => _run(pull: true);

  /// Makes sure the cloud copy is current (used right before logout).
  /// Returns an error message, or null if everything was uploaded.
  Future<String?> flush() async {
    for (var i = 0; i < 100 && _busy; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (_busy) return 'A sync is still running. Try again in a moment.';
    return _run(pull: !_pulledThisSession);
  }

  /// Deletes this account's data from the device, leaving the default
  /// notebooks, and forgets the sync position. Only call after [flush]
  /// succeeded and [stop] was called.
  Future<void> clearLocalData() async {
    final db = (await AppDatabase.instance()).db;
    await db.transaction((txn) async {
      await txn.delete('notes');
      await txn.delete('widget_progress');
      await txn.delete('installed_widgets');
      await txn.delete('notebooks'); // also clears notebook_docs and study_sessions
      for (final nb in _defaultNotebooks) {
        await txn.insert('notebooks', nb.toRow());
      }
      // The deletes above fired the tombstone triggers. They describe this
      // wipe, not something the next account did, so they must never be sent.
      await txn.delete('sync_tombstones');
      await txn.delete('sync_state');
    });
    await onLocalDataChanged?.call();
  }

  Future<String?> _run({required bool pull}) async {
    if (_busy) {
      _runAgain = true;
      return null;
    }
    _busy = true;
    status.value = SyncStatus(syncing: true, lastSynced: status.value.lastSynced);
    String? error;
    try {
      final token = await AuthService().getToken();
      if (token == null) throw const ApiException('Not signed in', statusCode: 401);
      final client = ApiClient(authToken: token);
      try {
        if (pull || !_pulledThisSession) {
          await _pull(client);
          _pulledThisSession = true;
        }
        await _push(client);
      } finally {
        client.dispose();
      }
      status.value = SyncStatus(lastSynced: DateTime.now());
    } catch (e) {
      final ex = ApiException.network(e);
      error = ex.isUnauthorized ? 'Session expired. Log out and log in again.' : ex.message;
      status.value = SyncStatus(lastSynced: status.value.lastSynced, error: error);
      debugPrint('Cloud sync failed: $error');
    } finally {
      _busy = false;
    }
    if (_runAgain) {
      _runAgain = false;
      schedulePush(delay: Duration.zero);
    }
    return error;
  }

  // ---------------------------------------------------------------- state

  static Future<String?> _getState(DatabaseExecutor db, String key) async {
    final rows = await db.query('sync_state', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  static Future<void> _setState(DatabaseExecutor db, String key, String value) =>
      db.insert('sync_state', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  static List<Map<String, dynamic>> _list(Object? v) => ((v as List?) ?? const []).cast<Map<String, dynamic>>();

  static int _updatedAt(Map<String, dynamic> row) => (row['updated_at'] as int?) ?? (row['created_at'] as int? ?? 0);

  // ----------------------------------------------------------------- pull

  Future<void> _pull(ApiClient client) async {
    final db = (await AppDatabase.instance()).db;
    final since = int.tryParse(await _getState(db, 'pull_cursor') ?? '') ?? 0;

    final response = await client.get('/api/sync/pull', queryParameters: {'since': '$since'});
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
    final data = jsonDecode(response.body) as Map<String, dynamic>;

    final changed = await _applyPull(db, data);
    if (changed) await onLocalDataChanged?.call();
  }

  /// Merges a pull response into the local database. Returns true if anything
  /// local changed. Each row is applied only if it is newer than the local one,
  /// and a row that fails (for example a name clash) is skipped, not fatal.
  Future<bool> _applyPull(Database db, Map<String, dynamic> data) async {
    var changed = false;
    await db.transaction((txn) async {
      final tombs = <String, int>{
        for (final t in await txn.query('sync_tombstones')) '${t['kind']}:${t['id']}': t['deleted_at'] as int,
      };

      // 1. Deletions made on other devices.
      for (final d in _list(data['deleted'])) {
        final table = _tableForKind[d['kind']];
        if (table == null) continue;
        final id = d['id'] as String;
        final rows = await txn.query(table, columns: ['updated_at'], where: 'id = ?', whereArgs: [id]);
        if (rows.isEmpty) continue;
        if ((rows.first['updated_at'] as int) > (d['deleted_at'] as int)) continue; // edited after the delete
        await txn.delete(table, where: 'id = ?', whereArgs: [id]);
        await txn.delete('sync_tombstones', where: 'kind = ? AND id = ?', whereArgs: [d['kind'], id]);
        changed = true;
      }

      // 2. Notebooks. A cloud notebook whose name already exists here (made
      // separately on another device) is merged into the local one; the
      // mapping is remembered so its notes still find their notebook.
      final localIdFor = <String, String>{};
      for (final n in _list(data['notebooks'])) {
        final id = n['id'] as String;
        final updated = _updatedAt(n);
        final local = await txn.query('notebooks', columns: ['updated_at'], where: 'id = ?', whereArgs: [id]);
        if (local.isEmpty) {
          final deletedAt = tombs['notebook:$id'];
          if (deletedAt != null && deletedAt >= updated) continue; // deleted here after this version
          final sameName = await txn.query('notebooks', columns: ['id'], where: 'name = ? COLLATE NOCASE', whereArgs: [n['name']]);
          if (sameName.isNotEmpty) {
            final localId = sameName.first['id'] as String;
            localIdFor[id] = localId;
            await _setState(txn, 'nbmap:$id', localId);
            continue;
          }
          await txn.insert('notebooks', _notebookRow(n, updated), conflictAlgorithm: ConflictAlgorithm.ignore);
          if (deletedAt != null) await txn.delete('sync_tombstones', where: 'kind = ? AND id = ?', whereArgs: ['notebook', id]);
          localIdFor[id] = id;
          changed = true;
        } else {
          localIdFor[id] = id;
          if (updated > (local.first['updated_at'] as int)) {
            try {
              await txn.update('notebooks', _notebookRow(n, updated)..remove('id'), where: 'id = ?', whereArgs: [id]);
              changed = true;
            } on DatabaseException catch (e) {
              debugPrint('Skipped notebook update from cloud: $e');
            }
          }
        }
      }

      Future<String?> localNotebook(String remoteId) async {
        final mapped = localIdFor[remoteId];
        if (mapped != null) return mapped;
        final saved = await _getState(txn, 'nbmap:$remoteId');
        if (saved != null) return saved;
        final exists = await txn.query('notebooks', columns: ['id'], where: 'id = ?', whereArgs: [remoteId]);
        return exists.isEmpty ? null : remoteId;
      }

      // 3. Notes.
      for (final n in _list(data['notes'])) {
        final notebookId = await localNotebook(n['notebook_id'] as String);
        if (notebookId == null) continue;
        final id = n['id'] as String;
        final updated = _updatedAt(n);
        final local = await txn.query('notes', columns: ['updated_at'], where: 'id = ?', whereArgs: [id]);
        if (local.isEmpty) {
          final deletedAt = tombs['note:$id'];
          if (deletedAt != null && deletedAt >= updated) continue;
          await txn.insert('notes', _noteRow(n, notebookId, updated), conflictAlgorithm: ConflictAlgorithm.ignore);
          if (deletedAt != null) await txn.delete('sync_tombstones', where: 'kind = ? AND id = ?', whereArgs: ['note', id]);
          changed = true;
        } else if (updated > (local.first['updated_at'] as int)) {
          await txn.update('notes', _noteRow(n, notebookId, updated)..remove('id'), where: 'id = ?', whereArgs: [id]);
          changed = true;
        }
      }

      // 4. Widgets.
      for (final w in _list(data['widgets'])) {
        final id = w['id'] as String;
        final updated = _updatedAt(w);
        final local = await txn.query('installed_widgets', columns: ['updated_at'], where: 'id = ?', whereArgs: [id]);
        if (local.isEmpty) {
          final deletedAt = tombs['widget:$id'];
          if (deletedAt != null && deletedAt >= updated) continue;
          await txn.insert('installed_widgets', _widgetRow(w), conflictAlgorithm: ConflictAlgorithm.ignore);
          if (deletedAt != null) await txn.delete('sync_tombstones', where: 'kind = ? AND id = ?', whereArgs: ['widget', id]);
          changed = true;
        } else if (updated > (local.first['updated_at'] as int)) {
          await txn.update('installed_widgets', _widgetRow(w)..remove('id'), where: 'id = ?', whereArgs: [id]);
          changed = true;
        }
      }

      // 5. Notebook documents (the editable Notes page).
      for (final d in _list(data['docs'])) {
        final notebookId = await localNotebook(d['notebook_id'] as String);
        if (notebookId == null) continue;
        final updated = d['updated_at'] as int;
        final local = await txn.query('notebook_docs', columns: ['updated_at'], where: 'notebook_id = ?', whereArgs: [notebookId]);
        if (local.isEmpty || updated > (local.first['updated_at'] as int)) {
          await txn.insert(
            'notebook_docs',
            {
              'notebook_id': notebookId,
              'body': d['body'],
              'tidied_through': d['tidied_through'] ?? 0,
              'updated_at': updated,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          changed = true;
        }
      }

      final cursor = data['cursor'];
      if (cursor is int) await _setState(txn, 'pull_cursor', '$cursor');
    });
    return changed;
  }

  static Map<String, Object?> _notebookRow(Map<String, dynamic> n, int updated) => {
        'id': n['id'],
        'name': n['name'],
        'color': n['color'],
        'icon_key': n['icon_key'],
        'theme': n['theme'] ?? 'clean_light',
        'texture': n['texture'] ?? 'plain',
        'cover_type': n['cover_type'] ?? 'none',
        'cover_ref': n['cover_ref'],
        'created_at': n['created_at'],
        'updated_at': updated,
      };

  static Map<String, Object?> _noteRow(Map<String, dynamic> n, String notebookId, int updated) => {
        'id': n['id'],
        'notebook_id': notebookId,
        'title': n['title'],
        'content': n['content'],
        'raw_text': n['raw_text'],
        'summary': n['summary'],
        'source_app': n['source_app'],
        'captured_via': n['captured_via'] ?? 'share',
        'session_id': n['session_id'],
        'content_hash': n['content_hash'],
        'summary_status': n['summary_status'] ?? 'done',
        'included_in_notes': n['included_in_notes'] == false ? 0 : 1,
        'copied_at': n['copied_at'],
        'created_at': n['created_at'],
        'updated_at': updated,
      };

  static Map<String, Object?> _widgetRow(Map<String, dynamic> w) => {
        'id': w['id'],
        'type': w['type'],
        'name': w['name'],
        'config': jsonEncode(w['config']),
        'placement': w['placement'],
        'enabled': w['enabled'] == true ? 1 : 0,
        'source_listing_id': w['source_listing_id'],
        'created_at': w['created_at'],
        'updated_at': w['updated_at'],
      };

  // ----------------------------------------------------------------- push

  Future<void> _push(ApiClient client) async {
    final db = (await AppDatabase.instance()).db;
    final cursor = int.tryParse(await _getState(db, 'push_cursor') ?? '') ?? 0;
    // Taken before reading, so a row edited while this push runs is sent
    // again next time instead of being missed.
    final startedAt = DateTime.now().millisecondsSinceEpoch;

    Future<List<Map<String, Object?>>> changedRows(String table) =>
        db.query(table, where: 'updated_at > ?', whereArgs: [cursor]);

    final notebooks = await changedRows('notebooks');
    final notes = await changedRows('notes');
    final widgets = await changedRows('installed_widgets');
    final docs = await changedRows('notebook_docs');
    final tombstones = await db.query('sync_tombstones');

    if (notebooks.isEmpty && notes.isEmpty && widgets.isEmpty && docs.isEmpty && tombstones.isEmpty) {
      await _setState(db, 'push_cursor', '${startedAt - 1}');
      return;
    }

    final payload = {
      'notebooks': [
        for (final n in notebooks)
          {
            'id': n['id'],
            'name': n['name'],
            'color': n['color'],
            'icon_key': n['icon_key'],
            'theme': n['theme'],
            'texture': n['texture'],
            'cover_type': n['cover_type'],
            'cover_ref': n['cover_ref'],
            'created_at': n['created_at'],
            'updated_at': n['updated_at'],
          },
      ],
      'notes': [
        for (final n in notes)
          {
            'id': n['id'],
            'notebook_id': n['notebook_id'],
            'title': n['title'],
            'content': n['content'],
            'raw_text': n['raw_text'],
            'summary': n['summary'],
            'source_app': n['source_app'],
            'captured_via': n['captured_via'],
            'session_id': n['session_id'],
            'content_hash': n['content_hash'],
            'summary_status': n['summary_status'],
            'included_in_notes': n['included_in_notes'] == 1,
            'copied_at': n['copied_at'],
            'created_at': n['created_at'],
            'updated_at': n['updated_at'],
          },
      ],
      'widgets': [
        for (final w in widgets)
          {
            'id': w['id'],
            'type': w['type'],
            'name': w['name'],
            'config': _decodeConfig(w['config'] as String),
            'placement': w['placement'],
            'enabled': w['enabled'] == 1,
            'source_listing_id': w['source_listing_id'],
            'created_at': w['created_at'],
            'updated_at': w['updated_at'],
          },
      ],
      'docs': [
        for (final d in docs)
          {
            'notebook_id': d['notebook_id'],
            'body': d['body'],
            'tidied_through': d['tidied_through'],
            'updated_at': d['updated_at'],
          },
      ],
      'deleted': [
        for (final t in tombstones) {'kind': t['kind'], 'id': t['id'], 'deleted_at': t['deleted_at']},
      ],
    };

    final response = await client.post('/api/sync/push', body: payload);
    if (response.statusCode != 200) throw ApiException.fromResponse(response);

    // Only now are the deletions acknowledged. A tombstone re-created with a
    // newer time while the request was in flight is kept.
    await db.transaction((txn) async {
      for (final t in tombstones) {
        await txn.delete(
          'sync_tombstones',
          where: 'kind = ? AND id = ? AND deleted_at = ?',
          whereArgs: [t['kind'], t['id'], t['deleted_at']],
        );
      }
      await _setState(txn, 'push_cursor', '${startedAt - 1}');
    });
  }

  static Map<String, Object?> _decodeConfig(String raw) {
    try {
      return Map<String, Object?>.from(jsonDecode(raw) as Map);
    } on FormatException {
      return {};
    }
  }
}
