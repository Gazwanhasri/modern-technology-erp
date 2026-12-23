import 'package:url_launcher/url_launcher.dart';

/// فتح رابط خارجي (wa.me) في المتصفح أو تطبيق WhatsApp.
/// يُعيد `false` عند تعذر الفتح حتى تعرض الواجهة رسالة مناسبة.
Future<bool> openExternal(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
