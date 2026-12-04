import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpException, SocketException;

import 'package:http/http.dart' as http;

import 'api_exception.dart';

/// Pemanggil HTTP mentah ke backend. Tidak tahu soal token refresh; itu tugas
/// [AuthService]. Semua kegagalan diubah menjadi [ApiException] atau
/// [NetworkException].
class ApiTransport {
  ApiTransport({
    required this.baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client();

  final Uri baseUrl;
  final Duration timeout;
  final http.Client _client;

  Future<Map<String, dynamic>?> send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
    String? accessToken,
  }) async {
    final uri = baseUrl.replace(
      path: _joinPath(baseUrl.path, path),
      queryParameters: query,
    );
    final req = http.Request(method, uri)
      ..headers['Accept'] = 'application/json';
    if (accessToken != null) {
      req.headers['Authorization'] = 'Bearer $accessToken';
    }
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }

    final http.Response resp;
    try {
      final streamed = await _client.send(req).timeout(timeout);
      resp = await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException catch (e) {
      throw NetworkException(e);
    } on SocketException catch (e) {
      throw NetworkException(e);
    } on HttpException catch (e) {
      throw NetworkException(e);
    } on http.ClientException catch (e) {
      throw NetworkException(e);
    }

    final status = resp.statusCode;
    Object? decoded;
    if (resp.bodyBytes.isNotEmpty) {
      try {
        decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      } on FormatException {
        decoded = null;
      }
    }

    if (status >= 200 && status < 300) {
      if (decoded == null) return null;
      if (decoded is Map<String, dynamic>) return decoded;
      throw ApiException(
        statusCode: status,
        code: 'invalid_response',
        message: 'Balasan server tidak dikenali.',
      );
    }

    if (decoded is Map<String, dynamic> && decoded['code'] is String) {
      final code = decoded['code'] as String;
      throw ApiException(
        statusCode: status,
        code: code,
        message: (decoded['message'] as String?) ?? 'Terjadi kesalahan ($code).',
        requestId: decoded['request_id'] as String?,
      );
    }
    throw ApiException(
      statusCode: status,
      code: 'http_$status',
      message: status >= 500
          ? 'Server sedang bermasalah (status $status). Coba lagi nanti.'
          : 'Permintaan ditolak server (status $status).',
    );
  }

  static String _joinPath(String base, String path) {
    final b = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final p = path.startsWith('/') ? path : '/$path';
    return '$b$p';
  }
}
