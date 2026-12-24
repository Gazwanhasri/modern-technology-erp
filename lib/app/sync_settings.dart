import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// إعدادات الاتصال بخادم ERP (المرحلة 8).
///
/// تُحفظ محليًا على الجهاز فقط: عنوان الخادم ومفتاح API وخيار
/// المزامنة التلقائية وآخر revision معروف للخادم. هذه المراجعة حاجز
/// تعارض لرفع النسخ الكاملة وليست سجل مزامنة تفاضلية.
class SyncSettings extends ChangeNotifier {
  SyncSettings(this._prefs);

  final SharedPreferences _prefs;

  static const _baseUrlKey = 'sync_base_url';
  static const _apiKeyKey = 'sync_api_key';
  static const _autoSyncKey = 'sync_auto';
  static const _serverRevisionKey = 'sync_server_revision';
  static const _lastSyncMessageKey = 'sync_last_message';

  String get baseUrl => (_prefs.getString(_baseUrlKey) ?? '').trim();
  String get apiKey => _prefs.getString(_apiKeyKey) ?? '';
  bool get autoSync => _prefs.getBool(_autoSyncKey) ?? false;
  bool get isConfigured => baseUrl.isNotEmpty && apiKey.isNotEmpty;
  int? get serverRevision => _prefs.getInt(_serverRevisionKey);
  String? get lastSyncMessage =>
      _lastSyncMessage ?? _prefs.getString(_lastSyncMessageKey);

  String? _lastSyncMessage;

  /// معرّف اتصال مؤقت داخل الذاكرة فقط؛ لا يُحفظ ولا يُسجَّل لأنه
  /// يتضمن مفتاح API. يمنع تسجيل revision لوجهة تغيّرت أثناء الطلب.
  String get connectionIdentity =>
      '${_canonicalBaseUrl(normalizedBaseUrl ?? baseUrl)}\u0000$apiKey';

  /// رابط أساسي صالح دون شرطة أخيرة، أو `null` عند غياب العنوان.
  String? get normalizedBaseUrl {
    final raw = baseUrl;
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    return _canonicalBaseUrl(raw);
  }

  Future<void> save({
    required String baseUrl,
    required String apiKey,
    required bool autoSync,
  }) async {
    final nextBaseUrl = baseUrl.trim();
    final nextApiKey = apiKey.trim();
    final connectionChanged =
        _canonicalBaseUrl(this.baseUrl) != _canonicalBaseUrl(nextBaseUrl) ||
        this.apiKey != nextApiKey;
    // SharedPreferences updates its in-memory cache when each operation is
    // called. Start all writes before awaiting so an in-flight response cannot
    // save an old server revision after the target changes.
    final writes = <Future<bool>>[
      _prefs.setString(_baseUrlKey, nextBaseUrl),
      _prefs.setString(_apiKeyKey, nextApiKey),
      _prefs.setBool(_autoSyncKey, autoSync),
    ];
    if (connectionChanged) {
      _lastSyncMessage = null;
      writes.add(_prefs.remove(_serverRevisionKey));
      writes.add(_prefs.remove(_lastSyncMessageKey));
    }
    await Future.wait(writes);
    notifyListeners();
  }

  /// يسجل revision فقط إذا كانت الوجهة لا تزال هي التي بدأ معها الطلب.
  Future<bool> rememberServerRevision(
    int revision, {
    required String expectedConnection,
  }) async {
    if (revision < 0) throw ArgumentError.value(revision, 'revision');
    if (connectionIdentity != expectedConnection) return false;
    await _prefs.setInt(_serverRevisionKey, revision);
    return true;
  }

  Future<void> setLastSyncMessage(String message) async {
    _lastSyncMessage = message;
    await _prefs.setString(_lastSyncMessageKey, message);
    notifyListeners();
  }

  Future<void> clear() async {
    await _prefs.remove(_baseUrlKey);
    await _prefs.remove(_apiKeyKey);
    await _prefs.remove(_autoSyncKey);
    await _prefs.remove(_serverRevisionKey);
    await _prefs.remove(_lastSyncMessageKey);
    _lastSyncMessage = null;
    notifyListeners();
  }

  static String _canonicalBaseUrl(String value) {
    var text = value.trim();
    while (text.endsWith('/')) {
      text = text.substring(0, text.length - 1);
    }
    return text;
  }
}
