/// قواعد تحقق موحّدة لمدخلات النماذج.
library;

String? requiredText(String? v, {int maxLength = 200}) {
  final s = v?.trim() ?? '';
  if (s.isEmpty) return 'هذا الحقل مطلوب';
  if (s.length > maxLength) return 'تجاوز الحد الأقصى ($maxLength حرفًا)';
  return null;
}

String? optionalText(String? v, {int maxLength = 500}) {
  final s = v?.trim() ?? '';
  if (s.length > maxLength) return 'تجاوز الحد الأقصى ($maxLength حرفًا)';
  return null;
}

/// رقم جوال: أرقام ومسافات وشرطات وعلامة + في البداية، بطول معقول.
String? phoneNumber(String? v) {
  final s = v?.trim() ?? '';
  if (s.isEmpty) return null;
  final cleaned = s.replaceAll(RegExp(r'[\s-]'), '');
  if (!RegExp(r'^\+?\d{7,15}$').hasMatch(cleaned)) {
    return 'رقم جوال غير صالح';
  }
  return null;
}

/// بريد إلكتروني اختياري.
String? emailAddress(String? v) {
  final s = v?.trim() ?? '';
  if (s.isEmpty) return null;
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s)) {
    return 'بريد إلكتروني غير صالح';
  }
  return null;
}

/// كمية عشرية موجبة لا تزيد عن ثلاث خانات عشرية، تعيد قيمتها بألف.
int? parseQuantityMilli(String raw) {
  final s = raw.trim().replaceAll('٫', '.');
  if (s.isEmpty) return null;
  final parts = s.split('.');
  if (parts.length > 2) return null;
  final whole = parts[0].isEmpty ? '0' : parts[0];
  final frac = parts.length == 2 ? parts[1] : '';
  if (!RegExp(r'^\d+$').hasMatch(whole)) return null;
  if (frac.length > 3) return null;
  if (frac.isNotEmpty && !RegExp(r'^\d+$').hasMatch(frac)) return null;
  return int.parse(whole) * 1000 +
      (frac.isEmpty ? 0 : int.parse(frac.padRight(3, '0')));
}

/// تنسيق الكمية المخزنة بالألف إلى نص عرض.
String formatQuantity(int milli) {
  final whole = milli ~/ 1000;
  final frac = milli % 1000;
  if (frac == 0) return whole.toString();
  final f = frac.toString().padLeft(3, '0').replaceAll(RegExp(r'0+$'), '');
  return '$whole.$f';
}
