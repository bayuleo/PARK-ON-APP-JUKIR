import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:park_on_jukir/data/outbox.dart';
import 'package:park_on_jukir/data/queued_command.dart';
import 'package:park_on_jukir/data/stores.dart';

import 'helpers.dart';

void main() {
  late TestEnv env;
  late MemoryCommandStore store;
  late Outbox outbox;

  setUp(() async {
    env = TestEnv();
    store = MemoryCommandStore();
    outbox = Outbox(store: store, auth: env.auth, clock: () => env.now);
    await env.loggedIn();
  });

  Future<QueuedCommand> clockIn() => outbox.enqueue(
        command: 'clock_in',
        employeeId: 'emp-1',
        payload: {'action': 'clock_in', 'location_id': 'loc-1', 'lat': -8.1, 'lng': 112.5},
      );

  test('perintah disimpan sebelum dikirim, dengan client_txn_id UUIDv7 dan occurred_at', () async {
    final c = await clockIn();
    expect(store.items, hasLength(1));
    expect(c.payload['client_txn_id'], c.clientTxnId);
    expect(c.clientTxnId[14], '7', reason: 'versi UUID = 7');
    expect(c.payload['occurred_at'], env.now.toIso8601String());
    expect(outbox.pendingCount, 1);
  });

  test('penolakan bisnis (200 outside_radius) = selesai, tidak dikirim ulang', () async {
    env.backend.on('POST /v1/field/attendance', (_) async => jsonResp(200,
        {'outcome': 'outside_radius', 'distance_m': 250, 'radius_m': 100, 'within_radius': false}));

    final sent = await outbox.send(await clockIn());
    expect(sent.status, CommandStatus.done);
    expect(sent.outcome, 'outside_radius');

    await outbox.flush(force: true);
    expect(env.backend.count('POST /v1/field/attendance'), 1);
  });

  test('jaringan/5xx -> tetap pending; kirim ulang dengan client_txn_id yang sama', () async {
    var fail = true;
    final ids = <String>[];
    env.backend.on('POST /v1/field/attendance', (req) async {
      ids.add((jsonDecode(req.body) as Map)['client_txn_id'] as String);
      if (fail) return jsonResp(503, {'code': 'unavailable', 'message': 'server sibuk'});
      return jsonResp(200, {'outcome': 'accepted', 'attendance_id': ids.last, 'replayed': true});
    });

    final first = await outbox.send(await clockIn());
    expect(first.status, CommandStatus.pending);
    expect(first.attempts, 1);
    expect(first.nextAttemptAt, isNotNull);

    // Belum waktunya dicoba lagi: flush biasa tidak mengirim.
    await outbox.flush();
    expect(ids, hasLength(1));

    fail = false;
    env.now = env.now.add(const Duration(minutes: 1));
    await outbox.flush();
    expect(ids, hasLength(2));
    expect(ids[0], ids[1]);
    expect((await store.byId(first.clientTxnId))!.status, CommandStatus.done);
  });

  test('urutan dijaga: clock_out tidak dikirim sebelum clock_in berhasil', () async {
    final sentActions = <String>[];
    var online = false;
    env.backend.on('POST /v1/field/attendance', (req) async {
      final action = (jsonDecode(req.body) as Map)['action'] as String;
      sentActions.add(action);
      if (!online) return jsonResp(503, {'code': 'unavailable', 'message': 'x'});
      return jsonResp(200, {'outcome': 'accepted'});
    });

    await outbox.send(await clockIn());
    final out = await outbox.enqueue(
        command: 'clock_out', employeeId: 'emp-1',
        payload: {'action': 'clock_out', 'lat': -8.1, 'lng': 112.5});
    await outbox.send(out);
    expect(sentActions, ['clock_in', 'clock_in']);

    online = true;
    await outbox.flush(force: true);
    expect(sentActions, ['clock_in', 'clock_in', 'clock_in', 'clock_out']);
    expect(outbox.pendingCount, 0);
  });

  test('error validasi 400 -> failed, tidak diulang, antrian lanjut', () async {
    env.backend.on('POST /v1/field/attendance', (req) async {
      final action = (jsonDecode(req.body) as Map)['action'] as String;
      if (action == 'clock_in') {
        return jsonResp(400, {'code': 'invalid_occurred_at', 'message': 'occurred_at lebih dari 7 hari lalu'});
      }
      return jsonResp(200, {'outcome': 'not_clocked_in'});
    });

    final a = await clockIn();
    await outbox.enqueue(command: 'clock_out', employeeId: 'emp-1',
        payload: {'action': 'clock_out', 'lat': 0.0, 'lng': 0.0});
    await outbox.flush(force: true);

    expect((await store.byId(a.clientTxnId))!.status, CommandStatus.failed);
    expect(store.items.last.status, CommandStatus.done);
    expect(env.backend.count('POST /v1/field/attendance'), 2);
  });

  test('perintah pegawai lain tidak dikirim dengan sesi ini', () async {
    env.backend.on('POST /v1/field/attendance', (_) async => jsonResp(200, {'outcome': 'accepted'}));
    await outbox.enqueue(command: 'clock_in', employeeId: 'emp-lain',
        payload: {'action': 'clock_in', 'location_id': 'loc-1', 'lat': 0.0, 'lng': 0.0});
    await outbox.flush(force: true);
    expect(env.backend.count('POST /v1/field/attendance'), 0);
  });

  test('backoff naik bertahap, maksimal 5 menit', () {
    expect(Outbox.backoff(0), const Duration(seconds: 5));
    expect(Outbox.backoff(3), const Duration(seconds: 40));
    expect(Outbox.backoff(20), const Duration(minutes: 5));
  });
}
