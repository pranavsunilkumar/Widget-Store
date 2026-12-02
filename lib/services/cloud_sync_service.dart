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

/// Mirrors the local SQLite data (widgets, notebooks, notes) to the user's
/// account on the backend.
///
/// Rules that keep data safe:
///  * The backend copy is replaced by each push, so the app only pushes after
///    it has pulled successfully in this session. Local data is then always a
///    superset of the cloud copy, and deletions made here propagate.
///  * A pull never overwrites local rows (local wins); it only adds what is
///    missing.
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

  /// Notebooks every fresh install starts with (mirrors AppDatabase's seed).
  static final _defaultNotebooks = [
    Notebook(id: 'nb-general', name: 'General', color: 0xFF0061A4, iconKey: 'book', createdAt: DateTime.now()),
    Notebook(id: 'nb-science', name: 'Science', color: 0xFF2E7D32, iconKey: 'science', createdAt: DateTime.now()),
  ];

  /// Starts syncing for the signed-in user: one full sync now, then a push
  /// shortly after local changes and every 30 seconds (notes captured from
  /// other apps are written by a different isolate and are not observed).
  Future<void> start() async {
    _started = true;
    _periodic?.cancel();
    _periodic = Timer.periodic(const Duration(seconds: 30), (_) => schedulePush(delay: Duration.zero));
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
  /// notebooks. Only call after [flush] succeeded and [stop] was called.
  Future<void> clearLocalData() async {
    final db = (await AppDatabase.instance()).db;
    await db.transaction((txn) async {
      await txn.delete('notes');
      await txn.delete('widget_progress');
      await txn.delete('installed_widgets');
      await txn.delete('notebooks');
      for (final nb in _defaultNotebooks) {
        await txn.insert('notebooks', nb.toRow());
      }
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

  Future<void> _pull(ApiClient client) async {
    final response = await client.get('/api/sync/pull');
    if (response.statusCode != 200) throw ApiException.fromResponse(response);

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final notebooks = (data['notebooks'] as List).cast<Map<String, dynamic>>();
    final notes = (data['notes'] as List).cast<Map<String, dynamic>>();
    final widgets = (data['widgets'] as List).cast<Map<String, dynamic>>();
    if (notebooks.isEmpty && notes.isEmpty && widgets.isEmpty) return;

    final db = (await AppDatabase.instance()).db;
    await db.transaction((txn) async {
      final existing = await txn.query('notebooks', columns: ['id', 'name']);
      final knownIds = {for (final r in existing) r['id'] as String};
      final idByName = {for (final r in existing) (r['name'] as String).toLowerCase(): r['id'] as String};

      // Notebook names are unique locally, so a cloud notebook whose name
      // already exists here (created separately on another device) is merged
      // into the local one instead of being dropped with its notes.
      final localIdFor = <String, String>{};
      for (final n in notebooks) {
        final id = n['id'] as String;
        final name = n['name'] as String;
        if (knownIds.contains(id)) {
          localIdFor[id] = id;
        } else if (idByName.containsKey(name.toLowerCase())) {
          localIdFor[id] = idByName[name.toLowerCase()]!;
        } else {
          await txn.insert(
            'notebooks',
            {
              'id': id,
              'name': name,
              'color': n['color'],
              'icon_key': n['icon_key'],
              'created_at': n['created_at'],
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          knownIds.add(id);
          idByName[name.toLowerCase()] = id;
          localIdFor[id] = id;
        }
      }

      for (final n in notes) {
        final notebookId = localIdFor[n['notebook_id']];
        if (notebookId == null) continue;
        await txn.insert(
          'notes',
          {
            'id': n['id'],
            'notebook_id': notebookId,
            'title': n['title'],
            'content': n['content'],
            'raw_text': n['raw_text'],
            'summary': n['summary'],
            'source_app': n['source_app'],
            'created_at': n['created_at'],
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }

      for (final w in widgets) {
        await txn.insert(
          'installed_widgets',
          {
            'id': w['id'],
            'type': w['type'],
            'name': w['name'],
            'config': jsonEncode(w['config']),
            'placement': w['placement'],
            'enabled': w['enabled'] == true ? 1 : 0,
            'source_listing_id': w['source_listing_id'],
            'created_at': w['created_at'],
            'updated_at': w['updated_at'],
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
    await onLocalDataChanged?.call();
  }

  Future<void> _push(ApiClient client) async {
    final db = (await AppDatabase.instance()).db;
    final notebooks = await db.query('notebooks');
    final notes = await db.query('notes');
    final widgets = await db.query('installed_widgets');

    final payload = {
      'notebooks': [
        for (final n in notebooks)
          {
            'id': n['id'],
            'name': n['name'],
            'color': n['color'],
            'icon_key': n['icon_key'],
            'created_at': n['created_at'],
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
            'created_at': n['created_at'],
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
    };

    final response = await client.post('/api/sync/push', body: payload);
    if (response.statusCode != 200) throw ApiException.fromResponse(response);
  }

  static Map<String, Object?> _decodeConfig(String raw) {
    try {
      return Map<String, Object?>.from(jsonDecode(raw) as Map);
    } on FormatException {
      return {};
    }
  }
}
