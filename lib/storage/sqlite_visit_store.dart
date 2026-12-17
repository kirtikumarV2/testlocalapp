import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/visit.dart';
import 'visit_store.dart';

/// Durable SQLite implementation for mobile (Android/iOS) and FFI tests.
class SqliteVisitStore implements VisitStore {
  SqliteVisitStore({
    DatabaseFactory? factory,
    String? dbPath,
  })  : _factory = factory,
        _customDbPath = dbPath;

  static const _table = 'visits';
  static const _dbName = 'field_visits.db';
  static const _dbVersion = 1;

  final DatabaseFactory? _factory;
  final String? _customDbPath;
  Database? _db;

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('SqliteVisitStore.init() must be called before use.');
    }
    return db;
  }

  @override
  Future<void> init() async {
    if (_db != null && _db!.isOpen) return;

    final factory = _factory ?? databaseFactory;
    final path = _customDbPath ?? p.join(await factory.getDatabasesPath(), _dbName);

    _db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _dbVersion,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE $_table (
              id TEXT PRIMARY KEY,
              shop_name TEXT NOT NULL,
              outcome TEXT NOT NULL,
              note TEXT NOT NULL,
              photo_path TEXT,
              created_at INTEGER NOT NULL,
              sync_status TEXT NOT NULL,
              retry_count INTEGER NOT NULL DEFAULT 0,
              last_error TEXT,
              last_attempt_at INTEGER,
              synced_at INTEGER
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_visits_created_at ON $_table (created_at)',
          );
          await db.execute(
            'CREATE INDEX idx_visits_sync_status ON $_table (sync_status)',
          );
        },
      ),
    );
  }

  @override
  Future<void> upsert(Visit visit) async {
    await _database.insert(
      _table,
      visit.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<Visit>> listVisitsForDay(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final rows = await _database.query(
      _table,
      where: 'created_at >= ? AND created_at < ?',
      whereArgs: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
      orderBy: 'created_at DESC',
    );
    return rows.map(Visit.fromMap).toList();
  }

  @override
  Future<List<Visit>> listUnsyncedVisits() async {
    final rows = await _database.query(
      _table,
      where: 'sync_status IN (?, ?)',
      whereArgs: [SyncStatus.pending.name, SyncStatus.failed.name],
      orderBy: 'created_at ASC',
    );
    return rows.map(Visit.fromMap).toList();
  }

  @override
  Future<int> recoverStuckSyncingVisits() async {
    return _database.update(
      _table,
      {
        'sync_status': SyncStatus.pending.name,
        'last_error': null,
      },
      where: 'sync_status = ?',
      whereArgs: [SyncStatus.syncing.name],
    );
  }

  @override
  Future<Visit?> getById(String id) async {
    final rows = await _database.query(
      _table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Visit.fromMap(rows.first);
  }

  @override
  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }
}

