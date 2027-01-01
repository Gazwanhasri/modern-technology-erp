import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modern_tech_erp/app/sync_settings.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/backup_service.dart';
import 'package:modern_tech_erp/data/parties_repository.dart';
import 'package:modern_tech_erp/sync/one_click_sync_service.dart';
import 'package:modern_tech_erp/sync/sync_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_api_key_storage.dart';

void main() {
  late AppDatabase local;
  late SyncSettings settings;
  late Map<String, dynamic> remoteBackup;
  late List<String> requests;
  late int revision;
  late bool conflict;

  setUp(() async {
    final remote = AppDatabase.inMemory();
    await CustomersRepository(remote)
        .create(const PartyDraft(name: 'عميل الخادم'));
    remoteBackup = await BackupService(remote).exportAll();
    await remote.close();
    local = AppDatabase.inMemory();
    SharedPreferences.setMockInitialValues({});
    settings = SyncSettings(
      await SharedPreferences.getInstance(),
      apiKeyStorage: FakeApiKeyStorage(),
    );
    await settings.initialize();
    await settings.save(
      baseUrl: 'https://example.com',
      apiKey: 'test-key',
      autoSync: false,
    );
    requests = [];
    revision = 4;
    conflict = false;
  });
  tearDown(() async {
    await local.close();
  });

  http.Response response(Map<String, dynamic> body, [int status = 200]) =>
      http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      );

  OneClickSyncService service() {
    final httpClient = MockClient((request) async {
      final path = request.url.path;
      requests.add(path);
      if (path == '/health' || path == '/api/v1/customers') return response({});
      if (path == '/api/v1/sync/status') {
        return response({
          'data': {
            'schemaVersion': 6,
            'revision': revision,
            'totalRows': 1,
            'tables': {'customers': 1},
          },
        });
      }
      if (path == '/api/v1/backup/export') {
        return response({'data': remoteBackup, 'serverRevision': revision});
      }
      if (path == '/api/v1/backup/import') {
        if (conflict) {
          return response({
            'error': {'code': 'sync_conflict', 'message': 'تعارض'},
          }, 409);
        }
        return response({
          'data': {'imported': 1, 'serverRevision': revision + 1},
        });
      }
      throw StateError('Unexpected request $path');
    });
    return OneClickSyncService(
      database: local,
      syncSettings: settings,
      client: SyncClient(settings, client: httpClient),
    );
  }

  test(
    'Declining initial merge leaves local data and baseline unchanged',
    () async {
      final result = await service().syncNow(
        confirmMerge: (rev) async {
          expect(rev, 4);
          return false;
        },
      );
      expect(result.cancelled, isTrue);
      expect(settings.serverRevision, isNull);
      expect(await CustomersRepository(local).watchActive().first, isEmpty);
      expect(requests, isNot(contains('/api/v1/backup/export')));
      expect(requests, isNot(contains('/api/v1/backup/import')));
    },
  );

  test('A changed server revision also requires merge approval', () async {
    await settings.rememberServerRevision(
      3,
      expectedConnection: settings.connectionIdentity,
    );
    final result = await service().syncNow(confirmMerge: (_) async => false);
    expect(result.cancelled, isTrue);
    expect(settings.serverRevision, 3);
    expect(requests, isNot(contains('/api/v1/backup/export')));
  });

  test('Approved merge imports and pushes the new baseline', () async {
    final result = await service().syncNow(confirmMerge: (_) async => true);
    expect(result.cancelled, isFalse);
    expect(result.serverRevision, 5);
    expect(settings.serverRevision, 5);
    expect(
      (await CustomersRepository(local).watchActive().first).single.name,
      'عميل الخادم',
    );
  });

  test(
    'A push conflict does not automatically overwrite local records',
    () async {
      await settings.rememberServerRevision(
        4,
        expectedConnection: settings.connectionIdentity,
      );
      await CustomersRepository(local)
          .create(const PartyDraft(name: 'عميل محلي'));
      conflict = true;
      await expectLater(
        service().syncNow(confirmMerge: (_) async => true),
        throwsA(isA<SyncConflictException>()),
      );
      expect(requests, isNot(contains('/api/v1/backup/export')));
      expect(settings.serverRevision, 4);
      expect(
        (await CustomersRepository(local).watchActive().first).single.name,
        'عميل محلي',
      );
    },
  );
}
