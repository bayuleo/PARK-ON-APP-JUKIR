import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/app_controller.dart';
import 'app/services.dart';
import 'core/api/api_transport.dart';
import 'core/auth/auth_service.dart';
import 'core/config.dart';
import 'core/device/device_identity.dart';
import 'core/storage/secure_store.dart';
import 'data/local_db.dart';
import 'data/outbox.dart';
import 'features/attendance/location_service.dart';
import 'features/shift/shift_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final config = AppConfig.fromEnvironment();
  final db = await LocalDb.open();
  final secure = PlatformSecureStore();
  final transport = ApiTransport(baseUrl: config.apiBaseUrl);
  final device = DeviceIdentity(secure);
  final auth = AuthService(transport: transport, store: secure, device: device);
  final services = Services(
    config: config,
    transport: transport,
    device: device,
    auth: auth,
    outbox: Outbox(store: db.commands, auth: auth),
    shifts: ShiftRepository(auth: auth, cache: db.cache),
    location: const GeolocatorLocationService(),
  );

  final controller = AppController(services);
  runApp(ParkOnApp(controller: controller));
  await controller.start();
}
