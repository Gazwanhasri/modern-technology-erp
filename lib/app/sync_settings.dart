import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// واجهة صغيرة لتخزين سر المزامنة، تسمح بحقن مخزن اختباري دون قناة أصلية.
abstract interface class ApiKeyStorage {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

class FlutterSecureApiKeyStorage implements ApiKeyStorage {
  FlutterSecureApiKeyStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? FlutterSecureStorage();

  static const _key = 'sync_api_key';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}

/// إعدادات الاتصال بخادم ERP (المرحلة 8).
///
/// تُحفظ محليًا على الجهاز فقط: عنوان الخادم وخيار المزامنة التلقائية وآخر
/// revision معروف في SharedPreferences؛ مفتاح API يبقى في الذاكرة ومخزن النظام
/// الآمن. يجب استدعاء [initialize] وانتظارها قبل قراءة الإعدادات أو تشغيل الواجهة.
class SyncSettings extends ChangeNotifier {
  SyncSettings(this._prefs, {ApiKeyStorage? apiKeyStorage})
    : _apiKeyStorage = apiKeyStorage ?? FlutterSecureApiKeyStorage();

  final SharedPreferences _prefs;
  final ApiKeyStorage _apiKeyStorage;

  static const _baseUrlKey = 'sync_base_url';
  static const _legacyApiKeyKey = 'sync_api_key';
  static const _autoSyncKey = 'sync_auto';
  static const _serverRevisionKey = 'sync_server_revision';
  static const _lastSyncMessageKey = 'sync_last_message';
  static const _autoCheckpointKey = 'sync_auto_checkpoint';

  String _apiKey = '';
  bool _initialized = false;
  String? _initializationWarning;

  /// يرحّل مفتاح الإصدار السابق إلى التخزين الآمن مرة واحدة.
  /// لا تُحذف القيمة القديمة قبل نجاح الكتابة والتحقق من القراءة الآمنة.
  Future<void> initialize() async {
    if (_initialized && _initializationWarning == null) return;

    final secureValue = await _apiKeyStorage.read();
    final legacyValue = _prefs.getString(_legacyApiKeyKey);
    if (secureValue != null && secureValue.isNotEmpty) {
      if (legacyValue != null && !await _prefs.remove(_legacyApiKeyKey)) {
        throw StateError(
          'تعذر حذف نسخة مفتاح API القديمة من التخزين غير الآمن.',
        );
      }
      _apiKey = secureValue;
    } else if (legacyValue != null && legacyValue.isNotEmpty) {
      await _apiKeyStorage.write(legacyValue);
      final persisted = await _apiKeyStorage.read();
      if (persisted != legacyValue) {
        throw StateError('تعذر التحقق من ترحيل مفتاح API إلى التخزين الآمن.');
      }
      if (!await _prefs.remove(_legacyApiKeyKey)) {
        throw StateError('حُفظ المفتاح بأمان لكن تعذر حذف نسخته القديمة.');
      }
      _apiKey = legacyValue;
    } else {
      if (legacyValue != null && !await _prefs.remove(_legacyApiKeyKey)) {
        throw StateError('تعذر حذف قيمة مفتاح API القديمة الفارغة.');
      }
      _apiKey = secureValue ?? '';
    }
    _initialized = true;
    _initializationWarning = null;
    notifyListeners();
  }

  /// يسمح بمتابعة العمل المحلي عند تعذر فتح التخزين الآمن؛ لا يحمّل المفتاح
  /// القديم من SharedPreferences ولا يفعّل المزامنة بهذه الحالة.
  void continueWithoutSecureStorage() {
    if (_initialized && _initializationWarning == null) return;
    _apiKey = '';
    _initialized = true;
    _initializationWarning =
        'تعذر فتح التخزين الآمن؛ المزامنة معطلة مؤقتًا. '
        'تحقق من HTTPS/إعدادات الجهاز ثم أعد تشغيل التطبيق.';
    notifyListeners();
  }

  String get baseUrl => (_prefs.getString(_baseUrlKey) ?? '').trim();
  String get apiKey => _apiKey;
  bool get autoSync => _prefs.getBool(_autoSyncKey) ?? true;
  bool get isConfigured => normalizedBaseUrl != null && apiKey.isNotEmpty;
  int? get serverRevision => _prefs.getInt(_serverRevisionKey);
  String? get lastSyncMessage =>
      _initializationWarning ??
      _lastSyncMessage ??
      _prefs.getString(_lastSyncMessageKey);

  String? _lastSyncMessage;

  /// معرّف اتصال مؤقت داخل الذاكرة فقط؛ لا يُحفظ ولا يُسجَّل لأنه
  /// يتضمن مفتاح API. يمنع تسجيل revision لوجهة تغيّرت أثناء الطلب.
  String get connectionIdentity =>
      '${_canonicalBaseUrl(normalizedBaseUrl ?? baseUrl)}\u0000$apiKey';

  /// رابط أساسي صالح دون شرطة أخيرة، أو `null` عند غياب العنوان.
  String? get normalizedBaseUrl => normalizeBaseUrl(baseUrl);

  /// يقبل HTTPS في كل البيئات وHTTP على loopback للتطوير المحلي فقط.
  static String? normalizeBaseUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase().replaceAll('[', '').replaceAll(']', '');
    final loopback =
        host == 'localhost' || host == '127.0.0.1' || host == '::1';
    if (scheme != 'https' && !(scheme == 'http' && loopback)) return null;
    return _canonicalBaseUrl(value);
  }

  Future<void> save({
    required String baseUrl,
    required String apiKey,
    required bool autoSync,
  }) async {
    _requireInitialized();
    final nextBaseUrl = baseUrl.trim();
    final nextApiKey = apiKey.trim();
    if (nextBaseUrl.isNotEmpty && normalizeBaseUrl(nextBaseUrl) == null) {
      throw ArgumentError.value(
        baseUrl,
        'baseUrl',
        'استخدم رابط HTTPS صالحًا؛ يُسمح بـHTTP على localhost فقط للتطوير.',
      );
    }
    final previousApiKey = _apiKey;
    final connectionChanged =
        _canonicalBaseUrl(this.baseUrl) != _canonicalBaseUrl(nextBaseUrl) ||
        previousApiKey != nextApiKey;

    // حدّث الهوية فورًا لمنع أي طلب جارٍ من اعتماد revision للاتصال القديم.
    _apiKey = nextApiKey;
    var secureWriteVerified = false;
    if (previousApiKey != nextApiKey) {
      try {
        if (nextApiKey.isEmpty) {
          await _apiKeyStorage.delete();
        } else {
          await _apiKeyStorage.write(nextApiKey);
          if (await _apiKeyStorage.read() != nextApiKey) {
            throw StateError('تعذر التحقق من حفظ مفتاح API بأمان.');
          }
        }
        secureWriteVerified = true;
        await _removeLegacyApiKey();
        _initializationWarning = null;
      } catch (_) {
        if (!secureWriteVerified) {
          _apiKey = previousApiKey;
        } else if (nextApiKey.isEmpty) {
          _apiKey = '';
        }
        rethrow;
      }
    } else if (nextApiKey.isNotEmpty) {
      if (await _apiKeyStorage.read() != nextApiKey) {
        throw StateError('تعذر التحقق من مفتاح API في التخزين الآمن.');
      }
      await _removeLegacyApiKey();
      _initializationWarning = null;
    }

    final writes = <Future<bool>>[
      _prefs.setString(_baseUrlKey, nextBaseUrl),
      _prefs.setBool(_autoSyncKey, autoSync),
    ];
    if (connectionChanged) {
      _lastSyncMessage = null;
      writes.add(_prefs.remove(_serverRevisionKey));
      writes.add(_prefs.remove(_lastSyncMessageKey));
      writes.add(_prefs.remove(_autoCheckpointKey));
    }
    await Future.wait(writes);
    notifyListeners();
  }

  /// آخر نسخة محلية اكتملت مزامنتها، دون حفظ محتوى السجلات في التفضيلات.
  (int, String)? get autoCheckpoint {
    final value = _prefs.getString(_autoCheckpointKey);
    if (value == null) return null;
    final separator = value.indexOf(':');
    if (separator < 1) return null;
    final revision = int.tryParse(value.substring(0, separator));
    final fingerprint = value.substring(separator + 1);
    if (revision == null || revision < 0 || fingerprint.isEmpty) return null;
    return (revision, fingerprint);
  }

  Future<void> saveAutoCheckpoint(int revision, String fingerprint) async {
    await _prefs.setString(_autoCheckpointKey, '$revision:$fingerprint');
  }

  /// يسجل revision فقط إذا كانت الوجهة لا تزال هي التي بدأ معها الطلب.
  Future<bool> rememberServerRevision(
    int revision, {
    required String expectedConnection,
  }) async {
    _requireInitialized();
    if (revision < 0) throw ArgumentError.value(revision, 'revision');
    if (connectionIdentity != expectedConnection) return false;
    await _prefs.setInt(_serverRevisionKey, revision);
    return true;
  }

  Future<void> setLastSyncMessage(String message) async {
    _requireInitialized();
    _lastSyncMessage = message;
    await _prefs.setString(_lastSyncMessageKey, message);
    notifyListeners();
  }

  Future<void> clear() async {
    _requireInitialized();
    final previousApiKey = _apiKey;
    _apiKey = '';
    try {
      await _apiKeyStorage.delete();
    } catch (_) {
      _apiKey = previousApiKey;
      rethrow;
    }
    await _removeLegacyApiKey();
    _initializationWarning = null;
    await _prefs.remove(_baseUrlKey);
    await _prefs.remove(_autoSyncKey);
    await _prefs.remove(_serverRevisionKey);
    await _prefs.remove(_lastSyncMessageKey);
    await _prefs.remove(_autoCheckpointKey);
    _lastSyncMessage = null;
    notifyListeners();
  }

  void _requireInitialized() {
    if (!_initialized) {
      throw StateError('يجب تهيئة التخزين الآمن لإعدادات المزامنة أولًا.');
    }
  }

  Future<void> _removeLegacyApiKey() async {
    if (_prefs.containsKey(_legacyApiKeyKey) &&
        !await _prefs.remove(_legacyApiKeyKey)) {
      _initializationWarning =
          'تعذر حذف نسخة مفتاح API القديمة؛ أعد حفظ إعدادات المزامنة.';
      throw StateError('تعذر حذف نسخة مفتاح API القديمة.');
    }
  }

  static String _canonicalBaseUrl(String value) {
    var text = value.trim();
    while (text.endsWith('/')) {
      text = text.substring(0, text.length - 1);
    }
    return text;
  }
}
