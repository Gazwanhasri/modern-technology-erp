import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modern_tech_erp/app/sync_settings.dart';
import 'package:modern_tech_erp/data/report_analysis_service.dart';
import 'package:modern_tech_erp/data/reports_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_api_key_storage.dart';

class _RecordingClient extends http.BaseClient {
  _RecordingClient(this.response);

  final http.Response response;
  final requests = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      reasonPhrase: response.reasonPhrase,
    );
  }
}

Map<String, dynamic> _metrics() => {
  'salesTotalMinor': 120000,
  'salesPaidMinor': 90000,
  'purchasesTotalMinor': 50000,
  'purchasesPaidMinor': 30000,
  'salesCount': 3,
  'purchasesCount': 2,
  'openInvoicesCount': 2,
  'overdueCount': 1,
  'monthly': [
    {
      'year': DateTime.now().year,
      'month': DateTime.now().month,
      'salesMinor': 120000,
      'purchasesMinor': 50000,
    },
  ],
  'lowStockCount': 1,
  'activeProjects': 2,
  'openMaintenance': 1,
};

http.Response _analysisResponse() => http.Response(
  jsonEncode({
    'data': {
      'range': 'thisMonth',
      'analysis': {
        'summary': 'ملخص تجريبي للمؤشرات المجمعة.',
        'insights': [
          {
            'title': 'متابعة التحصيل',
            'evidence': 'المقبوض 90000 من إجمالي مبيعات 120000.',
            'recommendation': 'راجع الفواتير المفتوحة والمتأخرة.',
            'priority': 'medium',
          },
        ],
      },
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
    },
  }),
  200,
  headers: {'content-type': 'application/json'},
);

Future<SyncSettings> _configuredSettings() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final settings = SyncSettings(prefs, apiKeyStorage: FakeApiKeyStorage());
  await settings.initialize();
  await settings.save(
    baseUrl: 'https://api.example.com',
    apiKey: 'client-test-key',
    autoSync: false,
  );
  return settings;
}

void main() {
  test('يرسل HTTPS مؤشرات مجمعة فقط ولا يضم أسماء أو تفاصيل شخصية', () async {
    final settings = await _configuredSettings();
    final client = _RecordingClient(_analysisResponse());
    final service = ReportAnalysisService(settings, client: client);

    final result = await service.analyze(
      range: ReportRange.thisMonth,
      metrics: _metrics(),
    );

    expect(result.summary, 'ملخص تجريبي للمؤشرات المجمعة.');
    expect(result.insights, hasLength(1));
    expect(client.requests, hasLength(1));
    final request = client.requests.single as http.Request;
    expect(request.url.scheme, 'https');
    expect(request.url.path, '/api/v1/report-analyses');
    expect(request.headers['authorization'], 'Bearer client-test-key');
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    expect(body.keys.toSet(), {'range', 'metrics'});
    final sentMetrics = body['metrics'] as Map<String, dynamic>;
    expect(sentMetrics.keys.toSet(), _metrics().keys.toSet());
    expect(request.body, isNot(contains('partyName')));
    expect(request.body, isNot(contains('customerNames')));
    expect(request.body, isNot(contains('invoiceItems')));

    service.close();
    settings.dispose();
  });

  test('يرفض إرسال أي حقل شخصي إضافي محليًا قبل الشبكة', () async {
    final settings = await _configuredSettings();
    final client = _RecordingClient(_analysisResponse());
    final service = ReportAnalysisService(settings, client: client);
    final unsafeMetrics = _metrics()..['customerNames'] = ['اسم عميل'];

    await expectLater(
      service.analyze(range: ReportRange.thisMonth, metrics: unsafeMetrics),
      throwsA(isA<ReportAnalysisException>()),
    );
    expect(client.requests, isEmpty);

    service.close();
    settings.dispose();
  });

  test('يرفض الإعداد القديم على HTTP عام ولا يرسل مفتاح API', () async {
    SharedPreferences.setMockInitialValues({
      'sync_base_url': 'http://public.example.com',
      'sync_api_key': 'must-not-leak',
    });
    final prefs = await SharedPreferences.getInstance();
    final settings = SyncSettings(prefs, apiKeyStorage: FakeApiKeyStorage());
    await settings.initialize();
    final client = _RecordingClient(_analysisResponse());
    final service = ReportAnalysisService(settings, client: client);

    await expectLater(
      service.analyze(range: ReportRange.thisMonth, metrics: _metrics()),
      throwsA(isA<ReportAnalysisException>()),
    );
    expect(client.requests, isEmpty);

    service.close();
    settings.dispose();
  });
}
