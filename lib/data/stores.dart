import 'queued_command.dart';

/// Penyimpanan antrian perintah. Urutan kirim = urutan masuk.
abstract interface class CommandStore {
  Future<void> insert(QueuedCommand c);
  Future<void> update(QueuedCommand c);
  Future<QueuedCommand?> byId(String clientTxnId);

  /// Perintah `pending` milik pegawai, urut dari yang paling lama.
  Future<List<QueuedCommand>> pending(String employeeId);

  /// Perintah terakhir milik pegawai, terbaru dulu.
  Future<List<QueuedCommand>> recent(String employeeId, {int limit = 20});
}

/// Cache JSON sederhana (data `/v1/field/me`, tarif per lokasi).
abstract interface class JsonCache {
  Future<Map<String, dynamic>?> read(String key);
  Future<void> write(String key, Map<String, dynamic> value);
}

class MemoryCommandStore implements CommandStore {
  final List<QueuedCommand> items = [];

  @override
  Future<void> insert(QueuedCommand c) async {
    if (items.any((e) => e.clientTxnId == c.clientTxnId)) {
      throw StateError('client_txn_id ganda: ${c.clientTxnId}');
    }
    items.add(c);
  }

  @override
  Future<void> update(QueuedCommand c) async {
    final i = items.indexWhere((e) => e.clientTxnId == c.clientTxnId);
    if (i >= 0) items[i] = c;
  }

  @override
  Future<QueuedCommand?> byId(String clientTxnId) async {
    for (final c in items) {
      if (c.clientTxnId == clientTxnId) return c;
    }
    return null;
  }

  @override
  Future<List<QueuedCommand>> pending(String employeeId) async => items
      .where((c) =>
          c.employeeId == employeeId && c.status == CommandStatus.pending)
      .toList();

  @override
  Future<List<QueuedCommand>> recent(String employeeId,
          {int limit = 20}) async =>
      items.reversed
          .where((c) => c.employeeId == employeeId)
          .take(limit)
          .toList();
}

class MemoryJsonCache implements JsonCache {
  final Map<String, Map<String, dynamic>> values = {};

  @override
  Future<Map<String, dynamic>?> read(String key) async => values[key];

  @override
  Future<void> write(String key, Map<String, dynamic> value) async =>
      values[key] = value;
}
