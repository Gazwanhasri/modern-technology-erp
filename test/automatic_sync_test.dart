import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modern_tech_erp/app/sync_settings.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/backup_service.dart';
import 'package:modern_tech_erp/data/invoice_tables.dart';
import 'package:modern_tech_erp/data/invoices_repository.dart';
import 'package:modern_tech_erp/data/parties_repository.dart';
import 'package:modern_tech_erp/sync/automatic_sync_service.dart';
import 'package:modern_tech_erp/sync/sync_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_api_key_storage.dart';

void main() {
  late AppDatabase local;
  late AppDatabase other;
  late SyncSettings settings;
  late Map<String, dynamic> remote;
  late int revision;
  late int uploads;
  late AutomaticSyncService service;
  late http.Client transport;

  http.Response reply(Map<String, dynamic> body, [int status = 200]) =>
      http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  setUp(() async {
    local = AppDatabase.inMemory();
    other = AppDatabase.inMemory();
    remote = await BackupService(other).exportAll();
    revision = 0;
    uploads = 0;
    SharedPreferences.setMockInitialValues({});
    settings = SyncSettings(
      await SharedPreferences.getInstance(),
      apiKeyStorage: FakeApiKeyStorage(),
    );
    await settings.initialize();
    await settings.save(
      baseUrl: 'https://example.com',
      apiKey: 'test-key',
      autoSync: true,
    );
    transport = MockClient((request) async {
      switch (request.url.path) {
        case '/api/v1/sync/status':
          final tables = remote['tables'] as Map;
          final count = tables.values.fold<int>(
            0,
            (sum, rows) => sum + (rows as List).length,
          );
          return reply({
            'data': {
              'schemaVersion': 6,
              'revision': revision,
              'totalRows': count,
              'tables': <String, int>{},
            },
          });
        case '/api/v1/backup/export':
          return reply({'data': remote, 'serverRevision': revision});
        case '/api/v1/backup/import':
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (body.remove('baseRevision') != revision) {
            return reply({
              'error': {'code': 'sync_conflict', 'message': 'تعارض'},
            }, 409);
          }
          remote = body;
          uploads++;
          revision++;
          return reply({
            'data': {'imported': 1, 'serverRevision': revision},
          });
        default:
          throw StateError('Unexpected request');
      }
    });
    service = AutomaticSyncService(
      database: local,
      settings: settings,
      client: SyncClient(settings, client: transport),
    );
  });

  tearDown(() async {
    service.close();
    transport.close();
    await local.close();
    await other.close();
  });

  test('uploads a new invoice and receives it on another device', () async {
    final customer = await CustomersRepository(local)
        .create(const PartyDraft(name: 'عميل اختبار'));
    final invoice = await InvoicesRepository(local).create(
      InvoiceDraft(
        kind: InvoiceKind.sale,
        partyId: customer.id,
        partyName: customer.name,
        lines: const [
          InvoiceLineDraft(
            name: 'بند اختبار',
            quantityMilli: 1000,
            unitPriceMinor: 2500,
          ),
        ],
      ),
    );
    expect(await service.syncOnce(), AutomaticSyncOutcome.uploaded);
    expect(await service.syncOnce(), AutomaticSyncOutcome.unchanged);
    expect(uploads, 1);

    // A separate device has its own preferences.
    SharedPreferences.setMockInitialValues({});
    final deviceSettings = SyncSettings(
      await SharedPreferences.getInstance(),
      apiKeyStorage: FakeApiKeyStorage(),
    );
    await deviceSettings.initialize();
    await deviceSettings.save(
      baseUrl: 'https://example.com',
      apiKey: 'test-key',
      autoSync: true,
    );
    final receiver = AutomaticSyncService(
      database: other,
      settings: deviceSettings,
      client: SyncClient(deviceSettings, client: transport),
    );
    expect(await receiver.syncOnce(), AutomaticSyncOutcome.downloaded);
    final saved = await InvoicesRepository(other)
        .getWithItems(invoice.invoice.id);
    expect(saved.invoice.totalMinor, 2500);
    deviceSettings.dispose();
  });

  test('does not overwrite when both devices changed', () async {
    await CustomersRepository(local).create(const PartyDraft(name: 'أول'));
    expect(await service.syncOnce(), AutomaticSyncOutcome.uploaded);
    await CustomersRepository(local).create(const PartyDraft(name: 'محلي'));
    await CustomersRepository(other).create(const PartyDraft(name: 'بعيد'));
    remote = await BackupService(other).exportAll();
    revision++;
    expect(await service.syncOnce(), AutomaticSyncOutcome.reviewRequired);
    expect(uploads, 1);
    expect(await CustomersRepository(local).watchActive().first, hasLength(2));
  });
}
