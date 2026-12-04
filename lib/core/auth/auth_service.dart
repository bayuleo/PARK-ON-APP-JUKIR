import 'dart:async';
import 'dart:convert';

import '../api/api_exception.dart';
import '../api/api_transport.dart';
import '../device/device_identity.dart';
import '../storage/secure_store.dart';
import 'token_pair.dart';

enum SessionEndReason { loggedOut, sessionExpired, deviceRevoked, accountDisabled }

class SessionEnd {
  const SessionEnd(this.reason, this.message);

  final SessionEndReason reason;
  final String message;
}

/// Aktivasi HP, login jukir, dan pemanggilan API dengan token perangkat.
///
/// Aturan token (backend `internal/iam`):
/// - token akses 15 menit; refresh token 30 hari dan **sekali pakai** (rotasi).
/// - Refresh diserialkan: semua pemanggil yang butuh refresh menunggu satu
///   permintaan yang sama. Dua refresh paralel dengan token yang sama membuat
///   yang kedua 401 dan sesi hilang.
/// - Refresh 401 `device_not_active` -> perangkat dicabut -> aktivasi ulang.
class AuthService {
  AuthService({
    required ApiTransport transport,
    required SecureStore store,
    required DeviceIdentity device,
    DateTime Function()? clock,
  })  : _transport = transport,
        _store = store,
        _device = device,
        _clock = clock ?? DateTime.now;

  static const _kTokens = 'session.tokens';

  /// Token akses diperbarui jika sisa umurnya kurang dari ini.
  static const refreshMargin = Duration(seconds: 30);

  final ApiTransport _transport;
  final SecureStore _store;
  final DeviceIdentity _device;
  final DateTime Function() _clock;
  final _ended = StreamController<SessionEnd>.broadcast();

  TokenPair? _tokens;
  Future<void>? _refreshing;

  Stream<SessionEnd> get sessionEnded => _ended.stream;
  bool get isLoggedIn => _tokens != null;
  String? get employeeId => _tokens?.employeeId;
  DeviceIdentity get device => _device;

  /// Muat sesi tersimpan saat app dibuka.
  Future<void> load() async {
    final raw = await _store.read(_kTokens);
    if (raw == null) return;
    try {
      final t = TokenPair.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (t.refreshExpiresAt.isAfter(_clock())) {
        _tokens = t;
        return;
      }
    } on Object {
      // Data rusak: anggap belum login.
    }
    await _store.delete(_kTokens);
  }

  /// `POST /v1/field/devices/enroll`. Kode dinormalkan juga oleh server.
  Future<void> enroll(String enrollmentCode) async {
    final publicKey = await _device.publicKeyForEnrollment();
    final res = await _transport.send(
      'POST',
      '/v1/field/devices/enroll',
      body: {'enrollment_code': enrollmentCode, 'public_key': publicKey},
    );
    final deviceId = res?['device_id'];
    final tenantId = res?['tenant_id'];
    if (deviceId is! String || tenantId is! String) {
      throw const ApiException(
        statusCode: 200,
        code: 'invalid_response',
        message: 'Balasan aktivasi tidak berisi device_id.',
      );
    }
    await _device.saveEnrollment(deviceId: deviceId, tenantId: tenantId);
  }

  /// `POST /v1/field/login` dengan nomor HP E.164.
  Future<void> login({required String phone, required String password}) async {
    final deviceId = await _device.deviceId();
    if (deviceId == null) {
      throw const SessionEndedException('HP ini belum diaktivasi.');
    }
    try {
      final res = await _transport.send(
        'POST',
        '/v1/field/login',
        body: {'device_id': deviceId, 'phone': phone, 'password': password},
      );
      if (res == null) {
        throw const ApiException(
          statusCode: 200,
          code: 'invalid_response',
          message: 'Balasan login kosong.',
        );
      }
      await _setTokens(TokenPair.fromJson(res));
    } on ApiException catch (e) {
      if (e.code == 'device_not_active') {
        // Perangkat dicabut admin: kembali ke layar aktivasi.
        await _endSession(SessionEndReason.deviceRevoked, e.message,
            clearDevice: true);
      }
      rethrow;
    }
  }

  /// Panggil endpoint yang butuh token perangkat. Token diperbarui otomatis.
  Future<Map<String, dynamic>?> authorized(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
  }) async {
    var token = await _freshAccessToken();
    try {
      return await _transport.send(method, path,
          body: body, query: query, accessToken: token);
    } on ApiException catch (e) {
      if (e.statusCode != 401) rethrow;
      // Token ditolak (mis. jam HP salah atau kunci server diganti): refresh sekali.
      await _refresh(staleAccessToken: token);
      token = _requireTokens().accessToken;
      return _transport.send(method, path,
          body: body, query: query, accessToken: token);
    }
  }

  /// Cabut refresh token di server (bila bisa), lalu hapus sesi lokal.
  Future<void> logout() async {
    final t = _tokens;
    if (t != null) {
      try {
        await _transport.send('POST', '/v1/auth/logout',
            body: {'refresh_token': t.refreshToken});
      } on ApiFailure {
        // Offline: refresh token di server habis sendiri dalam 30 hari.
      }
    }
    await _endSession(SessionEndReason.loggedOut, 'Anda sudah keluar.');
  }

  Future<void> dispose() => _ended.close();

  // ---------------------------------------------------------------------------

  TokenPair _requireTokens() {
    final t = _tokens;
    if (t == null) throw const SessionEndedException('Silakan login.');
    return t;
  }

  Future<String> _freshAccessToken() async {
    final t = _requireTokens();
    if (t.accessExpiresAt.isAfter(_clock().add(refreshMargin))) {
      return t.accessToken;
    }
    await _refresh(staleAccessToken: t.accessToken);
    return _requireTokens().accessToken;
  }

  /// Satu refresh untuk semua pemanggil. Jika token akses sudah berganti sejak
  /// [staleAccessToken] dipakai, berarti pemanggil lain sudah me-refresh.
  Future<void> _refresh({required String staleAccessToken}) {
    final running = _refreshing;
    if (running != null) return running;
    final current = _tokens;
    if (current == null) {
      return Future.error(const SessionEndedException('Silakan login.'));
    }
    if (current.accessToken != staleAccessToken) return Future.value();
    final f = _doRefresh(current.refreshToken)
        .whenComplete(() => _refreshing = null);
    _refreshing = f;
    return f;
  }

  Future<void> _doRefresh(String refreshToken) async {
    try {
      final res = await _transport.send('POST', '/v1/auth/refresh',
          body: {'refresh_token': refreshToken});
      if (res == null) {
        throw const ApiException(
          statusCode: 200,
          code: 'invalid_response',
          message: 'Balasan refresh kosong.',
        );
      }
      await _setTokens(TokenPair.fromJson(res));
    } on ApiException catch (e) {
      if (e.statusCode != 401 && e.statusCode != 403) rethrow;
      final SessionEndReason reason;
      final String message;
      if (e.code == 'device_not_active') {
        reason = SessionEndReason.deviceRevoked;
        message = 'HP ini sudah dicabut admin. Minta kode aktivasi baru.';
      } else if (e.statusCode == 403) {
        reason = SessionEndReason.accountDisabled;
        message = e.message;
      } else {
        reason = SessionEndReason.sessionExpired;
        message = 'Sesi berakhir. Silakan login lagi.';
      }
      await _endSession(reason, message,
          clearDevice: reason == SessionEndReason.deviceRevoked);
      throw SessionEndedException(message);
    }
  }

  Future<void> _setTokens(TokenPair t) async {
    _tokens = t;
    await _store.write(_kTokens, jsonEncode(t.toJson()));
  }

  Future<void> _endSession(
    SessionEndReason reason,
    String message, {
    bool clearDevice = false,
  }) async {
    _tokens = null;
    await _store.delete(_kTokens);
    if (clearDevice) await _device.clear();
    if (!_ended.isClosed) _ended.add(SessionEnd(reason, message));
  }
}
