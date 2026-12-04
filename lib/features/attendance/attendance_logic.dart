import '../../data/queued_command.dart';
import '../shift/models.dart';

/// Status tugas petugas yang ditampilkan di beranda.
enum DutyState {
  offDuty,
  onDuty,

  /// Clock-in tersimpan di HP, belum terkirim. Petugas dianggap bertugas.
  clockInPending,

  /// Clock-out tersimpan di HP, belum terkirim. Petugas dianggap selesai.
  clockOutPending,
}

bool _isClock(QueuedCommand c) =>
    c.command == 'clock_in' || c.command == 'clock_out';

/// Gabungan data server (`open_attendance`) dan antrian lokal yang belum terkirim.
DutyState dutyState({
  required OpenAttendance? open,
  required List<QueuedCommand> pending,
}) {
  final clocks = pending.where(_isClock).toList();
  if (clocks.isNotEmpty) {
    return clocks.last.command == 'clock_in'
        ? DutyState.clockInPending
        : DutyState.clockOutPending;
  }
  return open != null ? DutyState.onDuty : DutyState.offDuty;
}

bool canClockIn(DutyState s) =>
    s == DutyState.offDuty || s == DutyState.clockOutPending;

bool canClockOut(DutyState s) =>
    s == DutyState.onDuty || s == DutyState.clockInPending;

enum Tone { success, warning, error, info }

class StatusMessage {
  const StatusMessage(this.text, this.tone);

  final String text;
  final Tone tone;
}

/// Pesan untuk petugas dari status perintah presensi di antrian.
StatusMessage describeAttendance(QueuedCommand c) {
  final isIn = c.command == 'clock_in';
  final verb = isIn ? 'Clock-in' : 'Clock-out';
  switch (c.status) {
    case CommandStatus.pending:
      return StatusMessage(
        '$verb tersimpan di HP dan akan dikirim otomatis saat ada sinyal.'
        '${c.lastError != null ? '\n(${c.lastError})' : ''}',
        Tone.warning,
      );
    case CommandStatus.failed:
      return StatusMessage('$verb ditolak: ${c.lastError ?? 'kesalahan tidak dikenal'}', Tone.error);
    case CommandStatus.done:
      break;
  }

  final r = c.result ?? const {};
  final distance = (r['distance_m'] as num?)?.toInt();
  final radius = (r['radius_m'] as num?)?.toInt();
  switch (c.outcome) {
    case 'accepted':
      final within = r['within_radius'] as bool?;
      final where = distance == null ? '' : ' (${distance}m dari titik lokasi)';
      if (!isIn && within == false) {
        return StatusMessage('Clock-out tercatat di luar radius$where.', Tone.warning);
      }
      return StatusMessage('$verb tercatat$where.', Tone.success);
    case 'outside_radius':
      return StatusMessage(
        'Di luar radius: Anda ${distance ?? '?'}m dari titik lokasi, batasnya ${radius ?? '?'}m. '
        'Mendekat ke lokasi lalu coba lagi.',
        Tone.error,
      );
    case 'no_placement':
      return const StatusMessage(
          'Anda tidak punya penempatan di lokasi ini hari ini. Hubungi admin.', Tone.error);
    case 'already_clocked_in':
      return const StatusMessage('Anda sudah clock-in sebelumnya.', Tone.info);
    case 'not_clocked_in':
      return const StatusMessage('Belum ada clock-in yang terbuka.', Tone.info);
    case 'location_inactive':
      return const StatusMessage('Lokasi ini sedang tidak aktif. Hubungi admin.', Tone.error);
    case 'location_no_coordinates':
      return const StatusMessage(
          'Titik GPS lokasi belum diatur admin, presensi belum bisa dicatat.', Tone.error);
    default:
      return StatusMessage('$verb diproses (hasil: ${c.outcome ?? '-'}).', Tone.info);
  }
}
