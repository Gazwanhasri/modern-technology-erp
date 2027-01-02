/// Unified WhatsApp sending interface supporting both wa.me links and
/// future Meta WhatsApp Business Cloud API (#8).
abstract interface class WhatsAppSender {
  Future<Uri?> prepareOrSend({
    required String phoneE164,
    required String message,
    String? templateName,
    List<String>? templateParams,
  });
}

/// Default client-side sender that builds an official wa.me link.
class WaMeWhatsAppSender implements WhatsAppSender {
  const WaMeWhatsAppSender();

  @override
  Future<Uri?> prepareOrSend({
    required String phoneE164,
    required String message,
    String? templateName,
    List<String>? templateParams,
  }) async {
    final digits = phoneE164.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    return Uri.https('wa.me', '/$digits', {'text': message});
  }
}

/// Placeholder adapter for server-side WhatsApp Business API (#8).
/// Never store Meta access tokens inside the client app.
class CloudApiWhatsAppSender implements WhatsAppSender {
  const CloudApiWhatsAppSender({required this.sendViaServer});

  final Future<void> Function(
    String phoneE164,
    String message,
    String? templateName,
    List<String>? templateParams,
  )
  sendViaServer;

  @override
  Future<Uri?> prepareOrSend({
    required String phoneE164,
    required String message,
    String? templateName,
    List<String>? templateParams,
  }) async {
    await sendViaServer(phoneE164, message, templateName, templateParams);
    return null;
  }
}
