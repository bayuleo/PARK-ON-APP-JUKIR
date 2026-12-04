import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/format.dart';
import '../../data/queued_command.dart';
import '../attendance/attendance_controller.dart';
import '../attendance/attendance_logic.dart';
import '../shift/models.dart';

/// Beranda petugas: penempatan hari ini + presensi GPS + antrian yang belum terkirim.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final AttendanceController _att;

  @override
  void initState() {
    super.initState();
    final s = widget.controller.services;
    _att = AttendanceController(
      auth: s.auth,
      shifts: s.shifts,
      outbox: s.outbox,
      location: s.location,
    );
    unawaited(_att.start());
  }

  @override
  void dispose() {
    _att.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    final services = widget.controller.services;
    final pending = await services.outbox.pending();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keluar?'),
        content: Text(pending.isEmpty
            ? 'Anda perlu login lagi untuk memakai app.'
            : 'Masih ada ${pending.length} data yang belum terkirim. Data akan dikirim '
                'setelah Anda login lagi di HP ini. Tetap keluar?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Keluar')),
        ],
      ),
    );
    if (ok == true) await services.auth.logout();
  }

  Future<void> _pickPlacementAndClockIn(List<Placement> placements) async {
    if (placements.length == 1) return _att.clockIn(placements.first);
    final chosen = await showModalBottomSheet<Placement>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Pilih lokasi clock-in')),
            for (final p in placements)
              ListTile(
                leading: const Icon(Icons.place_outlined),
                title: Text(p.locationName),
                subtitle: Text('Shift ${p.shiftStart}-${p.shiftEnd}'),
                onTap: () => Navigator.pop(ctx, p),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) await _att.clockIn(chosen);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _att,
      builder: (context, _) {
        final today = _att.today;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Park-On Jukir'),
            actions: [
              IconButton(
                tooltip: 'Muat ulang',
                onPressed: _att.loading ? null : _att.refresh,
                icon: const Icon(Icons.refresh),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'logout') unawaited(_logout());
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'logout', child: Text('Keluar')),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: _att.refresh,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_att.loading) const LinearProgressIndicator(),
                  if (today == null && !_att.loading && _att.message == null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Belum ada data. Tarik ke bawah untuk memuat.'),
                    ),
                  if (today != null) ..._buildToday(context, today),
                  if (_att.message != null) _MessageCard(message: _att.message!, att: _att),
                  if (today != null) _buildDutyCard(context, today),
                  _buildQueue(context),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildToday(BuildContext context, FieldToday today) {
    final text = Theme.of(context).textTheme;
    return [
      Text(today.employee.fullName, style: text.headlineSmall),
      Text('Tanggal tugas: ${today.date}', style: text.bodyMedium),
      if (_att.offline)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Offline. Data terakhir dimuat ${formatDateTime(today.fetchedAt)}.',
            style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
          ),
        ),
      const SizedBox(height: 16),
      if (today.placements.isEmpty)
        const Card(
          child: ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Tidak ada penempatan hari ini'),
            subtitle: Text('Hubungi admin jika seharusnya Anda bertugas.'),
          ),
        ),
      for (final p in today.placements) _PlacementCard(placement: p, tariffs: _att.tariffs[p.locationId] ?? const []),
    ];
  }

  Widget _buildDutyCard(BuildContext context, FieldToday today) {
    final duty = _att.duty;
    final scheme = Theme.of(context).colorScheme;
    final open = today.openAttendance;
    final activeLoc = _att.activeLocationId;
    final activeName = activeLoc == null ? null : today.placementAt(activeLoc)?.locationName;

    final String status = switch (duty) {
      DutyState.offDuty => 'Belum clock-in',
      DutyState.onDuty =>
        'Bertugas sejak ${open == null ? '-' : formatClock(open.clockInAt)}${activeName == null ? '' : ' di $activeName'}',
      DutyState.clockInPending => 'Clock-in menunggu terkirim${activeName == null ? '' : ' ($activeName)'}',
      DutyState.clockOutPending => 'Clock-out menunggu terkirim',
    };

    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Presensi', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(status, style: Theme.of(context).textTheme.bodyLarge),
            const SizedBox(height: 16),
            if (canClockIn(duty))
              FilledButton.icon(
                onPressed: _att.busy || today.placements.isEmpty
                    ? null
                    : () => _pickPlacementAndClockIn(today.placements),
                icon: _att.busy ? const _Spinner() : const Icon(Icons.login),
                label: const Text('Clock-in'),
              ),
            if (canClockOut(duty))
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: scheme.tertiary),
                onPressed: _att.busy ? null : _att.clockOut,
                icon: _att.busy ? const _Spinner() : const Icon(Icons.logout),
                label: const Text('Clock-out'),
              ),
            const SizedBox(height: 8),
            Text(
              'Lokasi GPS diambil saat tombol ditekan.',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQueue(BuildContext context) {
    final pending = _att.pending;
    if (pending.isEmpty && _att.recent.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: const Text('Riwayat di HP ini'),
            subtitle: Text(pending.isEmpty
                ? 'Semua data sudah terkirim.'
                : '${pending.length} data belum terkirim'),
            trailing: pending.isEmpty
                ? null
                : TextButton(onPressed: _att.retryQueue, child: const Text('Kirim sekarang')),
          ),
          for (final c in _att.recent) _QueueTile(command: c),
        ],
      ),
    );
  }
}

class _PlacementCard extends StatelessWidget {
  const _PlacementCard({required this.placement, required this.tariffs});

  final Placement placement;
  final List<TariffPlan> tariffs;

  @override
  Widget build(BuildContext context) {
    final loc = placement.location;
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.local_parking),
        title: Text(placement.locationName),
        subtitle: Text('Shift ${placement.shiftStart}-${placement.shiftEnd}'
            '${loc != null && !loc.isActive ? ' · lokasi ${loc.status}' : ''}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (loc != null) Text('Kode ${loc.code} · radius ${loc.geofenceM ?? '-'}m'),
          const SizedBox(height: 4),
          if (tariffs.isEmpty) const Text('Tarif belum tersimpan.'),
          for (final t in tariffs)
            Text('${vehicleTypeLabels[t.vehicleType] ?? t.vehicleType}: '
                '${formatRupiah(t.baseAmount)} (${t.scheme})'),
        ],
      ),
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({required this.command});

  final QueuedCommand command;

  @override
  Widget build(BuildContext context) {
    final msg = describeAttendance(command);
    final icon = switch (command.status) {
      CommandStatus.pending => Icons.schedule,
      CommandStatus.failed => Icons.error_outline,
      CommandStatus.done => msg.tone == Tone.success ? Icons.check_circle_outline : Icons.info_outline,
    };
    return ListTile(
      dense: true,
      leading: Icon(icon),
      title: Text('${command.command == 'clock_in' ? 'Clock-in' : 'Clock-out'} · ${formatClock(command.occurredAt)}'),
      subtitle: Text(msg.text, maxLines: 3, overflow: TextOverflow.ellipsis),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message, required this.att});

  final StatusMessage message;
  final AttendanceController att;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (message.tone) {
      Tone.success => (scheme.primaryContainer, scheme.onPrimaryContainer),
      Tone.warning => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      Tone.error => (scheme.errorContainer, scheme.onErrorContainer),
      Tone.info => (scheme.secondaryContainer, scheme.onSecondaryContainer),
    };
    final problem = att.locationProblem;
    return Card(
      color: bg,
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message.text, style: TextStyle(color: fg, fontSize: 16)),
            if (problem != null && problem.needsSettings)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: att.openLocationSettings,
                  child: const Text('Buka Pengaturan'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
        dimension: 20,
        child: CircularProgressIndicator(strokeWidth: 2.5),
      );
}
