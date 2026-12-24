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

/// عميل HTTP بسيط لمزامنة النسخ الاحتياطي مع خادم ERP (المرحلة 8).
/// يستخدم مفتاح API من الإعدادات المحلية ولا يخزن أي بيانات بنفسه.
class SyncClient {
  SyncClient(this._settings, {http.Client? client})
    : _client = client ?? http.Client();

  final SyncSettings _settings;
  final http.Client _client;

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${_settings.apiKey}',
    'Content-Type': 'application/json',
  };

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

  /// تنزيل نسخة كاملة من الخادم للتحقق منها ودمجها يدويًا على الجهاز.
  Future<Map<String, dynamic>> pullBackup() async {
    final base = _settings.normalizedBaseUrl;
    if (base == null || !_settings.isConfigured) {
      throw StateError('إعدادات المزامنة غير مكتملة');
    }
    final response = await _client
        .get(Uri.parse('$base/api/v1/backup/export'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw StateError('رفض الخادم تصدير النسخة برمز ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    final backup = decoded is Map ? decoded['data'] : null;
    if (backup is! Map) {
      throw const FormatException('استجابة تصدير النسخة غير صالحة');
    }
    return Map<String, dynamic>.from(backup);
  }

  /// رفع نسخة احتياطية JSON إلى الخادم. يُعيد عدد الصفوف المستوردة.
  Future<int> pushBackup(Map<String, dynamic> backup) async {
    final base = _settings.normalizedBaseUrl;
    if (base == null || !_settings.isConfigured) {
      throw StateError('إعدادات المزامنة غير مكتملة');
    }
    final response = await _client
        .post(
          Uri.parse('$base/api/v1/backup/import'),
          headers: _headers,
          body: jsonEncode(backup),
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw StateError('رفض الخادم النسخة برمز ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    // الخادم يعيد النتيجة داخل غلاف data الموحد: {data: {imported: N}}
    final data = decoded is Map ? decoded['data'] : null;
    final imported = data is Map ? data['imported'] : null;
    return imported is int ? imported : 0;
  }
}
