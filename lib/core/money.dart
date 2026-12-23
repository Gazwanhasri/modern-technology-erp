/// المبالغ في النظام كله أعداد صحيحة بأصغر وحدة للعملة (هللة/قرش)،
/// ولا تُستخدم `double` أبدًا في الحسابات المالية.
library;

/// تحويل مبلغ مُدخل كنص عشري (مثل "123.45") إلى أصغر وحدة (12345).
///
/// يقبل الفاصلة العربية `٫` وفواصل الآلاف. يعيد `null` عند صيغة غير صالحة.
int? parseMoney(String raw, {int decimals = 2}) {
  var s = raw.trim().replaceAll(',', '').replaceAll('٬', '');
  s = s.replaceAll('٫', '.');
  if (s.isEmpty || s == '.' || s == '-') return null;
  final negative = s.startsWith('-');
  if (negative) s = s.substring(1);
  if (s.startsWith('+')) s = s.substring(1);
  final parts = s.split('.');
  if (parts.length > 2) return null;
  final whole = parts[0].isEmpty ? '0' : parts[0];
  final frac = parts.length == 2 ? parts[1] : '';
  if (!RegExp(r'^\d+$').hasMatch(whole)) return null;
  if (frac.isNotEmpty && !RegExp(r'^\d+$').hasMatch(frac)) return null;
  if (frac.length > decimals) return null;
  final factor = _pow10(decimals);
  final value =
      int.parse(whole) * factor +
      (frac.isEmpty ? 0 : int.parse(frac.padRight(decimals, '0')));
  return negative ? -value : value;
}

int _pow10(int n) {
  var r = 1;
  for (var i = 0; i < n; i++) {
    r *= 10;
  }
  return r;
}

/// تنسيق أصغر وحدة إلى نص للعرض مع فواصل آلاف، دون علامة عملة.
String formatMoney(int minor, {int decimals = 2}) {
  final factor = _pow10(decimals);
  final negative = minor < 0;
  final abs = minor.abs();
  final whole = (abs ~/ factor).toString();
  final frac = (abs % factor).toString().padLeft(decimals, '0');
  final grouped = _groupThousands(whole);
  final body = decimals > 0 ? '$grouped.$frac' : grouped;
  return negative ? '-$body' : body;
}

String _groupThousands(String digits) {
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return buf.toString();
}
