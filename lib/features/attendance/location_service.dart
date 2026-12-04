import 'dart:async';

import 'package:geolocator/geolocator.dart';

class LocationFix {
  const LocationFix({
    required this.lat,
    required this.lng,
    required this.accuracyM,
  });

  final double lat;
  final double lng;
  final double accuracyM;
}

enum LocationProblemKind {
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  approximateOnly,
  mocked,
  timeout,
}

class LocationProblem implements Exception {
  const LocationProblem(this.kind, this.message);

  final LocationProblemKind kind;
  final String message;

  /// Masalah yang diselesaikan petugas di pengaturan HP.
  bool get needsSettings =>
      kind == LocationProblemKind.serviceDisabled ||
      kind == LocationProblemKind.permissionDeniedForever ||
      kind == LocationProblemKind.approximateOnly;
}

/// Lokasi GPS untuk presensi.
abstract interface class LocationService {
  /// Posisi saat ini. Melempar [LocationProblem] bila GPS mati, izin ditolak,
  /// hanya lokasi perkiraan, atau lokasi palsu (mock).
  Future<LocationFix> currentFix();

  Future<void> openSettingsFor(LocationProblem problem);
}

class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService({this.timeLimit = const Duration(seconds: 20)});

  final Duration timeLimit;

  @override
  Future<LocationFix> currentFix() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationProblem(LocationProblemKind.serviceDisabled,
          'GPS mati. Nyalakan Lokasi di HP lalu coba lagi.');
    }

    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied) {
      throw const LocationProblem(LocationProblemKind.permissionDenied,
          'Izin lokasi diperlukan untuk presensi.');
    }
    if (perm == LocationPermission.deniedForever) {
      throw const LocationProblem(LocationProblemKind.permissionDeniedForever,
          'Izin lokasi ditolak permanen. Buka Pengaturan dan izinkan Lokasi untuk app ini.');
    }

    // Android 12+: petugas bisa memberi lokasi "perkiraan" saja (radius ~2 km).
    if (await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.reduced) {
      throw const LocationProblem(LocationProblemKind.approximateOnly,
          'Aktifkan "Lokasi akurat" untuk app ini di Pengaturan.');
    }

    final Position pos;
    try {
      pos = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeLimit,
        ),
      );
    } on TimeoutException {
      throw const LocationProblem(LocationProblemKind.timeout,
          'Sinyal GPS belum didapat. Pindah ke tempat terbuka lalu coba lagi.');
    }

    if (pos.isMocked) {
      throw const LocationProblem(LocationProblemKind.mocked,
          'Terdeteksi lokasi palsu (mock location). Matikan aplikasi lokasi palsu.');
    }
    return LocationFix(lat: pos.latitude, lng: pos.longitude, accuracyM: pos.accuracy);
  }

  @override
  Future<void> openSettingsFor(LocationProblem problem) async {
    if (problem.kind == LocationProblemKind.serviceDisabled) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }
}
