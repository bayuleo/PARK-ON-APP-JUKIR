import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/auth/auth_service.dart';
import 'services.dart';

enum AppStage { starting, enrollment, login, home }

/// Menentukan layar utama (aktivasi -> login -> beranda) dan menjalankan
/// pengiriman antrian di latar depan.
class AppController extends ChangeNotifier with WidgetsBindingObserver {
  AppController(this.services);

  /// Jeda pengiriman ulang antrian saat app terbuka.
  static const syncInterval = Duration(seconds: 30);

  final Services services;

  AppStage stage = AppStage.starting;

  /// Pesan untuk layar berikutnya (mis. "Sesi berakhir").
  String? notice;

  StreamSubscription<SessionEnd>? _sessionSub;
  Timer? _syncTimer;

  Future<void> start() async {
    await services.auth.load();
    _sessionSub = services.auth.sessionEnded.listen(_onSessionEnded);
    WidgetsBinding.instance.addObserver(this);
    await _route();
  }

  Future<void> onEnrolled() async {
    notice = 'HP berhasil diaktivasi. Silakan login.';
    await _route();
  }

  Future<void> onLoggedIn() async {
    notice = null;
    await _route();
  }

  void clearNotice() => notice = null;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && stage == AppStage.home) {
      unawaited(services.outbox.flush());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionSub?.cancel();
    _syncTimer?.cancel();
    super.dispose();
  }

  Future<void> _onSessionEnded(SessionEnd e) async {
    notice = e.reason == SessionEndReason.loggedOut ? null : e.message;
    await _route();
  }

  Future<void> _route() async {
    final deviceId = await services.device.deviceId();
    if (deviceId == null) {
      stage = AppStage.enrollment;
    } else if (!services.auth.isLoggedIn) {
      stage = AppStage.login;
    } else {
      stage = AppStage.home;
    }
    if (stage == AppStage.home) {
      _syncTimer ??= Timer.periodic(syncInterval, (_) => services.outbox.flush());
      unawaited(services.outbox.flush());
    } else {
      _syncTimer?.cancel();
      _syncTimer = null;
    }
    notifyListeners();
  }
}
