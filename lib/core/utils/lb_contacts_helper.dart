/// Normalize Lebanese phone numbers (03/70/71/76/78/79/81) to +961 format.
String normalizePhoneLb(String raw) {
  var digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.startsWith('00')) digits = '+${digits.substring(2)}';
  if (digits.startsWith('+')) return digits;
  if (digits.startsWith('961')) return '+$digits';
  if (digits.startsWith('0')) return '+961${digits.substring(1)}';
  return '+961$digits';
}
