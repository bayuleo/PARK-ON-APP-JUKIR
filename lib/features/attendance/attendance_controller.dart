import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_service.dart';
import '../../data/outbox.dart';
import '../../data/queued_command.dart';
import '../shift/models.dart';
import '../shift/shift_repository.dart';
import 'attendance_logic.dart';
import 'location_service.dart';

/// State beranda: data shift hari ini, tarif tersimpan, dan presensi GPS.
class AttendanceController extends ChangeNotifier {
  AttendanceController({
    required AuthService auth,
    required ShiftRepository shifts,
    required Outbox outbox,
    required LocationService location,
    DateTime Function()? clock,
  })  : _auth = auth,
        _shifts = shifts,
        _outbox = outbox,
        _location = location,
        _clock = clock ?? DateTime.now {
    _completedSub = _outbox.completed.listen(_onCommandCompleted);
    _outbox.addListener(_onOutboxChanged);
  }

  final AuthService _auth;
  final ShiftRepository _shifts;
  final Outbox _outbox;
  final LocationService _location;
  final DateTime Function() _clock;
  late final StreamSubscription<QueuedCommand> _completedSub;

  FieldToday? today;
  Map<String, List<TariffPlan>> tariffs = {};

  /// Data [today] diambil dari cache karena server tidak terjangkau.
  bool offline = false;
  bool loading = false;

  /// Sedang mengambil GPS / mengirim presensi.
  bool busy = false;
  StatusMessage? message;
  LocationProblem? locationProblem;
  List<QueuedCommand> pending = [];
  List<QueuedCommand> recent = [];
  bool _disposed = false;

  DutyState get duty =>
      dutyState(open: today?.openAttendance, pending: pending);

  /// Lokasi tempat petugas sedang bertugas (dari server atau clock-in yang belum terkirim).
  String? get activeLocationId {
    for (final c in pending.reversed) {
      if (c.command == 'clock_in') return c.payload['location_id'] as String?;
      if (c.command == 'clock_out') return null;
    }
    return today?.openAttendance?.locationId;
  }

  /// Muat cache dulu (cepat, offline), lalu ambil data terbaru dari server.
  Future<void> start() async {
    final cached = await _shifts.cachedToday();
    if (cached != null) {
      today = cached;
      tariffs = {
        for (final p in cached.placements)
          p.locationId: await _shifts.cachedTariffs(p.locationId),
      };
    }
    await _reloadQueue();
    _notify();
    await refresh();
  }

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    _notify();
    try {
      final t = await _shifts.fetchToday();
      today = t;
      offline = false;
      tariffs = await _shifts.syncTariffs(t.placements.map((p) => p.locationId));
      unawaited(_outbox.flush());
    } on SessionEndedException {
      // AppController memindahkan ke layar login/aktivasi.
    } on ApiFailure catch (e) {
      offline = today != null;
      if (today == null) {
        message = StatusMessage(e.userMessage, Tone.error);
      }
    } finally {
      loading = false;
      await _reloadQueue();
      _notify();
    }
  }

  Future<void> clockIn(Placement placement) =>
      _submit('clock_in', placement.locationId);

  Future<void> clockOut() => _submit('clock_out', activeLocationId);

  Future<void> retryQueue() async {
    await _outbox.flush(force: true);
    await _reloadQueue();
    _notify();
  }

  Future<void> openLocationSettings() async {
    final p = locationProblem;
    if (p != null) await _location.openSettingsFor(p);
  }

  @override
  void dispose() {
    _disposed = true;
    _completedSub.cancel();
    _outbox.removeListener(_onOutboxChanged);
    super.dispose();
  }

  // ---------------------------------------------------------------------------

  Future<void> _submit(String action, String? locationId) async {
    if (busy) return;
    final employeeId = _auth.employeeId;
    if (employeeId == null) return;
    // Waktu kejadian = saat tombol ditekan, bukan saat GPS didapat/terkirim.
    final pressedAt = _clock();
    busy = true;
    message = null;
    locationProblem = null;
    _notify();
    try {
      final LocationFix fix;
      try {
        fix = await _location.currentFix();
      } on LocationProblem catch (p) {
        locationProblem = p;
        message = StatusMessage(p.message, Tone.error);
        return;
      }
      final cmd = await _outbox.enqueue(
        command: action,
        employeeId: employeeId,
        occurredAt: pressedAt,
        payload: {
          'action': action,
          if (action == 'clock_in' && locationId != null) 'location_id': locationId,
          'lat': fix.lat,
          'lng': fix.lng,
        },
      );
      final sent = await _outbox.send(cmd);
      message = describeAttendance(sent);
      if (sent.status == CommandStatus.done && sent.outcome == 'accepted') {
        unawaited(refresh());
      }
    } finally {
      busy = false;
      await _reloadQueue();
      _notify();
    }
  }

  void _onCommandCompleted(QueuedCommand c) {
    // Perintah lama dari antrian baru terkirim: segarkan status dari server.
    if (!busy && c.outcome == 'accepted') unawaited(refresh());
  }

  void _onOutboxChanged() {
    unawaited(_reloadQueue().then((_) => _notify()));
  }

  Future<void> _reloadQueue() async {
    pending = await _outbox.pending();
    recent = await _outbox.recent(limit: 10);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
