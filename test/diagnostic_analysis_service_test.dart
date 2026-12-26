import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modern_tech_erp/app/sync_settings.dart';
import 'package:modern_tech_erp/data/diagnostic_analysis_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_api_key_storage.dart';

class _FakeClient extends http.BaseClient {
  _FakeClient(this._respond);

  final http.Response Function(http.BaseRequest request) _respond;
  final requests = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final response = _respond(request);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
    );
  }
}

Future<SyncSettings> _settings({
  String baseUrl = 'https://erp.example.test',
  String apiKey = 'test-secret-key',
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final settings = SyncSettings(prefs, apiKeyStorage: FakeApiKeyStorage());
  await settings.initialize();
  await settings.save(baseUrl: baseUrl, apiKey: apiKey, autoSync: false);
  return settings;
}

void main() {
  test(
    'يرسل أكوادًا ثابتة إلى endpoint مصادق ولا يرسل رسائل أو بيانات ERP',
    () async {
      final settings = await _settings();
      final fake = _FakeClient((request) {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'data': {
                'summary':
                    'تعذر الوصول إلى خدمة API؛ السبب يحتاج تحققًا إضافيًا.',
                'actions': [
                  {
                    'step': 'تحقق من حالة الخدمة ثم أعد الفحص.',
                    'priority': 'medium',
                  },
                ],
              },
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final result = await DiagnosticAnalysisService(settings, client: fake)
          .analyze([
            const DiagnosticIssue(
              component: DiagnosticComponent.serverConnection,
              code: DiagnosticCode.serverHttpError,
              severity: DiagnosticSeverity.error,
              httpStatus: 503,
            ),
          ]);

      expect(result.summary, contains('يحتاج تحققًا'));
      expect(result.actions, hasLength(1));
      expect(fake.requests, hasLength(1));
      final request = fake.requests.single as http.Request;
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/diagnostics/analyze');
      expect(request.headers['Authorization'], 'Bearer test-secret-key');
      final body = jsonDecode(request.body) as Map;
      expect(body.keys, {'issues'});
      expect(body['issues'], [
        {
          'component': 'server_connection',
          'code': 'server_http_error',
          'severity': 'error',
          'httpStatus': 503,
        },
      ]);
      expect(request.body, isNot(contains('test-secret-key')));
      expect(request.body, isNot(contains('customer')));
    },
  );

  test('لا يكشف استجابة الخادم الخام أو تفاصيلها عند فشل التحليل', () async {
    final settings = await _settings();
    final fake = _FakeClient(
      (_) => http.Response(
        '{"error":"test-secret-key customer@example.test"}',
        502,
      ),
    );

    await expectLater(
      DiagnosticAnalysisService(settings, client: fake).analyze([
        const DiagnosticIssue(
          component: DiagnosticComponent.database,
          code: DiagnosticCode.localDatabaseUnavailable,
          severity: DiagnosticSeverity.error,
        ),
      ]),
      throwsA(
        isA<DiagnosticAnalysisException>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('Gemini'),
            isNot(contains('test-secret-key')),
            isNot(contains('customer@example.test')),
          ),
        ),
      ),
    );
  });

  test('لا يتصل عند غياب إعداد المصادقة ولا يقبل رمز HTTP غير صالح', () async {
    final settings = await _settings(apiKey: '');
    final fake = _FakeClient((_) => http.Response('{}', 200));
    final service = DiagnosticAnalysisService(settings, client: fake);
    const issue = DiagnosticIssue(
      component: DiagnosticComponent.serverConnection,
      code: DiagnosticCode.serverHttpError,
      severity: DiagnosticSeverity.error,
      httpStatus: 200,
    );

    await expectLater(
      service.analyze([issue]),
      throwsA(isA<DiagnosticAnalysisException>()),
    );
    expect(fake.requests, isEmpty);
  });

  test('يرفض HTTP العام قبل إرسال بيانات التشخيص', () async {
    SharedPreferences.setMockInitialValues({
      'sync_base_url': 'http://public.test',
    });
    final prefs = await SharedPreferences.getInstance();
    final settings = SyncSettings(prefs, apiKeyStorage: FakeApiKeyStorage());
    await settings.initialize();
    final fake = _FakeClient((_) => http.Response('{}', 200));

    await expectLater(
      DiagnosticAnalysisService(settings, client: fake).analyze([
        const DiagnosticIssue(
          component: DiagnosticComponent.serverConnection,
          code: DiagnosticCode.serverUnreachable,
          severity: DiagnosticSeverity.error,
        ),
      ]),
      throwsA(isA<DiagnosticAnalysisException>()),
    );
    expect(fake.requests, isEmpty);
  });
}
