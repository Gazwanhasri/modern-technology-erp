import 'dart:convert';

import 'package:http/http.dart' as http;

import '../app/sync_settings.dart';
import 'reports_repository.dart';

class ReportAnalysisException implements Exception {
  const ReportAnalysisException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ReportAnalysisInsight {
  const ReportAnalysisInsight({
    required this.title,
    required this.evidence,
    required this.recommendation,
    required this.priority,
  });

  final String title;
  final String evidence;
  final String recommendation;
  final String priority;
}

class ReportAnalysisResult {
  const ReportAnalysisResult({required this.summary, required this.insights});

  final String summary;
  final List<ReportAnalysisInsight> insights;

  factory ReportAnalysisResult.fromJson(Map<String, dynamic> json) {
    final summary = json['summary'];
    final rawInsights = json['insights'];
    if (summary is! String ||
        summary.trim().isEmpty ||
        summary.length > 320 ||
        rawInsights is! List ||
        rawInsights.length > 4) {
      throw const FormatException('بنية نتيجة تحليل التقرير غير صالحة');
    }
    final insights = <ReportAnalysisInsight>[];
    for (final item in rawInsights) {
      if (item is! Map) {
        throw const FormatException('إحدى ملاحظات التحليل غير صالحة');
      }
      final row = Map<String, dynamic>.from(item);
      final title = row['title'];
      final evidence = row['evidence'];
      final recommendation = row['recommendation'];
      final priority = row['priority'];
      if (title is! String ||
          title.isEmpty ||
          title.length > 60 ||
          evidence is! String ||
          evidence.isEmpty ||
          evidence.length > 160 ||
          recommendation is! String ||
          recommendation.isEmpty ||
          recommendation.length > 180 ||
          priority is! String ||
          !const {'low', 'medium', 'high'}.contains(priority)) {
        throw const FormatException('حقول إحدى ملاحظات التحليل غير صالحة');
      }
      insights.add(
        ReportAnalysisInsight(
          title: title,
          evidence: evidence,
          recommendation: recommendation,
          priority: priority,
        ),
      );
    }
    return ReportAnalysisResult(
      summary: summary,
      insights: List.unmodifiable(insights),
    );
  }
}

/// يرسل مؤشرات مجمعة فقط إلى خادم ERP؛ لا يرسل أسماء أو فواتير أو عملاء.
class ReportAnalysisService {
  ReportAnalysisService(this._settings, {http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static const _integerFields = {
    'salesTotalMinor',
    'salesPaidMinor',
    'purchasesTotalMinor',
    'purchasesPaidMinor',
    'salesCount',
    'purchasesCount',
    'openInvoicesCount',
    'overdueCount',
    'lowStockCount',
    'activeProjects',
    'openMaintenance',
  };
  static const _monthFields = {'year', 'month', 'salesMinor', 'purchasesMinor'};
  static const _maxSafeInteger = 9007199254740991;

  final SyncSettings _settings;
  final http.Client _client;
  final bool _ownsClient;

  Future<ReportAnalysisResult> analyze({
    required ReportRange range,
    required Map<String, dynamic> metrics,
  }) async {
    final base = _settings.normalizedBaseUrl;
    if (base == null || !_settings.isConfigured) {
      throw const ReportAnalysisException(
        'اضبط عنوان خادم HTTPS ومفتاح API من الإعدادات أولاً.',
      );
    }
    final uri = Uri.tryParse('$base/api/v1/report-analyses');
    if (uri == null || !_isSecureUri(uri)) {
      throw const ReportAnalysisException(
        'يتطلب تحليل التقارير اتصال HTTPS؛ يسمح بـHTTP على localhost للتطوير فقط.',
      );
    }
    final safeMetrics = _sanitizeMetrics(metrics);
    try {
      final response = await _client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${_settings.apiKey}',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({'range': range.name, 'metrics': safeMetrics}),
          )
          .timeout(const Duration(seconds: 55));
      if (response.statusCode != 200) {
        throw ReportAnalysisException(_errorMessage(response));
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['data'] is! Map) {
        throw const FormatException('استجابة خادم التحليل غير صالحة');
      }
      final data = Map<String, dynamic>.from(decoded['data'] as Map);
      final analysis = data['analysis'];
      if (data['range'] != range.name || analysis is! Map) {
        throw const FormatException('استجابة تحليل التقرير لا تطابق الطلب');
      }
      return ReportAnalysisResult.fromJson(Map<String, dynamic>.from(analysis));
    } on ReportAnalysisException {
      rethrow;
    } on FormatException {
      throw const ReportAnalysisException(
        'تعذر قراءة نتيجة التحليل؛ حاول مجددًا لاحقًا.',
      );
    } catch (_) {
      throw const ReportAnalysisException(
        'تعذر الاتصال بخادم التحليل؛ تحقق من الشبكة وإعداد HTTPS.',
      );
    }
  }

  Map<String, dynamic> _sanitizeMetrics(Map<String, dynamic> metrics) {
    final allowed = {..._integerFields, 'monthly'};
    if (metrics.length != allowed.length ||
        metrics.keys.any((key) => !allowed.contains(key))) {
      throw const ReportAnalysisException(
        'رفض إرسال بيانات غير رقمية أو غير معروفة إلى التحليل.',
      );
    }
    final result = <String, dynamic>{};
    for (final field in _integerFields) {
      final value = metrics[field];
      if (value is! int || value < 0 || value > _maxSafeInteger) {
        throw const ReportAnalysisException('مؤشرات التقرير غير صالحة.');
      }
      result[field] = value;
    }
    final rawMonthly = metrics['monthly'];
    if (rawMonthly is! List || rawMonthly.length > 24) {
      throw const ReportAnalysisException('سلسلة الأشهر غير صالحة.');
    }
    final monthly = <Map<String, int>>[];
    for (final item in rawMonthly) {
      if (item is! Map ||
          item.length != _monthFields.length ||
          item.keys.any((key) => !_monthFields.contains(key))) {
        throw const ReportAnalysisException('إحدى نقاط الأشهر غير صالحة.');
      }
      final row = <String, int>{};
      for (final field in _monthFields) {
        final value = item[field];
        if (value is! int || value < 0 || value > _maxSafeInteger) {
          throw const ReportAnalysisException('قيم سلسلة الأشهر غير صالحة.');
        }
        row[field] = value;
      }
      if (row['year']! < 2000 ||
          row['year']! > 2200 ||
          row['month']! < 1 ||
          row['month']! > 12) {
        throw const ReportAnalysisException('تاريخ إحدى نقاط الأشهر غير صالح.');
      }
      monthly.add(row);
    }
    result['monthly'] = monthly;
    return result;
  }

  bool _isSecureUri(Uri uri) {
    final host = uri.host.toLowerCase().replaceAll('[', '').replaceAll(']', '');
    final loopback =
        host == 'localhost' || host == '127.0.0.1' || host == '::1';
    return uri.scheme == 'https' || (uri.scheme == 'http' && loopback);
  }

  String _errorMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      final error = decoded is Map ? decoded['error'] : null;
      final code = error is Map ? error['code']?.toString() : null;
      return switch (response.statusCode) {
        401 || 403 => 'مفتاح API غير صالح أو غير مصرح له بتحليل التقارير.',
        413 => 'بيانات التقرير المرسلة أكبر من الحد المسموح.',
        429 => 'تم بلوغ حد طلبات التحليل مؤقتًا؛ حاول لاحقًا.',
        502 || 503 || 504 =>
          'خدمة Gemini غير متاحة أو غير مهيأة على الخادم. أعد المحاولة لاحقًا.',
        _ when code == 'ai_not_configured' =>
          'لم يضبط مسؤول الخادم مفتاح Gemini بعد.',
        _ => 'رفض الخادم التحليل (HTTP ${response.statusCode}).',
      };
    } catch (_) {
      return 'رفض الخادم التحليل (HTTP ${response.statusCode}).';
    }
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
