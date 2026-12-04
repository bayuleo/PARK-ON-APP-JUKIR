import '../../core/api/api_exception.dart';
import '../../core/auth/auth_service.dart';
import '../../data/stores.dart';
import 'models.dart';

/// Data awal shift: profil + penempatan hari ini (`/v1/field/me`) dan tarif
/// per lokasi (`/v1/field/tariffs`). Keduanya disimpan lokal untuk dipakai offline.
class ShiftRepository {
  ShiftRepository({
    required AuthService auth,
    required JsonCache cache,
    DateTime Function()? clock,
  })  : _auth = auth,
        _cache = cache,
        _clock = clock ?? DateTime.now;

  final AuthService _auth;
  final JsonCache _cache;
  final DateTime Function() _clock;

  static String _meKey(String employeeId) => 'field_me:$employeeId';
  static String _tariffKey(String locationId) => 'tariffs:$locationId';

  /// Ambil dari server dan simpan. Melempar [ApiFailure] jika gagal.
  Future<FieldToday> fetchToday() async {
    final res = await _auth.authorized('GET', '/v1/field/me');
    if (res == null) {
      throw const ApiException(
        statusCode: 200,
        code: 'invalid_response',
        message: 'Data petugas kosong.',
      );
    }
    final now = _clock();
    final today = FieldToday.fromJson(res, fetchedAt: now);
    await _cache.write(_meKey(today.employee.id), {
      'fetched_at': now.toUtc().toIso8601String(),
      'data': res,
    });
    return today;
  }

  /// Data terakhir yang tersimpan untuk pegawai yang sedang login.
  Future<FieldToday?> cachedToday() async {
    final eid = _auth.employeeId;
    if (eid == null) return null;
    final raw = await _cache.read(_meKey(eid));
    if (raw == null) return null;
    try {
      return FieldToday.fromJson(
        raw['data'] as Map<String, dynamic>,
        fetchedAt: DateTime.parse(raw['fetched_at'] as String),
      );
    } on Object {
      return null;
    }
  }

  /// Unduh tarif untuk setiap lokasi. Lokasi yang gagal diunduh memakai cache.
  /// Mengembalikan tarif per `location_id`.
  Future<Map<String, List<TariffPlan>>> syncTariffs(
      Iterable<String> locationIds) async {
    final out = <String, List<TariffPlan>>{};
    for (final id in locationIds.toSet()) {
      try {
        final res = await _auth.authorized('GET', '/v1/field/tariffs',
            query: {'location_id': id});
        final data = {
          'fetched_at': _clock().toUtc().toIso8601String(),
          'items': (res?['items'] as List?) ?? const [],
        };
        await _cache.write(_tariffKey(id), data);
        out[id] = _parseTariffs(data);
      } on SessionEndedException {
        rethrow;
      } on ApiFailure {
        out[id] = await cachedTariffs(id);
      }
    }
    return out;
  }

  Future<List<TariffPlan>> cachedTariffs(String locationId) async {
    final raw = await _cache.read(_tariffKey(locationId));
    return raw == null ? const [] : _parseTariffs(raw);
  }

  static List<TariffPlan> _parseTariffs(Map<String, dynamic> raw) {
    final items = raw['items'];
    if (items is! List) return const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(TariffPlan.fromJson)
        .toList();
  }
}
