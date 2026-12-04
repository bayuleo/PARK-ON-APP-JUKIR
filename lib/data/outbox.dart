import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/api/api_exception.dart';
import '../core/auth/auth_service.dart';
import 'queued_command.dart';
import 'stores.dart';

/// Antrian perintah lapangan (offline-first).
///
/// Alur: [enqueue] menyimpan perintah ke database lokal dulu, lalu [send] /
/// [flush] mengirimnya. Aturan kirim:
/// - Urutan dijaga (FIFO): jika satu perintah gagal karena jaringan/server,
///   perintah sesudahnya tidak dikirim dulu (clock_out tidak boleh mendahului clock_in).
/// - Balasan 200 apa pun `outcome`-nya = selesai (penolakan bisnis tidak diulang).
/// - Jaringan putus, 5xx, 408, 429 -> tetap `pending`, dicoba lagi dengan backoff.
/// - 4xx lain (validasi) -> `failed`, tidak diulang, pesan ditampilkan.
/// - 401 / sesi berakhir -> tetap `pending` sampai petugas login lagi.
class Outbox extends ChangeNotifier {
  Outbox({
    required CommandStore store,
    required AuthService auth,
    DateTime Function()? clock,
    Uuid? uuid,
  })  : _store = store,
        _auth = auth,
        _clock = clock ?? DateTime.now,
        _uuid = uuid ?? Uuid();

  /// Endpoint per jenis perintah. Perintah S2 (tap, kendaraan) ditambah di sini.
  static const Map<String, ({String method, String path})> endpoints = {
    'clock_in': (method: 'POST', path: '/v1/field/attendance'),
    'clock_out': (method: 'POST', path: '/v1/field/attendance'),
  };

  final CommandStore _store;
  final AuthService _auth;
  final DateTime Function() _clock;
  final Uuid _uuid;
  final _completed = StreamController<QueuedCommand>.broadcast();

  Future<void>? _flushing;
  int _pendingCount = 0;

  /// Perintah yang baru saja mendapat balasan server (status `done`).
  Stream<QueuedCommand> get completed => _completed.stream;

  /// Jumlah perintah pegawai yang sedang login yang belum terkirim.
  int get pendingCount => _pendingCount;

  /// 5 dtk, 10, 20, ... maksimal 5 menit. Pangkat dibatasi supaya tidak overflow.
  static Duration backoff(int attempts) => Duration(
      seconds: math.min(300, 5 * math.pow(2, math.min(attempts, 10)).toInt()));

  /// Simpan perintah baru. `client_txn_id` (UUIDv7) dan `occurred_at`
  /// ditambahkan ke payload di sini.
  Future<QueuedCommand> enqueue({
    required String command,
    required String employeeId,
    required Map<String, dynamic> payload,
    DateTime? occurredAt,
  }) async {
    final id = _uuid.v7();
    final at = (occurredAt ?? _clock()).toUtc();
    final cmd = QueuedCommand(
      clientTxnId: id,
      employeeId: employeeId,
      command: command,
      payload: {
        ...payload,
        'client_txn_id': id,
        'occurred_at': at.toIso8601String(),
      },
      occurredAt: at,
      createdAt: _clock().toUtc(),
    );
    await _store.insert(cmd);
    await _reloadCount();
    return cmd;
  }

  /// Kirim antrian sekarang (mengabaikan jeda backoff), lalu kembalikan
  /// status terbaru [cmd].
  Future<QueuedCommand> send(QueuedCommand cmd) async {
    await flush(force: true);
    return await _store.byId(cmd.clientTxnId) ?? cmd;
  }

  /// Kirim perintah `pending` milik pegawai yang sedang login, sesuai urutan.
  /// Hanya satu flush berjalan pada satu waktu.
  Future<void> flush({bool force = false}) {
    final running = _flushing;
    if (running != null) {
      return force ? running.then((_) => flush(force: true)) : running;
    }
    final f = _doFlush(force).whenComplete(() => _flushing = null);
    _flushing = f;
    return f;
  }

  Future<List<QueuedCommand>> pending() async {
    final eid = _auth.employeeId;
    if (eid == null) return <QueuedCommand>[];
    return _store.pending(eid);
  }

  Future<List<QueuedCommand>> recent({int limit = 20}) async {
    final eid = _auth.employeeId;
    if (eid == null) return <QueuedCommand>[];
    return _store.recent(eid, limit: limit);
  }

  Future<int> pendingCountFor(String employeeId) async =>
      (await _store.pending(employeeId)).length;

  @override
  void dispose() {
    _completed.close();
    super.dispose();
  }

  // ---------------------------------------------------------------------------

  Future<void> _doFlush(bool force) async {
    try {
      final eid = _auth.employeeId;
      if (eid == null) return;
      final items = await _store.pending(eid);
      for (final c in items) {
        final next = c.nextAttemptAt;
        if (!force && next != null && next.isAfter(_clock())) break;
        final keepGoing = await _sendOne(c);
        if (!keepGoing) break;
      }
    } finally {
      await _reloadCount();
    }
  }

  /// Kirim satu perintah. `false` = berhenti (urutan harus dijaga).
  Future<bool> _sendOne(QueuedCommand c) async {
    final ep = endpoints[c.command];
    if (ep == null) {
      await _store.update(
          c.failed('Perintah ${c.command} belum didukung versi app ini.'));
      return true;
    }
    try {
      final res =
          await _auth.authorized(ep.method, ep.path, body: c.payload);
      final done = c.done(res ?? const {});
      await _store.update(done);
      _completed.add(done);
      return true;
    } on SessionEndedException {
      return false;
    } on NetworkException catch (e) {
      await _retryLater(c, e.userMessage);
      return false;
    } on ApiException catch (e) {
      if (e.isRetryable || e.statusCode == 401) {
        await _retryLater(c, e.message);
        return false;
      }
      await _store.update(c.failed(e.message));
      return true;
    }
  }

  Future<void> _retryLater(QueuedCommand c, String error) =>
      _store.update(c.retryAt(_clock().add(backoff(c.attempts)), error));

  Future<void> _reloadCount() async {
    final eid = _auth.employeeId;
    final n = eid == null ? 0 : (await _store.pending(eid)).length;
    _pendingCount = n;
    // Selalu beri tahu: isi antrian bisa berubah walau jumlahnya sama.
    notifyListeners();
  }
}
