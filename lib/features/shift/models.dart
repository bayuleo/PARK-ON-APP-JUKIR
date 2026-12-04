/// Model data dari `/v1/field/me` dan `/v1/field/tariffs`.
/// Nama field mengikuti `api/openapi.yaml` di PARK-ON-BACKEND.
library;

int? _int(Object? v) => v is num ? v.toInt() : null;
double? _double(Object? v) => v is num ? v.toDouble() : null;

class Employee {
  const Employee({
    required this.id,
    required this.fullName,
    this.phone,
    this.position,
  });

  final String id;
  final String fullName;
  final String? phone;
  final String? position;

  factory Employee.fromJson(Map<String, dynamic> j) => Employee(
        id: j['id'] as String,
        fullName: (j['full_name'] as String?) ?? '-',
        phone: j['phone'] as String?,
        position: j['position'] as String?,
      );
}

class ParkingLocation {
  const ParkingLocation({
    required this.id,
    required this.code,
    required this.name,
    this.kind,
    this.status,
    this.lat,
    this.lng,
    this.geofenceM,
  });

  final String id;
  final String code;
  final String name;
  final String? kind;
  final String? status;
  final double? lat;
  final double? lng;
  final int? geofenceM;

  bool get hasCoordinates => lat != null && lng != null;
  bool get isActive => status == null || status == 'active';

  factory ParkingLocation.fromJson(Map<String, dynamic> j) => ParkingLocation(
        id: j['id'] as String,
        code: (j['code'] as String?) ?? '',
        name: (j['name'] as String?) ?? '-',
        kind: j['kind'] as String?,
        status: j['status'] as String?,
        lat: _double(j['lat']),
        lng: _double(j['lng']),
        geofenceM: _int(j['geofence_m']),
      );
}

class Placement {
  const Placement({
    required this.id,
    required this.locationId,
    required this.shiftStart,
    required this.shiftEnd,
    this.location,
  });

  final String id;
  final String locationId;
  final String shiftStart;
  final String shiftEnd;
  final ParkingLocation? location;

  String get locationName => location?.name ?? locationId;

  factory Placement.fromJson(Map<String, dynamic> j) {
    final loc = j['location'];
    return Placement(
      id: (j['id'] as String?) ?? '',
      locationId: j['location_id'] as String,
      shiftStart: (j['shift_start'] as String?) ?? '',
      shiftEnd: (j['shift_end'] as String?) ?? '',
      location: loc is Map<String, dynamic> ? ParkingLocation.fromJson(loc) : null,
    );
  }
}

class OpenAttendance {
  const OpenAttendance({
    required this.id,
    required this.locationId,
    required this.clockInAt,
  });

  final String id;
  final String locationId;
  final DateTime clockInAt;

  factory OpenAttendance.fromJson(Map<String, dynamic> j) => OpenAttendance(
        id: j['id'] as String,
        locationId: j['location_id'] as String,
        clockInAt: DateTime.parse(j['clock_in_at'] as String),
      );
}

/// Isi `GET /v1/field/me`.
class FieldToday {
  const FieldToday({
    required this.employee,
    required this.date,
    required this.placements,
    required this.openAttendance,
    required this.fetchedAt,
  });

  final Employee employee;

  /// Tanggal hari ini di zona waktu tenant (`YYYY-MM-DD`).
  final String date;
  final List<Placement> placements;
  final OpenAttendance? openAttendance;
  final DateTime fetchedAt;

  Placement? placementAt(String locationId) {
    for (final p in placements) {
      if (p.locationId == locationId) return p;
    }
    return null;
  }

  factory FieldToday.fromJson(Map<String, dynamic> j, {required DateTime fetchedAt}) {
    final open = j['open_attendance'];
    final list = j['placements'];
    return FieldToday(
      employee: Employee.fromJson(j['employee'] as Map<String, dynamic>),
      date: (j['date'] as String?) ?? '',
      placements: list is List
          ? list.whereType<Map<String, dynamic>>().map(Placement.fromJson).toList()
          : const [],
      openAttendance:
          open is Map<String, dynamic> ? OpenAttendance.fromJson(open) : null,
      fetchedAt: fetchedAt,
    );
  }
}

/// Satu tarif yang berlaku di lokasi (schema TariffPlan). Disimpan untuk offline.
class TariffPlan {
  const TariffPlan({
    required this.code,
    required this.name,
    required this.vehicleType,
    required this.scheme,
    required this.baseAmount,
    this.chargeMoment,
    this.nextHourAmount,
    this.maxDailyAmount,
    this.graceMinutes,
    this.periodMinutes,
    this.version,
  });

  final String code;
  final String name;
  final String vehicleType;
  final String scheme;
  final int baseAmount;
  final String? chargeMoment;
  final int? nextHourAmount;
  final int? maxDailyAmount;
  final int? graceMinutes;
  final int? periodMinutes;
  final int? version;

  factory TariffPlan.fromJson(Map<String, dynamic> j) => TariffPlan(
        code: (j['code'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        vehicleType: (j['vehicle_type'] as String?) ?? '',
        scheme: (j['scheme'] as String?) ?? '',
        baseAmount: _int(j['base_amount']) ?? 0,
        chargeMoment: j['charge_moment'] as String?,
        nextHourAmount: _int(j['next_hour_amount']),
        maxDailyAmount: _int(j['max_daily_amount']),
        graceMinutes: _int(j['grace_minutes']),
        periodMinutes: _int(j['period_minutes']),
        version: _int(j['version']),
      );
}

const vehicleTypeLabels = {
  'motor': 'Motor',
  'mobil': 'Mobil',
  'truk_bus': 'Truk/Bus',
};
