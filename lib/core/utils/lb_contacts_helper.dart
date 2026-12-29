import 'package:flutter_contacts/flutter_contacts.dart';

class PickedCustomerContact {
  const PickedCustomerContact({required this.name, required this.phone});
  final String name;
  final String phone;
}

String normalizePhoneLb(String raw) {
  var digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.startsWith('00')) digits = '+${digits.substring(2)}';
  if (digits.startsWith('+')) return digits;
  if (digits.startsWith('961')) return '+$digits';
  if (digits.startsWith('0')) return '+961${digits.substring(1)}';
  return '+961$digits';
}

Future<PickedCustomerContact?> pickCustomerFromContacts() async {
  final granted = await FlutterContacts.requestPermission(readonly: true);
  if (!granted) return null;

  final contact = await FlutterContacts.openExternalPick();
  if (contact == null) return null;

  final name = contact.displayName.trim();
  final rawPhone = contact.phones.isNotEmpty ? contact.phones.first.number : '';
  if (name.isEmpty) return null;

  return PickedCustomerContact(
    name: name,
    phone: rawPhone.isEmpty ? '' : normalizePhoneLb(rawPhone),
  );
}
