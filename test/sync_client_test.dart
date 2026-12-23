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

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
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
}
