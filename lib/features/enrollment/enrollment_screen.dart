import 'package:flutter/material.dart';

import '../../app/app.dart';
import '../../app/app_controller.dart';
import '../../core/api/api_exception.dart';
import '../../core/format.dart';

/// Aktivasi HP (sekali per HP) dengan kode dari web admin.
class EnrollmentScreen extends StatefulWidget {
  const EnrollmentScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<EnrollmentScreen> createState() => _EnrollmentScreenState();
}

class _EnrollmentScreenState extends State<EnrollmentScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final formatted = formatEnrollmentCode(value);
    if (formatted != value) {
      _code.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }
    setState(() => _error = null);
  }

  Future<void> _submit() async {
    final code = _code.text;
    if (!isCompleteEnrollmentCode(code)) {
      setState(() => _error = 'Kode aktivasi berbentuk XXXX-XXXX-XX.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.controller.services.auth.enroll(code);
      await widget.controller.onEnrolled();
    } on ApiException catch (e) {
      final msg = e.code == 'enrollment_invalid'
          ? 'Kode salah, sudah dipakai, atau lewat 24 jam. Minta kode baru ke admin.'
          : e.userMessage;
      if (mounted) setState(() => _error = msg);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notice = widget.controller.notice;
    final server = widget.controller.services.config.apiBaseUrl;
    return Scaffold(
      appBar: AppBar(title: const Text('Aktivasi HP')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (notice != null) NoticeBanner(text: notice, isError: true),
            Text(
              'HP ini belum terdaftar. Masukkan kode aktivasi dari admin '
              '(berlaku 24 jam, sekali pakai).',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _code,
              enabled: !_busy,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
              enableSuggestions: false,
              style: const TextStyle(fontSize: 24, letterSpacing: 2, fontFamily: 'monospace'),
              decoration: InputDecoration(
                labelText: 'Kode aktivasi',
                hintText: 'K7Q2-M9XT-4H',
                errorText: _error,
                errorMaxLines: 3,
              ),
              onChanged: _onChanged,
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox.square(
                      dimension: 24, child: CircularProgressIndicator(strokeWidth: 3))
                  : const Text('Aktifkan HP'),
            ),
            const SizedBox(height: 32),
            Text('Server: $server',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
