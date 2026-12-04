import 'package:flutter/material.dart';

import '../../app/app.dart';
import '../../app/app_controller.dart';
import '../../core/api/api_exception.dart';
import '../../core/format.dart';

/// Login jukir: nomor HP + password di perangkat terdaftar.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _showPassword = false;
  String? _phoneError;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final phone = normalizePhone(_phone.text);
    setState(() {
      _phoneError = phone == null ? 'Nomor HP tidak valid, mis. 0812 3456 7890' : null;
      _error = _password.text.isEmpty ? 'Password wajib diisi.' : null;
    });
    if (phone == null || _password.text.isEmpty) return;

    setState(() => _busy = true);
    try {
      await widget.controller.services.auth.login(phone: phone, password: _password.text);
      await widget.controller.onLoggedIn();
    } on ApiException catch (e) {
      // Pesan dari server sudah berbahasa Indonesia (mis. akun terkunci 15 menit).
      final msg = switch (e.code) {
        'invalid_credentials' => 'Nomor HP atau password salah.',
        _ => e.userMessage,
      };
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
    return Scaffold(
      appBar: AppBar(title: const Text('Masuk Petugas')),
      body: SafeArea(
        child: AutofillGroup(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              if (notice != null) NoticeBanner(text: notice),
              if (_error != null) NoticeBanner(text: _error!, isError: true),
              TextField(
                controller: _phone,
                enabled: !_busy,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumber],
                textInputAction: TextInputAction.next,
                style: const TextStyle(fontSize: 20),
                decoration: InputDecoration(
                  labelText: 'Nomor HP',
                  hintText: '0812 3456 7890',
                  prefixIcon: const Icon(Icons.phone_android),
                  errorText: _phoneError,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _password,
                enabled: !_busy,
                obscureText: !_showPassword,
                autofillHints: const [AutofillHints.password],
                style: const TextStyle(fontSize: 20),
                decoration: InputDecoration(
                  labelText: 'Password',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: _showPassword ? 'Sembunyikan' : 'Tampilkan',
                    icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _showPassword = !_showPassword),
                  ),
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox.square(
                        dimension: 24, child: CircularProgressIndicator(strokeWidth: 3))
                    : const Text('Masuk'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
