import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:park_on_jukir/core/api/api_exception.dart';
import 'package:park_on_jukir/core/auth/auth_service.dart';

import 'helpers.dart';

void main() {
  test('aktivasi mengirim kunci publik Ed25519 32 byte dan menyimpan device_id', () async {
    final env = TestEnv();
    env.backend.on('POST /v1/field/devices/enroll', (req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      expect(body['enrollment_code'], 'K7Q2-M9XT-4H');
      expect(base64Decode(body['public_key'] as String), hasLength(32));
      return jsonResp(200, {'device_id': 'dev-9', 'tenant_id': 'tenant-1'});
    });

    await env.auth.enroll('K7Q2-M9XT-4H');

    expect(await env.device.deviceId(), 'dev-9');
    expect(await env.device.keyPair(), isNotNull);
  });

  test('kunci yang sama dipakai ulang jika aktivasi dicoba lagi', () async {
    final env = TestEnv();
    final keys = <String>[];
    var first = true;
    env.backend.on('POST /v1/field/devices/enroll', (req) async {
      keys.add((jsonDecode(req.body) as Map)['public_key'] as String);
      if (first) {
        first = false;
        return jsonResp(422, {'code': 'enrollment_invalid', 'message': 'kode salah'});
      }
      return jsonResp(200, {'device_id': 'dev-9', 'tenant_id': 'tenant-1'});
    });

    await expectLater(env.auth.enroll('AAAA-BBBB-CC'), throwsA(isA<ApiException>()));
    await env.auth.enroll('AAAA-BBBB-CD');
    expect(keys[0], keys[1]);
  });

  test('login memakai device_id tersimpan dan menyimpan token', () async {
    final env = TestEnv();
    await env.loggedIn();
    final body = jsonDecode(env.backend.calls.single.body) as Map<String, dynamic>;
    expect(body['device_id'], 'dev-1');
    expect(body['phone'], '+6281234567890');
    expect(env.auth.isLoggedIn, isTrue);
    expect(env.auth.employeeId, 'emp-1');
  });

  test('refresh diserialkan: dua panggilan dengan token kedaluwarsa -> satu refresh', () async {
    final env = TestEnv();
    await env.loggedIn(validFor: const Duration(seconds: 10)); // di bawah margin 30 detik
    final gate = Completer<void>();
    env.backend.on('POST /v1/auth/refresh', (req) async {
      expect((jsonDecode(req.body) as Map)['refresh_token'], 'R1');
      await gate.future;
      return jsonResp(200, tokenJson(access: 'A2', refresh: 'R2',
          accessExp: env.now.add(const Duration(minutes: 15))));
    });
    env.backend.on('GET /v1/field/me', (req) async {
      expect(req.headers['authorization'], 'Bearer A2');
      return jsonResp(200, {'ok': true});
    });

    final a = env.auth.authorized('GET', '/v1/field/me');
    final b = env.auth.authorized('GET', '/v1/field/me');
    await Future<void>.delayed(Duration.zero);
    gate.complete();
    await Future.wait([a, b]);

    expect(env.backend.count('POST /v1/auth/refresh'), 1);
    expect(env.backend.count('GET /v1/field/me'), 2);
  });

  test('401 dari endpoint -> refresh sekali lalu ulang permintaan', () async {
    final env = TestEnv();
    await env.loggedIn();
    env.backend.on('GET /v1/field/me', (req) async {
      if (req.headers['authorization'] == 'Bearer A1') {
        return jsonResp(401, {'code': 'token_expired', 'message': 'kedaluwarsa'});
      }
      return jsonResp(200, {'ok': true});
    });
    env.backend.on('POST /v1/auth/refresh', (_) async => jsonResp(200,
        tokenJson(access: 'A2', refresh: 'R2', accessExp: env.now.add(const Duration(minutes: 15)))));

    final res = await env.auth.authorized('GET', '/v1/field/me');
    expect(res, {'ok': true});
  });

  test('refresh 401 device_not_active -> perangkat dihapus, kembali ke aktivasi', () async {
    final env = TestEnv();
    await env.loggedIn(validFor: Duration.zero);
    env.backend.on('POST /v1/auth/refresh', (_) async =>
        jsonResp(401, {'code': 'device_not_active', 'message': 'dicabut'}));
    final ended = env.auth.sessionEnded.first;

    await expectLater(env.auth.authorized('GET', '/v1/field/me'),
        throwsA(isA<SessionEndedException>()));
    expect((await ended).reason, SessionEndReason.deviceRevoked);
    expect(env.auth.isLoggedIn, isFalse);
    expect(await env.device.deviceId(), isNull);
  });

  test('refresh 401 refresh_invalid -> login ulang, perangkat tetap', () async {
    final env = TestEnv();
    await env.loggedIn(validFor: Duration.zero);
    env.backend.on('POST /v1/auth/refresh', (_) async =>
        jsonResp(401, {'code': 'refresh_invalid', 'message': 'tidak valid'}));

    await expectLater(env.auth.authorized('GET', '/v1/field/me'),
        throwsA(isA<SessionEndedException>()));
    expect(env.auth.isLoggedIn, isFalse);
    expect(await env.device.deviceId(), 'dev-1');
  });

  test('refresh gagal karena jaringan -> sesi tetap ada', () async {
    final env = TestEnv();
    await env.loggedIn(validFor: Duration.zero);
    env.backend.on('POST /v1/auth/refresh', (_) async => jsonResp(503, {'code': 'unavailable', 'message': 'x'}));

    await expectLater(env.auth.authorized('GET', '/v1/field/me'), throwsA(isA<ApiException>()));
    expect(env.auth.isLoggedIn, isTrue);
  });

  test('login device_not_active -> perangkat dihapus', () async {
    final env = TestEnv();
    await env.device.saveEnrollment(deviceId: 'dev-1', tenantId: 'tenant-1');
    env.backend.on('POST /v1/field/login', (_) async =>
        jsonResp(401, {'code': 'device_not_active', 'message': 'dicabut'}));

    await expectLater(env.auth.login(phone: '+6281234567890', password: 'x'),
        throwsA(isA<ApiException>()));
    expect(await env.device.deviceId(), isNull);
  });

  test('sesi tersimpan dimuat ulang saat app dibuka', () async {
    final env = TestEnv();
    await env.loggedIn();
    final env2 = TestEnv(now: env.now);
    env2.store.values.addAll(env.store.values);
    await env2.auth.load();
    expect(env2.auth.isLoggedIn, isTrue);
    expect(env2.auth.employeeId, 'emp-1');
  });
}
