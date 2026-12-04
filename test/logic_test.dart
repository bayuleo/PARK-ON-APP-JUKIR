import 'package:flutter_test/flutter_test.dart';
import 'package:park_on_jukir/core/format.dart';
import 'package:park_on_jukir/core/geo.dart';
import 'package:park_on_jukir/data/queued_command.dart';
import 'package:park_on_jukir/features/attendance/attendance_logic.dart';
import 'package:park_on_jukir/features/shift/models.dart';

QueuedCommand cmd(String command, {CommandStatus status = CommandStatus.pending, Map<String, dynamic>? result}) =>
    QueuedCommand(
      clientTxnId: 'id-$command-${status.name}',
      employeeId: 'emp-1',
      command: command,
      payload: const {},
      occurredAt: DateTime.utc(2026, 12, 4, 1),
      createdAt: DateTime.utc(2026, 12, 4, 1),
      status: status,
      result: result,
    );

void main() {
  group('normalizePhone', () {
    test('format umum petugas', () {
      expect(normalizePhone('0812-3456-7890'), '+6281234567890');
      expect(normalizePhone('081234567890'), '+6281234567890');
      expect(normalizePhone('6281234567890'), '+6281234567890');
      expect(normalizePhone('+62 812 3456 7890'), '+6281234567890');
      expect(normalizePhone('81234567890'), '+6281234567890');
    });
    test('tidak valid', () {
      expect(normalizePhone(''), isNull);
      expect(normalizePhone('abc'), isNull);
      expect(normalizePhone('0812'), isNull);
      expect(normalizePhone('1234567890'), isNull);
    });
  });

  test('formatEnrollmentCode', () {
    expect(formatEnrollmentCode('k7q2m9xt4h'), 'K7Q2-M9XT-4H');
    expect(formatEnrollmentCode('K7Q2-M9'), 'K7Q2-M9');
    expect(formatEnrollmentCode('k7q2 m9xt 4h zz'), 'K7Q2-M9XT-4H');
    expect(isCompleteEnrollmentCode('K7Q2-M9XT-4H'), isTrue);
    expect(isCompleteEnrollmentCode('K7Q2-M9XT'), isFalse);
  });

  test('formatRupiah', () {
    expect(formatRupiah(0), 'Rp0');
    expect(formatRupiah(2000), 'Rp2.000');
    expect(formatRupiah(1250000), 'Rp1.250.000');
  });

  test('distanceMeters kira-kira benar', () {
    // 0,001 derajat lintang ~ 111 m
    final d = distanceMeters(-8.0, 112.0, -8.001, 112.0);
    expect(d, closeTo(111, 1));
  });

  group('dutyState', () {
    final open = OpenAttendance(id: 'a', locationId: 'loc', clockInAt: DateTime.utc(2026));
    test('dari server', () {
      expect(dutyState(open: null, pending: const []), DutyState.offDuty);
      expect(dutyState(open: open, pending: const []), DutyState.onDuty);
    });
    test('antrian lokal menang atas data server', () {
      expect(dutyState(open: null, pending: [cmd('clock_in')]), DutyState.clockInPending);
      expect(dutyState(open: open, pending: [cmd('clock_out')]), DutyState.clockOutPending);
      expect(dutyState(open: null, pending: [cmd('clock_in'), cmd('clock_out')]), DutyState.clockOutPending);
    });
    test('tombol', () {
      expect(canClockIn(DutyState.offDuty), isTrue);
      expect(canClockOut(DutyState.clockInPending), isTrue);
      expect(canClockIn(DutyState.onDuty), isFalse);
    });
  });

  group('describeAttendance', () {
    test('outside_radius menampilkan jarak dan batas', () {
      final m = describeAttendance(cmd('clock_in', status: CommandStatus.done,
          result: {'outcome': 'outside_radius', 'distance_m': 250, 'radius_m': 100}));
      expect(m.tone, Tone.error);
      expect(m.text, contains('250m'));
      expect(m.text, contains('100m'));
    });
    test('clock-out di luar radius tetap tercatat', () {
      final m = describeAttendance(cmd('clock_out', status: CommandStatus.done,
          result: {'outcome': 'accepted', 'within_radius': false, 'distance_m': 400}));
      expect(m.tone, Tone.warning);
      expect(m.text, contains('Clock-out tercatat'));
    });
    test('semua outcome di spec punya pesan khusus', () {
      for (final o in ['accepted', 'outside_radius', 'no_placement', 'already_clocked_in',
          'not_clocked_in', 'location_inactive', 'location_no_coordinates']) {
        final m = describeAttendance(cmd('clock_in', status: CommandStatus.done, result: {'outcome': o}));
        expect(m.text, isNot(contains('hasil:')), reason: o);
      }
    });
    test('pending', () {
      expect(describeAttendance(cmd('clock_in')).tone, Tone.warning);
    });
  });

  test('FieldToday.fromJson sesuai bentuk /v1/field/me', () {
    final t = FieldToday.fromJson({
      'employee': {'id': 'e1', 'full_name': 'Budi', 'phone': '+6281', 'position': 'jukir', 'status': 'active'},
      'date': '2026-12-04',
      'placements': [
        {
          'id': 'p1', 'employee_id': 'e1', 'location_id': 'l1',
          'shift_start': '06:00', 'shift_end': '14:00', 'valid_from': '2026-12-01',
          'location': {'id': 'l1', 'code': 'LOC-ALUNALUN', 'name': 'Alun-alun', 'kind': 'tju',
            'status': 'active', 'lat': -8.16, 'lng': 112.57, 'geofence_m': 100},
        },
      ],
      'open_attendance': null,
    }, fetchedAt: DateTime.utc(2026));
    expect(t.employee.fullName, 'Budi');
    expect(t.placements.single.location!.geofenceM, 100);
    expect(t.openAttendance, isNull);
  });

  test('QueuedCommand toRow/fromRow bolak-balik', () {
    final c = cmd('clock_in').retryAt(DateTime.utc(2026, 12, 4, 2), 'offline');
    final back = QueuedCommand.fromRow(c.toRow());
    expect(back.attempts, 1);
    expect(back.nextAttemptAt, DateTime.utc(2026, 12, 4, 2));
    expect(back.lastError, 'offline');
    expect(back.status, CommandStatus.pending);
  });
}
