import 'dart:convert';

enum CommandStatus {
  /// Belum mendapat balasan server; akan dikirim (ulang).
  pending,

  /// Server sudah memproses. Hasil bisnis (termasuk penolakan) ada di [QueuedCommand.result].
  done,

  /// Ditolak permanen (error validasi 4xx). Tidak dikirim ulang.
  failed,
}

/// Satu perintah lapangan di antrian lokal (outbox).
///
/// Disimpan ke database **sebelum** dikirim. `client_txn_id` (UUIDv7) dibuat di HP
/// dan tidak berubah saat dikirim ulang, sehingga server tidak memprosesnya dua kali.
class QueuedCommand {
  const QueuedCommand({
    required this.clientTxnId,
    required this.employeeId,
    required this.command,
    required this.payload,
    required this.occurredAt,
    required this.createdAt,
    this.status = CommandStatus.pending,
    this.attempts = 0,
    this.nextAttemptAt,
    this.lastError,
    this.result,
  });

  final String clientTxnId;

  /// Perintah hanya dikirim dengan sesi pegawai yang membuatnya.
  final String employeeId;

  /// Nama perintah sesuai `SyncCommand.command` di spec, mis. `clock_in`.
  final String command;

  /// Body request lengkap, termasuk `client_txn_id` dan `occurred_at`.
  final Map<String, dynamic> payload;
  final DateTime occurredAt;
  final DateTime createdAt;
  final CommandStatus status;
  final int attempts;
  final DateTime? nextAttemptAt;
  final String? lastError;
  final Map<String, dynamic>? result;

  String? get outcome => result?['outcome'] as String?;

  QueuedCommand done(Map<String, dynamic> serverResult) => _copy(
        status: CommandStatus.done,
        attempts: attempts + 1,
        nextAttemptAt: null,
        lastError: null,
        result: serverResult,
      );

  QueuedCommand failed(String error) => _copy(
        status: CommandStatus.failed,
        attempts: attempts + 1,
        nextAttemptAt: null,
        lastError: error,
        result: result,
      );

  QueuedCommand retryAt(DateTime next, String error) => _copy(
        status: CommandStatus.pending,
        attempts: attempts + 1,
        nextAttemptAt: next,
        lastError: error,
        result: result,
      );

  QueuedCommand _copy({
    required CommandStatus status,
    required int attempts,
    required DateTime? nextAttemptAt,
    required String? lastError,
    required Map<String, dynamic>? result,
  }) =>
      QueuedCommand(
        clientTxnId: clientTxnId,
        employeeId: employeeId,
        command: command,
        payload: payload,
        occurredAt: occurredAt,
        createdAt: createdAt,
        status: status,
        attempts: attempts,
        nextAttemptAt: nextAttemptAt,
        lastError: lastError,
        result: result,
      );

  Map<String, Object?> toRow() => {
        'client_txn_id': clientTxnId,
        'employee_id': employeeId,
        'command': command,
        'payload': jsonEncode(payload),
        'occurred_at': occurredAt.toUtc().toIso8601String(),
        'created_at': createdAt.toUtc().toIso8601String(),
        'status': status.name,
        'attempts': attempts,
        'next_attempt_at': nextAttemptAt?.toUtc().toIso8601String(),
        'last_error': lastError,
        'result': result == null ? null : jsonEncode(result),
      };

  factory QueuedCommand.fromRow(Map<String, Object?> r) {
    final next = r['next_attempt_at'] as String?;
    final result = r['result'] as String?;
    return QueuedCommand(
      clientTxnId: r['client_txn_id'] as String,
      employeeId: r['employee_id'] as String,
      command: r['command'] as String,
      payload: jsonDecode(r['payload'] as String) as Map<String, dynamic>,
      occurredAt: DateTime.parse(r['occurred_at'] as String),
      createdAt: DateTime.parse(r['created_at'] as String),
      status: CommandStatus.values.byName(r['status'] as String),
      attempts: r['attempts'] as int,
      nextAttemptAt: next == null ? null : DateTime.parse(next),
      lastError: r['last_error'] as String?,
      result: result == null
          ? null
          : jsonDecode(result) as Map<String, dynamic>,
    );
  }
}
