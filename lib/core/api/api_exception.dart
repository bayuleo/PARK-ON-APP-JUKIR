/// Kegagalan saat memanggil backend Park-On.
sealed class ApiFailure implements Exception {
  const ApiFailure();

  /// Pesan yang aman ditampilkan ke petugas (bahasa Indonesia).
  String get userMessage;
}

/// Server membalas dengan status error. Bentuk body: `{"code","message","request_id"}`.
/// `code` stabil dan dipakai untuk logika; `message` ditampilkan ke petugas.
class ApiException extends ApiFailure {
  const ApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.requestId,
  });

  final int statusCode;
  final String code;
  final String message;
  final String? requestId;

  /// Error yang mungkin hilang bila dicoba lagi: server (5xx), timeout, rate limit.
  /// Error 4xx lain (validasi, konflik, akses) tidak akan berubah walau diulang.
  bool get isRetryable =>
      statusCode >= 500 || statusCode == 408 || statusCode == 429;

  @override
  String get userMessage => message;

  @override
  String toString() =>
      'ApiException($statusCode $code: $message, request_id=$requestId)';
}

/// Tidak ada balasan dari server: tanpa sinyal, DNS, timeout, koneksi putus.
class NetworkException extends ApiFailure {
  const NetworkException(this.cause);

  final Object cause;

  @override
  String get userMessage =>
      'Tidak bisa terhubung ke server. Periksa jaringan lalu coba lagi.';

  @override
  String toString() => 'NetworkException($cause)';
}

/// Belum login, atau sesi baru saja diakhiri (refresh ditolak, perangkat dicabut).
/// App mengarahkan petugas ke layar login / aktivasi.
class SessionEndedException extends ApiFailure {
  const SessionEndedException(this.userMessage);

  @override
  final String userMessage;

  @override
  String toString() => 'SessionEndedException($userMessage)';
}
