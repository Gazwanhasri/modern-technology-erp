import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modern_tech_erp/app/sync_settings.dart';
import 'package:modern_tech_erp/sync/sync_client.dart';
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
      reasonPhrase: response.reasonPhrase,
    );
  }
}

class _HangingClient extends http.BaseClient {
  final requests = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request);
    return Completer<http.StreamedResponse>().future;
  }
}

http.Response _json(Map<String, dynamic> body, {int statusCode = 200}) =>
    http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> _status({required int revision, required int totalRows}) =>
    {
      'data': {
        'schemaVersion': 6,
        'revision': revision,
        'tables': {'customers': totalRows},
        'totalRows': totalRows,
      },
    };

Future<SyncSettings> _settings() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final settings = SyncSettings(prefs, apiKeyStorage: FakeApiKeyStorage());
  await settings.initialize();
  await settings.save(
    baseUrl: 'https://example.com',
    apiKey: 'test-key',
    autoSync: false,
  );
  return settings;
}

Future<void> _remember(SyncSettings settings, int revision) async {
  expect(
    await settings.rememberServerRevision(
      revision,
      expectedConnection: settings.connectionIdentity,
    ),
    isTrue,
  );
}

void main() {
  group('SyncClient.checkServerHealth', () {
    late SyncSettings settings;

    setUp(() async {
      settings = await _settings();
    });

    test('يطلب /health فقط ولا يرسل مفتاح API أو يقرأ بيانات ERP', () async {
      final fake = _FakeClient((request) {
        expect(request.method, 'GET');
        expect(request.url.path, '/health');
        expect(request.headers['Authorization'], isNull);
        expect(request.headers['x-api-key'], isNull);
        return _json({'status': 'ok'});
      });

      final result = await SyncClient(
        settings,
        client: fake,
      ).checkServerHealth();

      expect(result.ok, isTrue);
      expect(fake.requests, hasLength(1));
      expect(fake.requests.single.url.path, '/health');
    });

    test('لا يعرض جسم الاستجابة عند فشل الخادم', () async {
      final fake = _FakeClient(
        (_) => http.Response(
          '{"token":"test-key","customer":"Private Name"}',
          503,
        ),
      );

      final result = await SyncClient(
        settings,
        client: fake,
      ).checkServerHealth();

      expect(result.ok, isFalse);
      expect(result.statusCode, 503);
      expect(result.message, contains('HTTP 503'));
      expect(result.message, isNot(contains('test-key')));
      expect(result.message, isNot(contains('Private Name')));
    });

    test('ينقح تفاصيل الاستثناء ويحوّل انتهاء المهلة لرسالة عامة', () async {
      final throwing = _FakeClient(
        (_) => throw StateError('test-key customer@example.test'),
      );
      final failed = await SyncClient(
        settings,
        client: throwing,
      ).checkServerHealth();

      expect(failed.ok, isFalse);
      expect(failed.message, isNot(contains('test-key')));
      expect(failed.message, isNot(contains('customer@example.test')));

      final hanging = _HangingClient();
      final timedOut = await SyncClient(
        settings,
        client: hanging,
      ).checkServerHealth(timeout: const Duration(milliseconds: 5));

      expect(timedOut.ok, isFalse);
      expect(timedOut.message, isNot(contains('test-key')));
      expect(hanging.requests, hasLength(1));
    });
  });

  group('SyncClient.pushBackup', () {
    late SyncSettings settings;

    setUp(() async {
      settings = await _settings();
    });

    test('يرسل baseRevision ويحفظ revision الجديد بعد نجاح الخادم', () async {
      await _remember(settings, 7);
      final fake = _FakeClient((request) {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/backup/import');
        final payload = jsonDecode((request as http.Request).body) as Map;
        expect(payload['baseRevision'], 7);
        expect(request.headers['Authorization'], 'Bearer test-key');
        return _json({
          'data': {'imported': 42, 'serverRevision': 8},
        });
      });

      final result = await SyncClient(
        settings,
        client: fake,
      ).pushBackup({'format': 'modern-tech-erp-backup'});

      expect(result.imported, 42);
      expect(result.serverRevision, 8);
      expect(result.baselineSaved, isTrue);
      expect(settings.serverRevision, 8);
      expect(fake.requests, hasLength(1));
    });

    test(
      'يسمح بأول رفع فقط إذا كان الخادم فارغًا ويستخدم revision المرصود',
      () async {
        final fake = _FakeClient((request) {
          if (request.url.path == '/api/v1/sync/status') {
            expect(request.method, 'GET');
            return _json(_status(revision: 3, totalRows: 0));
          }
          expect(request.url.path, '/api/v1/backup/import');
          final payload = jsonDecode((request as http.Request).body) as Map;
          expect(payload['baseRevision'], 3);
          return _json({
            'data': {'imported': 2, 'serverRevision': 4},
          });
        });

        final result = await SyncClient(
          settings,
          client: fake,
        ).pushBackup({'format': 'modern-tech-erp-backup'});

        expect(fake.requests.map((r) => r.url.path), [
          '/api/v1/sync/status',
          '/api/v1/backup/import',
        ]);
        expect(result.serverRevision, 4);
        expect(settings.serverRevision, 4);
      },
    );

    test('يمنع أول رفع إلى خادم غير فارغ عند غياب baseline', () async {
      final fake = _FakeClient((request) {
        expect(request.url.path, '/api/v1/sync/status');
        return _json(_status(revision: 5, totalRows: 1));
      });
      final client = SyncClient(settings, client: fake);

      await expectLater(
        client.pushBackup({'format': 'modern-tech-erp-backup'}),
        throwsA(isA<SyncBaselineRequiredException>()),
      );

      expect(fake.requests, hasLength(1));
      expect(settings.serverRevision, isNull);
    });

    test('يحوّل 409 إلى تعارض ولا يحدّث baseline القديم', () async {
      await _remember(settings, 2);
      final fake = _FakeClient((request) {
        return _json({
          'error': {
            'code': 'sync_conflict',
            'message': 'تغيرت بيانات الخادم',
            'fields': {'serverRevision': '3'},
          },
        }, statusCode: 409);
      });
      final client = SyncClient(settings, client: fake);

      try {
        await client.pushBackup({'format': 'modern-tech-erp-backup'});
        fail('كان يجب رفض النسخة القديمة');
      } on SyncConflictException catch (error) {
        expect(error.serverRevision, 3);
        expect(error.toString(), 'تغيرت بيانات الخادم');
      }
      expect(settings.serverRevision, 2);
    });

    test('تظهر رسالة خطأ الخادم عند رفض المصادقة', () async {
      await _remember(settings, 0);
      final fake = _FakeClient(
        (_) => _json({
          'error': {'code': 'unauthorized', 'message': 'مفتاح غير صالح'},
        }, statusCode: 401),
      );

      await expectLater(
        SyncClient(settings, client: fake).pushBackup({'format': 'x'}),
        throwsA(
          isA<StateError>().having(
            (error) => error.toString(),
            'message',
            contains('مفتاح غير صالح'),
          ),
        ),
      );
    });
  });

  group('SyncClient.pullBackup', () {
    late SyncSettings settings;

    setUp(() async {
      settings = await _settings();
    });

    test(
      'يجلب النسخة وrevision دون اعتماد baseline قبل الدمج المحلي',
      () async {
        final fake = _FakeClient((request) {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/backup/export');
          expect(request.headers['Authorization'], 'Bearer test-key');
          return _json({
            'data': {
              'format': 'modern-tech-erp-backup',
              'formatVersion': 1,
              'tables': {'customers': []},
            },
            'serverRevision': 11,
          });
        });
        final client = SyncClient(settings, client: fake);
        final pulled = await client.pullBackup();

        expect(pulled.backup['format'], 'modern-tech-erp-backup');
        expect(pulled.serverRevision, 11);
        expect(settings.serverRevision, isNull);

        await client.recordPulledBackupApplied(pulled);
        expect(settings.serverRevision, 11);
      },
    );

    test('يرفض استجابة تصدير بلا بيانات نسخة أو revision', () async {
      final missingBackup = _FakeClient((_) => _json({'serverRevision': 4}));
      await expectLater(
        SyncClient(settings, client: missingBackup).pullBackup(),
        throwsA(isA<FormatException>()),
      );

      final missingRevision = _FakeClient(
        (_) => _json({
          'data': {'format': 'modern-tech-erp-backup', 'tables': {}},
        }),
      );
      await expectLater(
        SyncClient(settings, client: missingRevision).pullBackup(),
        throwsA(isA<FormatException>()),
      );
    });

    test('يرفض اعتماد baseline إذا تغيرت الوجهة بعد تنزيل النسخة', () async {
      final fake = _FakeClient(
        (_) => _json({
          'data': {'format': 'modern-tech-erp-backup', 'tables': {}},
          'serverRevision': 11,
        }),
      );
      final client = SyncClient(settings, client: fake);
      final pulled = await client.pullBackup();
      await settings.save(
        baseUrl: 'https://other.example.com',
        apiKey: 'other-key',
        autoSync: false,
      );

      await expectLater(
        client.recordPulledBackupApplied(pulled),
        throwsA(isA<StateError>()),
      );
      expect(settings.serverRevision, isNull);
    });
  });

  group('SyncSettings', () {
    test(
      'يرحّل المفتاح القديم بعد التحقق من الحفظ الآمن ويحذف النص القديم',
      () async {
        SharedPreferences.setMockInitialValues({'sync_api_key': 'legacy-key'});
        final prefs = await SharedPreferences.getInstance();
        final secure = FakeApiKeyStorage();
        final settings = SyncSettings(prefs, apiKeyStorage: secure);

        await settings.initialize();

        expect(settings.apiKey, 'legacy-key');
        expect(secure.value, 'legacy-key');
        expect(prefs.containsKey('sync_api_key'), isFalse);
      },
    );

    test('يحافظ على المفتاح القديم إذا فشلت الكتابة الآمنة', () async {
      SharedPreferences.setMockInitialValues({'sync_api_key': 'legacy-key'});
      final prefs = await SharedPreferences.getInstance();
      final secure = FakeApiKeyStorage()
        ..writeError = StateError('write failed');
      final settings = SyncSettings(prefs, apiKeyStorage: secure);

      await expectLater(settings.initialize(), throwsStateError);

      expect(prefs.getString('sync_api_key'), 'legacy-key');
      expect(settings.apiKey, isEmpty);
      settings.continueWithoutSecureStorage();
      expect(settings.secureStorageAvailable, isFalse);
      expect(settings.isConfigured, isFalse);
      expect(settings.lastSyncMessage, contains('المزامنة معطلة'));

      secure.writeError = null;
      await settings.save(
        baseUrl: 'https://example.com',
        apiKey: 'new-secure-key',
        autoSync: false,
      );
      expect(secure.value, 'new-secure-key');
      expect(settings.secureStorageAvailable, isTrue);
      expect(prefs.containsKey('sync_api_key'), isFalse);
      expect(settings.lastSyncMessage, isNull);
    });

    test(
      'يقدّم القيمة الآمنة على القديمة ويحذف النسخة النصية القديمة',
      () async {
        SharedPreferences.setMockInitialValues({'sync_api_key': 'legacy-key'});
        final prefs = await SharedPreferences.getInstance();
        final settings = SyncSettings(
          prefs,
          apiKeyStorage: FakeApiKeyStorage('secure-key'),
        );

        await settings.initialize();

        expect(settings.apiKey, 'secure-key');
        expect(prefs.containsKey('sync_api_key'), isFalse);
      },
    );

    test('يحفظ المفتاح في التخزين الآمن ويمسحه عند clear', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final secure = FakeApiKeyStorage();
      final settings = SyncSettings(prefs, apiKeyStorage: secure);
      await settings.initialize();
      await settings.save(
        baseUrl: 'https://example.com',
        apiKey: 'secure-key',
        autoSync: false,
      );

      expect(secure.value, 'secure-key');
      expect(prefs.containsKey('sync_api_key'), isFalse);
      await settings.clear();
      expect(secure.value, isNull);
      expect(settings.apiKey, isEmpty);
    });

    test('لا يحفظ revision القديم إذا تزامن تغيير الوجهة مع الطلب', () async {
      final settings = await _settings();
      await _remember(settings, 9);
      final oldConnection = settings.connectionIdentity;

      final saving = settings.save(
        baseUrl: 'https://other.example.com',
        apiKey: 'other-key',
        autoSync: false,
      );
      final baselineSaved = await settings.rememberServerRevision(
        10,
        expectedConnection: oldConnection,
      );
      await saving;

      expect(baselineSaved, isFalse);
      expect(settings.serverRevision, isNull);
    });

    test('يمسح baseline عند تغيير الخادم أو مفتاح API فقط', () async {
      final settings = await _settings();
      await _remember(settings, 9);
      await settings.save(
        baseUrl: 'https://example.com/',
        apiKey: 'test-key',
        autoSync: false,
      );
      expect(settings.serverRevision, 9);

      await settings.save(
        baseUrl: 'https://example.com',
        apiKey: 'new-key',
        autoSync: false,
      );
      expect(settings.serverRevision, isNull);
    });

    test('يقبل HTTPS وHTTP على loopback فقط ويرفض HTTP العام', () async {
      final settings = await _settings();
      expect(settings.normalizedBaseUrl, 'https://example.com');

      for (final url in [
        'http://localhost:8080',
        'http://127.0.0.1:8080',
        'http://[::1]:8080',
      ]) {
        await settings.save(baseUrl: url, apiKey: 'test-key', autoSync: false);
        expect(settings.normalizedBaseUrl, url);
      }

      await expectLater(
        settings.save(
          baseUrl: 'http://public.example.com',
          apiKey: 'test-key',
          autoSync: false,
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(settings.baseUrl, 'http://[::1]:8080');
    });

    test('لا يرسل Bearer key من إعداد قديم يحتوي HTTP عامًا', () async {
      SharedPreferences.setMockInitialValues({
        'sync_base_url': 'http://public.example.com',
        'sync_api_key': 'must-not-leak',
      });
      final prefs = await SharedPreferences.getInstance();
      final insecureSettings = SyncSettings(
        prefs,
        apiKeyStorage: FakeApiKeyStorage(),
      );
      await insecureSettings.initialize();
      final fake = _FakeClient((request) => _json({'data': {}}));

      expect(insecureSettings.normalizedBaseUrl, isNull);
      expect(insecureSettings.isConfigured, isFalse);
      await expectLater(
        SyncClient(insecureSettings, client: fake).fetchStatus(),
        throwsA(isA<StateError>()),
      );
      expect(fake.requests, isEmpty);
    });
  });
}
