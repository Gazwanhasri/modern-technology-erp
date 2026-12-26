import 'dart:convert';

import 'package:http/http.dart' as http;

import '../app/sync_settings.dart';

enum DiagnosticComponent {
  database('database'),
  secureStorage('secure_storage'),
  apiKey('api_key'),
  serverConfig('server_config'),
  serverConnection('server_connection');

  const DiagnosticComponent(this.wireValue);
  final String wireValue;
}

enum DiagnosticCode {
  localDatabaseUnavailable('local_db_unavailable'),
  secureStorageUnavailable('secure_storage_unavailable'),
  apiKeyMissing('api_key_missing'),
  serverConfigUnsaved('server_config_unsaved'),
  serverUrlInvalid('server_url_invalid'),
  serverUnreachable('server_unreachable'),
  serverHttpError('server_http_error');

  const DiagnosticCode(this.wireValue);
  final String wireValue;
}

enum DiagnosticSeverity {
  warning('warning'),
  error('error');

  const DiagnosticSeverity(this.wireValue);
  final String wireValue;
}

/// بيانات تشخيص مسموحة للإرسال: معرّفات ثابتة ورمز HTTP اختياري فقط.
class DiagnosticIssue {
  const DiagnosticIssue({
    required this.component,
    required this.code,
    required this.severity,
    this.httpStatus,
  });

  final DiagnosticComponent component;
  final DiagnosticCode code;
  final DiagnosticSeverity severity;
  final int? httpStatus;

  Map<String, Object?> toJson() {
    final status = httpStatus;
    if (code == DiagnosticCode.serverHttpError) {
      if (status == null || status < 400 || status > 599) {
        throw const DiagnosticAnalysisException(
          'رمز استجابة الخادم غير صالح للتحليل.',
        );
      }
    } else if (status != null) {
      throw const DiagnosticAnalysisException(
        'لا يسمح برمز HTTP لهذا النوع من الفحوص.',
      );
    }
    return {
      'component': component.wireValue,
      'code': code.wireValue,
      'severity': severity.wireValue,
      // ignore: use_null_aware_elements
      if (status != null) 'httpStatus': status,
    };
  }
}

class DiagnosticAnalysisException implements Exception {
  const DiagnosticAnalysisException(this.message);

  final String message;

  @override
  String toString() => message;
}

class DiagnosticAnalysisAction {
  const DiagnosticAnalysisAction({required this.step, required this.priority});

  final String step;
  final String priority;
}

class DiagnosticAnalysis {
  const DiagnosticAnalysis({required this.summary, required this.actions});

  final String summary;
  final List<DiagnosticAnalysisAction> actions;

  factory DiagnosticAnalysis.fromJson(Map<String, dynamic> json) {
    final summary = json['summary'];
    final rawActions = json['actions'];
    if (json.length != 2 ||
        summary is! String ||
        summary.trim().isEmpty ||
        summary.length > 360 ||
        rawActions is! List ||
        rawActions.isEmpty ||
        rawActions.length > 4) {
      throw const FormatException('بنية نتيجة تشخيص Gemini غير صالحة.');
    }
    final actions = <DiagnosticAnalysisAction>[];
    for (final item in rawActions) {
      if (item is! Map) {
        throw const FormatException('إحدى خطوات التشخيص غير صالحة.');
      }
      final action = Map<String, dynamic>.from(item);
      final step = action['step'];
      final priority = action['priority'];
      if (action.length != 2 ||
          step is! String ||
          step.trim().isEmpty ||
          step.length > 180 ||
          priority is! String ||
          !const {'low', 'medium', 'high'}.contains(priority)) {
        throw const FormatException('حقول إحدى خطوات التشخيص غير صالحة.');
      }
      actions.add(DiagnosticAnalysisAction(step: step, priority: priority));
    }
    return DiagnosticAnalysis(
      summary: summary,
      actions: List.unmodifiable(actions),
    );
  }
}

/// يرسل رموز أعطال ثابتة فقط إلى API الخادم؛ لا يرسل سجلات أو استثناءات خام.
class DiagnosticAnalysisService {
  DiagnosticAnalysisService(this._settings, {http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  final SyncSettings _settings;
  final http.Client _client;
  final bool _ownsClient;

  Future<DiagnosticAnalysis> analyze(List<DiagnosticIssue> issues) async {
    final base = _settings.normalizedBaseUrl;
    if (base == null || !_settings.isConfigured) {
      throw const DiagnosticAnalysisException(
        'أكمل إعداد عنوان الخادم ومفتاح API أولًا.',
      );
    }
    final uri = Uri.tryParse('$base/api/v1/diagnostics/analyze');
    if (uri == null || !_isSecureUri(uri)) {
      throw const DiagnosticAnalysisException(
        'يتطلب تحليل Gemini HTTPS؛ يسمح بـHTTP على localhost للتطوير فقط.',
      );
    }
    if (issues.isEmpty || issues.length > 8) {
      throw const DiagnosticAnalysisException('لا توجد مؤشرات صالحة للتحليل.');
    }

    final payload = {'issues': issues.map((issue) => issue.toJson()).toList()};
    try {
      final response = await _client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${_settings.apiKey}',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 55));
      if (response.statusCode != 200) {
        throw DiagnosticAnalysisException(_errorMessage(response.statusCode));
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['data'] is! Map) {
        throw const FormatException('استجابة تحليل التشخيص غير صالحة.');
      }
      return DiagnosticAnalysis.fromJson(
        Map<String, dynamic>.from(decoded['data'] as Map),
      );
    } on DiagnosticAnalysisException {
      rethrow;
    } on FormatException {
      throw const DiagnosticAnalysisException(
        'تعذر قراءة نتيجة التحليل؛ حاول مجددًا لاحقًا.',
      );
    } catch (_) {
      throw const DiagnosticAnalysisException(
        'تعذر الاتصال بخدمة التحليل؛ تحقق من الشبكة وإعداد HTTPS.',
      );
    }
  }

  bool _isSecureUri(Uri uri) {
    final host = uri.host.toLowerCase().replaceAll('[', '').replaceAll(']', '');
    final loopback =
        host == 'localhost' || host == '127.0.0.1' || host == '::1';
    return uri.scheme == 'https' || (uri.scheme == 'http' && loopback);
  }

  String _errorMessage(int statusCode) => switch (statusCode) {
    401 || 403 => 'مفتاح API غير صالح أو لا يملك صلاحية التحليل.',
    413 => 'طلب التشخيص أكبر من الحد المسموح.',
    429 => 'تم بلوغ حد التحليل مؤقتًا؛ حاول لاحقًا.',
    502 || 503 || 504 => 'Gemini غير مهيأ أو غير متاح على الخادم حاليًا.',
    _ => 'رفض الخادم تحليل التشخيص (HTTP $statusCode).',
  };

  void close() {
    if (_ownsClient) _client.close();
  }
}
