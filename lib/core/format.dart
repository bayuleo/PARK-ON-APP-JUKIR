/// Ubah nomor HP yang diketik petugas menjadi E.164 Indonesia (`+62...`).
/// Mengembalikan null jika bukan nomor yang masuk akal.
///
/// Contoh: `0812-3456-7890`, `62812...`, `812...`, `+62 812...` -> `+62812...`.
String? normalizePhone(String input) {
  final hasPlus = input.trim().startsWith('+');
  final digits = input.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;
  String e164;
  if (hasPlus) {
    e164 = '+$digits';
  } else if (digits.startsWith('62')) {
    e164 = '+$digits';
  } else if (digits.startsWith('0')) {
    e164 = '+62${digits.substring(1)}';
  } else if (digits.startsWith('8')) {
    e164 = '+62$digits';
  } else {
    return null;
  }
  // E.164: maksimal 15 digit setelah '+'. Nomor HP Indonesia: +62 8xx, 10-13 digit nasional.
  if (!RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(e164)) return null;
  return e164;
}

/// Rapikan kode aktivasi `XXXX-XXXX-XX` saat diketik: huruf besar, tanpa
/// karakter lain, tanda hubung otomatis. Server juga menormalkan kode.
String formatEnrollmentCode(String input) {
  final raw = input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  final clipped = raw.length > 10 ? raw.substring(0, 10) : raw;
  final b = StringBuffer();
  for (var i = 0; i < clipped.length; i++) {
    if (i == 4 || i == 8) b.write('-');
    b.write(clipped[i]);
  }
  return b.toString();
}

bool isCompleteEnrollmentCode(String formatted) =>
    RegExp(r'^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{2}$').hasMatch(formatted);

/// `Rp2.000`
String formatRupiah(int amount) {
  final s = amount.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return '${amount < 0 ? '-' : ''}Rp$b';
}

/// Jam lokal HP, `07:05`.
String formatClock(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.hour)}:${two(l.minute)}';
}

/// `4 Des 2026 07:05`
String formatDateTime(DateTime t) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];
  final l = t.toLocal();
  return '${l.day} ${months[l.month - 1]} ${l.year} ${formatClock(l)}';
}
