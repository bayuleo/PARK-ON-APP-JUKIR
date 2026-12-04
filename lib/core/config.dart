/// Konfigurasi build, diisi lewat `--dart-define`.
///
/// - `API_BASE_URL`: alamat backend. Default `http://10.0.2.2:8080`
///   (emulator Android -> backend di laptop yang sama).
///   Dev server kantor: `--dart-define=API_BASE_URL=http://192.168.100.37:8080`.
class AppConfig {
  const AppConfig({required this.apiBaseUrl});

  final Uri apiBaseUrl;

  factory AppConfig.fromEnvironment() {
    const raw = String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://10.0.2.2:8080',
    );
    return AppConfig(apiBaseUrl: Uri.parse(raw));
  }
}
