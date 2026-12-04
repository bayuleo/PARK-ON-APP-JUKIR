import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'queued_command.dart';
import 'stores.dart';

/// Database SQLite lokal di HP jukir.
///
/// Perubahan skema: naikkan [_version] dan tambahkan langkah di `onUpgrade`.
/// Jangan ubah langkah yang sudah dirilis (data antrian di HP tidak boleh hilang).
class LocalDb {
  LocalDb._(this.db);

  static const _version = 1;

  final Database db;

  static Future<LocalDb> open({String name = 'park_on_jukir.db'}) async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, name),
      version: _version,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE command_queue (
            seq INTEGER PRIMARY KEY AUTOINCREMENT,
            client_txn_id TEXT NOT NULL UNIQUE,
            employee_id TEXT NOT NULL,
            command TEXT NOT NULL,
            payload TEXT NOT NULL,
            occurred_at TEXT NOT NULL,
            created_at TEXT NOT NULL,
            status TEXT NOT NULL,
            attempts INTEGER NOT NULL DEFAULT 0,
            next_attempt_at TEXT,
            last_error TEXT,
            result TEXT
          )''');
        await db.execute(
            'CREATE INDEX command_queue_pending ON command_queue (employee_id, status, seq)');
        await db.execute('''
          CREATE TABLE json_cache (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )''');
      },
    );
    return LocalDb._(db);
  }

  CommandStore get commands => _SqfliteCommandStore(db);
  JsonCache get cache => _SqfliteJsonCache(db);
}

class _SqfliteCommandStore implements CommandStore {
  _SqfliteCommandStore(this._db);

  final Database _db;

  @override
  Future<void> insert(QueuedCommand c) =>
      _db.insert('command_queue', c.toRow(),
          conflictAlgorithm: ConflictAlgorithm.abort);

  @override
  Future<void> update(QueuedCommand c) => _db.update(
        'command_queue',
        c.toRow(),
        where: 'client_txn_id = ?',
        whereArgs: [c.clientTxnId],
      );

  @override
  Future<QueuedCommand?> byId(String clientTxnId) async {
    final rows = await _db.query('command_queue',
        where: 'client_txn_id = ?', whereArgs: [clientTxnId], limit: 1);
    return rows.isEmpty ? null : QueuedCommand.fromRow(rows.first);
  }

  @override
  Future<List<QueuedCommand>> pending(String employeeId) async {
    final rows = await _db.query('command_queue',
        where: 'employee_id = ? AND status = ?',
        whereArgs: [employeeId, CommandStatus.pending.name],
        orderBy: 'seq ASC');
    return rows.map(QueuedCommand.fromRow).toList();
  }

  @override
  Future<List<QueuedCommand>> recent(String employeeId,
      {int limit = 20}) async {
    final rows = await _db.query('command_queue',
        where: 'employee_id = ?',
        whereArgs: [employeeId],
        orderBy: 'seq DESC',
        limit: limit);
    return rows.map(QueuedCommand.fromRow).toList();
  }
}

class _SqfliteJsonCache implements JsonCache {
  _SqfliteJsonCache(this._db);

  final Database _db;

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    final rows = await _db.query('json_cache',
        columns: ['value'], where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return jsonDecode(rows.first['value'] as String) as Map<String, dynamic>;
  }

  @override
  Future<void> write(String key, Map<String, dynamic> value) => _db.insert(
        'json_cache',
        {
          'key': key,
          'value': jsonEncode(value),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
}
