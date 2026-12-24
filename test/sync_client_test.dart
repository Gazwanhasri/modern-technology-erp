import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modern_tech_erp/app/sync_settings.dart';
import 'package:modern_tech_erp/sync/sync_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// عميل HTTP وهمي يعيد استجابة ثابتة ببنية الخادم الفعلية.
class _FakeClient extends http.BaseClient {
  _FakeClient(this._responseBody, {this._statusCode = 200});

  final String _responseBody;
  final int _statusCode;
  http.BaseRequest? lastRequest;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    lastRequest = request;
    return http.StreamedResponse(
      Stream.value(utf8.encode(_responseBody)),
      _statusCode,
      headers: {'content-type': 'application/json'},
    );
  }
}

void main() {
  group('SyncClient.pushBackup', () {
    late SyncSettings settings;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      settings = SyncSettings(prefs);
      await settings.save(
        baseUrl: 'https://example.com',
        apiKey: 'test-key',
        autoSync: false,
      );
    });

    test('يقرأ عدد الصفوف من data.imported كما يعيدها الخادم', () async {
      final client = SyncClient(
        settings,
        client: _FakeClient('{"data":{"imported":42}}'),
      );
      final count = await client.pushBackup({'format': 'x'});
      expect(count, 42);
    });

    test('استجابة بلا data تعيد صفرًا بدل الانهيار', () async {
      final client = SyncClient(settings, client: _FakeClient('{}'));
      expect(await client.pushBackup({'format': 'x'}), 0);
    });

    test('رمز خطأ من الخادم يرفع استثناء', () async {
      final client = SyncClient(
        settings,
        client: _FakeClient('{}', statusCode: 401),
      );
      expect(
        () => client.pushBackup({'format': 'x'}),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('SyncClient.pullBackup', () {
    late SyncSettings settings;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      settings = SyncSettings(prefs);
      await settings.save(
        baseUrl: 'https://example.com',
        apiKey: 'test-key',
        autoSync: false,
      );
    });

    test('يجلب نسخة الخادم من مسار التصدير مع مفتاح المصادقة', () async {
      final client = _FakeClient(
        '{"data":{"format":"modern-tech-erp-backup",'
        '"formatVersion":1,"tables":{"customers":[]}}}',
      );
      final backup = await SyncClient(settings, client: client).pullBackup();

      expect(backup['format'], 'modern-tech-erp-backup');
      expect(client.lastRequest?.method, 'GET');
      expect(client.lastRequest?.url.path, '/api/v1/backup/export');
      expect(
        client.lastRequest?.headers.entries.any(
          (entry) =>
              entry.key.toLowerCase() == 'authorization' &&
              entry.value == 'Bearer test-key',
        ),
        isTrue,
      );
    });

    test('يرفض استجابة تصدير لا تحتوي نسخة ضمن data', () async {
      final client = _FakeClient('{}');
      expect(
        () => SyncClient(settings, client: client).pullBackup(),
        throwsA(isA<FormatException>()),
      );
    });

    test('يرفع استثناء عند رفض المصادقة أو الطلب', () async {
      final client = _FakeClient('{}', statusCode: 401);
      expect(
        () => SyncClient(settings, client: client).pullBackup(),
        throwsA(isA<StateError>()),
      );
    });
  });
}
