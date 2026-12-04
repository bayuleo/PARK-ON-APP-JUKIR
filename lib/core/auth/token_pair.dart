/// Pasangan token dari `/v1/field/login` atau `/v1/auth/refresh` (schema TokenPair).
class TokenPair {
  const TokenPair({
    required this.accessToken,
    required this.accessExpiresAt,
    required this.refreshToken,
    required this.refreshExpiresAt,
    required this.tenantId,
    this.deviceId,
    this.employeeId,
  });

  final String accessToken;
  final DateTime accessExpiresAt;
  final String refreshToken;
  final DateTime refreshExpiresAt;
  final String tenantId;
  final String? deviceId;
  final String? employeeId;

  factory TokenPair.fromJson(Map<String, dynamic> j) => TokenPair(
        accessToken: j['access_token'] as String,
        accessExpiresAt: DateTime.parse(j['access_expires_at'] as String),
        refreshToken: j['refresh_token'] as String,
        refreshExpiresAt: DateTime.parse(j['refresh_expires_at'] as String),
        tenantId: j['tenant_id'] as String,
        deviceId: j['device_id'] as String?,
        employeeId: j['employee_id'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'access_token': accessToken,
        'access_expires_at': accessExpiresAt.toUtc().toIso8601String(),
        'refresh_token': refreshToken,
        'refresh_expires_at': refreshExpiresAt.toUtc().toIso8601String(),
        'tenant_id': tenantId,
        'device_id': deviceId,
        'employee_id': employeeId,
      };
}
