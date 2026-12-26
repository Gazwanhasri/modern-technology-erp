import 'dart:convert';

import 'package:http/http.dart' as http;

import '../app/sync_settings.dart';

/// نتيجة فحص اتصال بخادم ERP.
class SyncHealth {
  const SyncHealth({required this.ok, required this.message, this.statusCode});

  final bool ok;
  final String message;
  final int? statusCode;
}

/// حالة البيانات التي يعيدها `/api/v1/sync/status`.
class SyncStatus {
  const SyncStatus({
    required this.schemaVersion,
    required this.revision,
    required this.totalRows,
    required this.tableCounts,
  });

  final int schemaVersion;
  final int revision;
  final int totalRows;
  final Map<String, int> tableCounts;
}

/// نسخة خادم كاملة مع revision الذي جرى تصديرها عنده.
class PulledBackup {
  const PulledBackup._(
    this.backup,
    this.serverRevision,
    this._connectionIdentity,
  );

  final Map<String, dynamic> backup;
  final int serverRevision;
  final String _connectionIdentity;
}

/// نتيجة استيراد نسخة كاملة إلى الخادم.
class SyncImportResult {
  const SyncImportResult({
    required this.imported,
    required this.serverRevision,
    required this.baselineSaved,
  });

  final int imported;
  final int serverRevision;
  final bool baselineSaved;
}

/// لا يوجد baseline موثوق، والخادم يحتوي بيانات لا يجوز استبدالها تلقائيًا.
class SyncBaselineRequiredException implements Exception {
  const SyncBaselineRequiredException();

  @override
  String toString() =>
      'الخادم يحتوي بيانات ولا يوجد إصدار مزامنة محفوظ. استعد نسخة الخادم '
      'ودمجها بعد مراجعتها لتأسيس baseline آمن قبل الرفع.';
}

/// رفض الخادم نسخة مبنية على revision أقدم من بياناته الحالية.
class SyncConflictException implements Exception {
  const SyncConflictException({this.serverRevision, this.serverMessage});

  final int? serverRevision;
  final String? serverMessage;

  @override
  String toString() {
    if (serverMessage != null && serverMessage!.isNotEmpty) {
      return serverMessage!;
    }
    final revision = serverRevision == null
        ? ''
        : ' (revision الحالي: $serverRevision)';
    return 'تغيرت بيانات الخادم منذ آخر مزامنة؛ أوقفنا الرفع لتجنب استبدال '
        'تغييرات أحدث$revision. استعد النسخة وراجعها قبل المحاولة مجددًا.';
  }
}

/// عميل HTTP لمزامنة النسخ الاحتياطية الكاملة مع خادم ERP.
/// يستخدم مفتاح API من الإعدادات المحلية ولا يحتفظ بالنسخ.
class SyncClient {
  SyncClient(this._settings, {http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  final SyncSettings _settings;
  final http.Client _client;
  final bool _ownsClient;

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${_settings.apiKey}',
    'Content-Type': 'application/json',
  };

  void close() {
    if (_ownsClient) _client.close();
  }

  /// فحص وصول آمن للتشخيص: طلب GET عام واحد إلى `/health` فقط.
  /// لا يرسل مفتاح API أو بيانات ERP، ولا يعرض جسم الاستجابة أو تفاصيل الاستثناء.
  Future<SyncHealth> checkServerHealth({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final base = _settings.normalizedBaseUrl;
    if (base == null) {
      return const SyncHealth(
        ok: false,
        message: 'عنوان الخادم غير مضبوط أو غير صالح',
      );
    }
    try {
      final response = await _client
          .get(Uri.parse('$base/health'))
          .timeout(timeout);
      if (response.statusCode == 200) {
        return const SyncHealth(ok: true, message: 'الخادم متاح على /health');
      }
      return SyncHealth(
        ok: false,
        message: 'رد الخادم برمز HTTP ${response.statusCode}',
        statusCode: response.statusCode,
      );
    } catch (_) {
      return const SyncHealth(
        ok: false,
        message: 'تعذر الوصول إلى الخادم؛ تحقق من الشبكة وعنوان الخادم',
      );
    }
  }

  /// التحقق من صحة الخادم والمصادقة عبر `/health` ثم قائمة العملاء.
  Future<SyncHealth> checkConnection() async {
    final base = _settings.normalizedBaseUrl;
    if (base == null) {
      return const SyncHealth(ok: false, message: 'عنوان الخادم غير مضبوط');
    }
    if (!_settings.isConfigured) {
      return const SyncHealth(ok: false, message: 'مفتاح API غير مضبوط');
    }
    try {
      final health = await _client
          .get(Uri.parse('$base/health'))
          .timeout(const Duration(seconds: 10));
      if (health.statusCode != 200) {
        return SyncHealth(
          ok: false,
          message: 'الخادم رد برمز ${health.statusCode}',
          statusCode: health.statusCode,
        );
      }
      final customers = await _client
          .get(Uri.parse('$base/api/v1/customers'), headers: _headers)
          .timeout(const Duration(seconds: 10));
      if (customers.statusCode == 401 || customers.statusCode == 403) {
        return SyncHealth(
          ok: false,
          message: 'مفتاح API غير صالح',
          statusCode: customers.statusCode,
        );
      }
      if (customers.statusCode != 200) {
        return SyncHealth(
          ok: false,
          message: 'تعذر التحقق من المصادقة (رمز ${customers.statusCode})',
          statusCode: customers.statusCode,
        );
      }
      return const SyncHealth(ok: true, message: 'الاتصال والمصادقة سليمان');
    } catch (e) {
      return SyncHealth(ok: false, message: 'تعذر الوصول إلى الخادم: $e');
    }
  }

  /// قراءة حجم بيانات الخادم ورقم revision دون تغيير baseline المحلي.
  Future<SyncStatus> fetchStatus() async {
    final identity = _requireConfiguredTarget();
    return _fetchStatus(identity);
  }

  Future<SyncStatus> _fetchStatus(String expectedIdentity) async {
    final base = _settings.normalizedBaseUrl!;
    final response = await _client
        .get(Uri.parse('$base/api/v1/sync/status'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) _throwResponse(response);
    _ensureConnectionUnchanged(expectedIdentity);

    final decoded = _decodeObject(response.body);
    final data = decoded['data'];
    if (data is! Map) {
      throw const FormatException('استجابة حالة المزامنة غير صالحة');
    }
    final schemaVersion = _requiredNonnegativeInt(data['schemaVersion']);
    final revision = _requiredNonnegativeInt(data['revision']);
    final totalRows = _requiredNonnegativeInt(data['totalRows']);
    final rawCounts = data['tables'];
    if (rawCounts is! Map) {
      throw const FormatException('قائمة أعداد الجداول غير صالحة');
    }
    final counts = <String, int>{};
    for (final entry in rawCounts.entries) {
      final value = entry.value;
      if (value is! num || value < 0 || value != value.toInt()) {
        throw const FormatException('عدد صفوف أحد الجداول غير صالح');
      }
      counts[entry.key.toString()] = value.toInt();
    }
    return SyncStatus(
      schemaVersion: schemaVersion,
      revision: revision,
      totalRows: totalRows,
      tableCounts: Map.unmodifiable(counts),
    );
  }

  /// تنزيل نسخة كاملة للتحقق والدمج اليدوي. لا يحفظ baseline حتى يؤكد
  /// المستخدم اكتمال دمج النسخة محليًا.
  Future<PulledBackup> pullBackup() async {
    final identity = _requireConfiguredTarget();
    final base = _settings.normalizedBaseUrl!;
    final response = await _client
        .get(Uri.parse('$base/api/v1/backup/export'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) _throwResponse(response);
    _ensureConnectionUnchanged(identity);

    final decoded = _decodeObject(response.body);
    final rawBackup = decoded['data'];
    if (rawBackup is! Map) {
      throw const FormatException('استجابة تصدير النسخة غير صالحة');
    }
    final revision = _requiredNonnegativeInt(decoded['serverRevision']);
    return PulledBackup._(
      Map<String, dynamic>.from(rawBackup),
      revision,
      identity,
    );
  }

  /// اعتماد revision لنسخة جرى دمجها محليًا بعد تأكيد المستخدم.
  Future<void> recordPulledBackupApplied(PulledBackup pulled) async {
    _ensureConnectionUnchanged(pulled._connectionIdentity);
    final saved = await _settings.rememberServerRevision(
      pulled.serverRevision,
      expectedConnection: pulled._connectionIdentity,
    );
    if (!saved) {
      throw StateError(
        'تغيرت إعدادات الخادم؛ لم يُحفظ baseline للنسخة المستعادة',
      );
    }
  }

  /// رفع نسخة كاملة مع baseRevision. إذا لم يوجد baseline، لا يسمح
  /// بالرفع إلا إلى خادم بلا صفوف بيانات؛ وإلا يلزم استعادة النسخة أولًا.
  Future<SyncImportResult> pushBackup(Map<String, dynamic> backup) async {
    final identity = _requireConfiguredTarget();
    var baseRevision = _settings.serverRevision;
    if (baseRevision == null) {
      final status = await _fetchStatus(identity);
      if (status.totalRows > 0) {
        throw const SyncBaselineRequiredException();
      }
      baseRevision = status.revision;
    }
    _ensureConnectionUnchanged(identity);

    final base = _settings.normalizedBaseUrl!;
    final payload = Map<String, dynamic>.from(backup)
      ..['baseRevision'] = baseRevision;
    final response = await _client
        .post(
          Uri.parse('$base/api/v1/backup/import'),
          headers: _headers,
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200 && response.statusCode != 201) {
      _throwResponse(response);
    }
    _ensureConnectionUnchanged(identity);

    final decoded = _decodeObject(response.body);
    final data = decoded['data'];
    if (data is! Map) {
      throw const FormatException('استجابة استيراد النسخة غير صالحة');
    }
    final imported = _requiredNonnegativeInt(data['imported']);
    final serverRevision = _requiredNonnegativeInt(data['serverRevision']);
    final baselineSaved = await _settings.rememberServerRevision(
      serverRevision,
      expectedConnection: identity,
    );
    return SyncImportResult(
      imported: imported,
      serverRevision: serverRevision,
      baselineSaved: baselineSaved,
    );
  }

  String _requireConfiguredTarget() {
    if (_settings.normalizedBaseUrl == null || !_settings.isConfigured) {
      throw StateError('إعدادات المزامنة غير مكتملة أو عنوان الخادم غير صالح');
    }
    return _settings.connectionIdentity;
  }

  void _ensureConnectionUnchanged(String expectedIdentity) {
    if (_settings.connectionIdentity != expectedIdentity) {
      throw StateError('تغيرت إعدادات الخادم أثناء المزامنة؛ أعد المحاولة');
    }
  }

  Never _throwResponse(http.Response response) {
    Map<String, dynamic>? decoded;
    try {
      decoded = _decodeObject(response.body);
    } on FormatException {
      decoded = null;
    }
    final error = decoded?['error'];
    final errorMap = error is Map ? error : const <String, dynamic>{};
    final code = errorMap['code']?.toString();
    final message = errorMap['message']?.toString();
    final fields = errorMap['fields'];

    if (response.statusCode == 409 && code == 'sync_conflict') {
      final rawRevision = fields is Map ? fields['serverRevision'] : null;
      throw SyncConflictException(
        serverRevision: rawRevision == null
            ? null
            : int.tryParse(rawRevision.toString()),
        serverMessage: message,
      );
    }
    if (response.statusCode == 428 || code == 'sync_revision_required') {
      throw const SyncBaselineRequiredException();
    }
    throw StateError(
      message?.isNotEmpty == true
          ? message!
          : 'رفض الخادم الطلب برمز ${response.statusCode}',
    );
  }

  Map<String, dynamic> _decodeObject(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const FormatException('استجابة الخادم ليست كائن JSON');
    }
    return Map<String, dynamic>.from(decoded);
  }

  int _requiredNonnegativeInt(dynamic value) {
    if (value is! num || value < 0 || value != value.toInt()) {
      throw const FormatException('رقم revision أو عدد الصفوف غير صالح');
    }
    return value.toInt();
  }
}
