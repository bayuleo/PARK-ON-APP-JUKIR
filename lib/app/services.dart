import '../core/api/api_transport.dart';
import '../core/auth/auth_service.dart';
import '../core/config.dart';
import '../core/device/device_identity.dart';
import '../data/outbox.dart';
import '../features/attendance/location_service.dart';
import '../features/shift/shift_repository.dart';

/// Semua dependensi app, dibuat sekali di `main.dart`.
class Services {
  const Services({
    required this.config,
    required this.transport,
    required this.device,
    required this.auth,
    required this.outbox,
    required this.shifts,
    required this.location,
  });

  final AppConfig config;
  final ApiTransport transport;
  final DeviceIdentity device;
  final AuthService auth;
  final Outbox outbox;
  final ShiftRepository shifts;
  final LocationService location;
}
