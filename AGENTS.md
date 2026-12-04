# Panduan untuk AI agent dan engineer

Berlaku untuk semua AI coding agent (Claude, Codex, Gemini, Copilot, dll.) dan anggota tim.
Bahasa dokumentasi, komentar kode, dan teks UI: Indonesia. Nama identifier kode: Inggris.

## Konteks

- App Android untuk juru parkir (jukir) Park-On. HP jukir adalah perangkat perusahaan.
- Backend: `bayuleo/PARK-ON-BACKEND`. **Kontrak API di `api/openapi.yaml` adalah sumber kebenaran.** Jika app butuh perubahan API, ubah spec di repo backend dulu.
- Aturan bisnis yang mengikat (plat, saldo, karcis QR): lihat `AGENTS.md` di repo backend dan knowledge base `bayuleo/PARK-ON`.

## Aturan perintah lapangan (offline-first)

- Setiap perintah ke `/v1/field/*` yang mengubah data lewat `Outbox` (`lib/data/outbox.dart`). Jangan memanggil endpoint perintah langsung dari UI.
- `client_txn_id` adalah UUIDv7 yang dibuat di HP. Perintah **disimpan ke SQLite sebelum dikirim**. ID tidak pernah diganti saat kirim ulang.
- `occurred_at` adalah waktu kejadian di HP (saat tombol ditekan), bukan waktu kirim. Server menolak jika lebih dari 5 menit di masa depan atau lebih dari 7 hari lalu.
- Balasan 200 berarti selesai, apa pun `outcome`-nya. Penolakan bisnis (`outside_radius`, `no_placement`, saldo kurang, dst.) **tidak boleh diulang**.
- Jaringan putus, 5xx, 408, 429, atau 401 membuat perintah tetap `pending` dan dicoba lagi dengan backoff. 4xx lain berarti `failed` dan tidak diulang.
- Urutan kirim FIFO: perintah berhenti di kegagalan sementara pertama, supaya urutan clock_in -> clock_out terjaga.
- Perintah terikat `employee_id` pembuatnya, dan hanya dikirim dengan sesi pegawai itu.
- Perintah S2 (tap, kendaraan, sync batch) ditambah di `Outbox.endpoints`, dan nama perintahnya mengikuti `SyncCommand.command` di spec.

## Token dan perangkat

- Token akses berlaku 15 menit. Refresh token berlaku 30 hari dan **sekali pakai**. Refresh harus diserialkan (`AuthService._refresh`). Jangan menambah jalur refresh lain.
- Refresh/login 401 `device_not_active` berarti perangkat dicabut. App menghapus device_id dan kunci, lalu kembali ke layar aktivasi.
- Seed Ed25519 hanya ada di `SecureStore`. Seed tidak boleh dicatat di log, dikirim ke server, atau ikut backup (`allowBackup=false`).

## Error

- Format error backend: `{"code","message","request_id"}`. Tampilkan `message` ke petugas, dan pakai `code` untuk logika. Kode yang dipakai app ada di `ApiException`.

## Database lokal

- sqflite (`lib/data/local_db.dart`). Untuk mengubah skema, naikkan versi dan tambah langkah `onUpgrade`. **Jangan ubah langkah yang sudah dirilis.** Antrian di HP petugas tidak boleh hilang saat update app.

## Keamanan

- Tidak ada password, token, kunci, atau keystore rilis di repo.
- HTTP tanpa TLS hanya boleh di build debug (`android/app/src/debug`).

## Perintah

```
flutter analyze
flutter test
flutter run --dart-define=API_BASE_URL=http://192.168.100.37:8080
```
