import 'package:shared_preferences/shared_preferences.dart';

/// إعدادات الاتصال بخادم ERP (المرحلة 8).
///
/// تُحفظ محليًا على الجهاز فقط: عنوان الخادم ومفتاح API وخيار
/// المزامنة التلقائية عند الفتح. التطبيق يعمل محليًا أولًا؛ هذه
/// الإعدادات تتيح التحقق من اتصال الخادم ونسخ البيانات إليه عبر
/// واجهة الإعدادات دون تغيير سلوك العمل المحلي الافتراضي.
class SyncSettings {
  SyncSettings(this._prefs);

  final SharedPreferences _prefs;

  static const _baseUrlKey = 'sync_base_url';
  static const _apiKeyKey = 'sync_api_key';
  static const _autoSyncKey = 'sync_auto';

  String get baseUrl => (_prefs.getString(_baseUrlKey) ?? '').trim();
  String get apiKey => _prefs.getString(_apiKeyKey) ?? '';
  bool get autoSync => _prefs.getBool(_autoSyncKey) ?? false;
  bool get isConfigured => baseUrl.isNotEmpty && apiKey.isNotEmpty;

  /// رابط أساسي صالح دون شرطة أخيرة، أو `null` عند غياب العنوان.
  String? get normalizedBaseUrl {
    final raw = baseUrl;
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    var text = raw;
    while (text.endsWith('/')) {
      text = text.substring(0, text.length - 1);
    }
    return text;
  }

  Future<void> save({
    required String baseUrl,
    required String apiKey,
    required bool autoSync,
  }) async {
    await _prefs.setString(_baseUrlKey, baseUrl.trim());
    await _prefs.setString(_apiKeyKey, apiKey.trim());
    await _prefs.setBool(_autoSyncKey, autoSync);
  }

  Future<void> clear() async {
    await _prefs.remove(_baseUrlKey);
    await _prefs.remove(_apiKeyKey);
    await _prefs.remove(_autoSyncKey);
  }
}
