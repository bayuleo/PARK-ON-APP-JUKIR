# Park-On Jukir

App Android untuk juru parkir (jukir) Park-On. Dibangun dengan Flutter dan bekerja offline-first: perintah lapangan disimpan di HP dulu, lalu dikirim ke backend.

- Backend dan kontrak API: [`bayuleo/PARK-ON-BACKEND`](https://github.com/bayuleo/PARK-ON-BACKEND), file `api/openapi.yaml` (v0.3.1)
- Aturan untuk engineer dan AI agent: [AGENTS.md](AGENTS.md)

## Fitur yang sudah ada (S1)

| Fitur | Endpoint |
|---|---|
| Aktivasi HP dengan kode dari web admin + kunci Ed25519 | `POST /v1/field/devices/enroll` |
| Login nomor HP + password | `POST /v1/field/login` |
| Token akses 15 menit, refresh otomatis (diserialkan), logout | `POST /v1/auth/refresh`, `/logout` |
| Data shift hari ini (penempatan, lokasi, presensi terbuka), disimpan untuk offline | `GET /v1/field/me` |
| Tarif per lokasi, disimpan untuk offline | `GET /v1/field/tariffs` |
| Presensi clock-in/out dengan GPS (tolak lokasi palsu/perkiraan), antrian offline | `POST /v1/field/attendance` |

Belum: daftar kendaraan, tap kartu, `/v1/field/sync` (S2); karcis QR + printer (tahap 2).

## Mulai (pertama kali)

Repo ini tidak menyimpan file Gradle hasil generate. Buat sekali:

```
flutter create . --platforms=android --org id.parkon --project-name park_on_jukir
flutter pub get
```

`flutter create` tidak menimpa file yang sudah ada (manifest, `lib/`, `pubspec.yaml`). Setelah itu:

1. Di `android/app/build.gradle.kts`, pastikan `minSdk` minimal **24** (flutter_secure_storage butuh 23, geolocator/sqflite aman di 24).
2. Commit folder `android/` yang baru dibuat (kecuali yang ada di `.gitignore`).

## Menjalankan

```
# Emulator -> backend di laptop yang sama (default)
flutter run

# HP fisik di jaringan kantor -> dev server Kepanjen
flutter run --dart-define=API_BASE_URL=http://192.168.100.37:8080

flutter analyze
flutter test
```

HTTP biasa (tanpa TLS) hanya diizinkan di **build debug** dan hanya ke `192.168.100.37`, `10.0.2.2`, `localhost` (`android/app/src/debug/res/xml/network_security_config_debug.xml`). Build release wajib HTTPS.

## Mencoba alur lengkap di dev server

1. Web admin: buat pegawai jukir dengan `initial_password` (akun login nomor HP), buat lokasi dengan koordinat + radius, buat penempatan hari ini.
2. Web admin: Perangkat > tambah HP, salin kode `XXXX-XXXX-XX` (berlaku 24 jam).
3. App: masukkan kode -> login -> Clock-in.

## Struktur

```
lib/
  main.dart                     susun dependensi
  app/                          MaterialApp, AppController (aktivasi/login/beranda), Services
  core/api/                     ApiTransport (HTTP), ApiException
  core/auth/                    AuthService: enroll, login, refresh, logout
  core/device/                  DeviceIdentity: kunci Ed25519 + device_id
  core/storage/                 SecureStore (flutter_secure_storage)
  data/                         LocalDb (sqflite), antrian perintah (Outbox)
  features/enrollment|login|home
  features/shift/               /v1/field/me + tarif, model
  features/attendance/          GPS, logika presensi, controller
test/                           unit test (tanpa plugin; pakai MockClient + store di memori)
```
