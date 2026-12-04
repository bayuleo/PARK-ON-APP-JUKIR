import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:park_on_jukir/core/api/api_transport.dart';
import 'package:park_on_jukir/core/auth/auth_service.dart';
import 'package:park_on_jukir/core/device/device_identity.dart';
import 'package:park_on_jukir/core/storage/secure_store.dart';

/// Backend palsu: handler per `METHOD /path`, mencatat semua permintaan.
class FakeBackend {
  final calls = <http.Request>[];
  final handlers = <String, Future<http.Response> Function(http.Request)>{};

  void on(String route, Future<http.Response> Function(http.Request) h) =>
      handlers[route] = h;

  int count(String route) =>
      calls.where((r) => '${r.method} ${r.url.path}' == route).length;

  http.Client get client => MockClient((req) async {
        calls.add(req);
        final h = handlers['${req.method} ${req.url.path}'];
        if (h == null) return jsonResp(404, {'code': 'not_found', 'message': 'tidak ada'});
        return h(req);
      });
}

http.Response jsonResp(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> tokenJson({
  required String access,
  required String refresh,
  required DateTime accessExp,
  String employeeId = 'emp-1',
}) =>
    {
      'access_token': access,
      'access_expires_at': accessExp.toUtc().toIso8601String(),
      'refresh_token': refresh,
      'refresh_expires_at': accessExp.add(const Duration(days: 30)).toUtc().toIso8601String(),
      'tenant_id': 'tenant-1',
      'roles': ['jukir'],
      'device_id': 'dev-1',
      'employee_id': employeeId,
    };

class TestEnv {
  TestEnv({DateTime? now}) : now = now ?? DateTime.utc(2026, 12, 4, 8);

  DateTime now;
  final backend = FakeBackend();
  final store = MemorySecureStore();
  late final device = DeviceIdentity(store);
  late final transport = ApiTransport(
    baseUrl: Uri.parse('http://test.local:8080'),
    client: backend.client,
  );
  late final auth = AuthService(
    transport: transport,
    store: store,
    device: device,
    clock: () => now,
  );

  /// Perangkat aktif + login dengan token akses yang berlaku [validFor].
  Future<void> loggedIn({Duration validFor = const Duration(minutes: 15)}) async {
    await device.saveEnrollment(deviceId: 'dev-1', tenantId: 'tenant-1');
    backend.on('POST /v1/field/login', (_) async => jsonResp(200,
        tokenJson(access: 'A1', refresh: 'R1', accessExp: now.add(validFor))));
    await auth.login(phone: '+6281234567890', password: 'rahasia123');
  }
}
