import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../storage/secure_store.dart';

/// Identitas HP jukir: pasangan kunci Ed25519 + `device_id` dari backend.
///
/// Seed kunci privat (32 byte) disimpan di [SecureStore], yang di Android
/// dienkripsi dengan kunci di Android Keystore. Keystore baru mendukung Ed25519
/// langsung mulai Android 13, jadi seed dibungkus seperti ini supaya jalan di
/// semua versi. Kunci privat dipakai menandatangani karcis QR offline (tahap 2).
class DeviceIdentity {
  DeviceIdentity(this._store);

  static const _kSeed = 'device.ed25519_seed';
  static const _kDeviceId = 'device.id';
  static const _kTenantId = 'device.tenant_id';

  final SecureStore _store;
  final _ed25519 = Ed25519();

  Future<String?> deviceId() => _store.read(_kDeviceId);

  Future<String?> tenantId() => _store.read(_kTenantId);

  /// Kunci publik (base64 standar, 32 byte) untuk dikirim saat aktivasi.
  /// Membuat pasangan kunci baru jika belum ada. Kunci yang sama dipakai ulang
  /// bila aktivasi gagal lalu dicoba lagi.
  Future<String> publicKeyForEnrollment() async {
    final kp = await _keyPairOrCreate();
    final pub = await kp.extractPublicKey();
    return base64Encode(pub.bytes);
  }

  Future<void> saveEnrollment({
    required String deviceId,
    required String tenantId,
  }) async {
    await _store.write(_kDeviceId, deviceId);
    await _store.write(_kTenantId, tenantId);
  }

  /// Pasangan kunci perangkat, atau null jika belum dibuat.
  Future<SimpleKeyPair?> keyPair() async {
    final raw = await _store.read(_kSeed);
    if (raw == null) return null;
    return _ed25519.newKeyPairFromSeed(base64Decode(raw));
  }

  /// Tanda tangan Ed25519 atas [message] (untuk karcis QR offline, tahap 2).
  Future<List<int>> sign(List<int> message) async {
    final kp = await keyPair();
    if (kp == null) {
      throw StateError('Kunci perangkat belum dibuat');
    }
    final sig = await _ed25519.sign(message, keyPair: kp);
    return sig.bytes;
  }

  /// Dipanggil saat perangkat dicabut admin: HP harus diaktivasi ulang
  /// dengan kode baru dan kunci baru.
  Future<void> clear() async {
    await _store.delete(_kDeviceId);
    await _store.delete(_kTenantId);
    await _store.delete(_kSeed);
  }

  Future<SimpleKeyPair> _keyPairOrCreate() async {
    final existing = await keyPair();
    if (existing != null) return existing;
    final kp = await _ed25519.newKeyPair();
    final seed = await kp.extractPrivateKeyBytes();
    await _store.write(_kSeed, base64Encode(seed));
    return kp;
  }
}
