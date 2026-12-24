import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import 'tables.dart';

part 'database.g.dart';

const _revisionTrackedTables = <String>[
  'customers',
  'suppliers',
  'products',
  'invoices',
  'invoice_items',
  'stock_movements',
  'accounts',
  'journal_entries',
  'journal_lines',
  'cash_movements',
  'projects',
  'project_tasks',
  'project_expenses',
  'project_invoices',
  'maintenance_orders',
  'maintenance_parts',
  'message_templates',
  'message_log',
];

/// قاعدة بيانات الخادم (ملف SQLite أو ذاكرية للاختبارات).
@DriftDatabase(
  tables: [
    Customers,
    Suppliers,
    Products,
    Invoices,
    InvoiceItems,
    StockMovements,
    Accounts,
    JournalEntries,
    JournalLines,
    CashMovements,
    Projects,
    ProjectTasks,
    ProjectExpenses,
    ProjectInvoices,
    MaintenanceOrders,
    MaintenanceParts,
    MessageTemplates,
    MessageLog,
  ],
)
class ApiDatabase extends _$ApiDatabase {
  ApiDatabase(super.e);

  /// فتح ملف قاعدة بيانات على القرص.
  factory ApiDatabase.file(String path) =>
      ApiDatabase(LazyDatabase(() async => NativeDatabase(File(path))));

  /// قاعدة ذاكرية للاختبارات.
  factory ApiDatabase.inMemory() => ApiDatabase(NativeDatabase.memory());

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _ensureSyncRevisionTracking(seedExistingData: false);
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(invoices);
        await m.createTable(invoiceItems);
        await m.createTable(stockMovements);
      }
      if (from < 3) {
        await m.createTable(accounts);
        await m.createTable(journalEntries);
        await m.createTable(journalLines);
        await m.createTable(cashMovements);
      }
      if (from < 4) {
        await m.createTable(projects);
        await m.createTable(projectTasks);
        await m.createTable(projectExpenses);
        await m.createTable(projectInvoices);
        await m.createTable(maintenanceOrders);
        await m.createTable(maintenanceParts);
      }
      if (from < 5) {
        await m.createTable(messageTemplates);
        await m.createTable(messageLog);
      }
      if (from < 6) {
        await _ensureSyncRevisionTracking(seedExistingData: true);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await _ensureSyncRevisionTracking(seedExistingData: false);
    },
  );

  /// إصدار متزايد عند أي تعديل فعلي في بيانات ERP على الخادم.
  Future<int> syncRevision() async {
    final row = await customSelect(
      'SELECT revision FROM sync_metadata WHERE id = 1',
    ).getSingleOrNull();
    return (row?.data['revision'] as num?)?.toInt() ?? 0;
  }

  Future<void> _ensureSyncRevisionTracking({
    required bool seedExistingData,
  }) async {
    await customStatement(
      'CREATE TABLE IF NOT EXISTS sync_metadata('
      'id INTEGER PRIMARY KEY CHECK(id = 1), '
      'revision INTEGER NOT NULL)',
    );
    final existing = await customSelect(
      'SELECT revision FROM sync_metadata WHERE id = 1',
    ).get();
    if (existing.isEmpty) {
      var initialRevision = 0;
      if (seedExistingData) {
        for (final table in _revisionTrackedTables) {
          final rows = await customSelect(
            'SELECT 1 AS present FROM "$table" LIMIT 1',
          ).get();
          if (rows.isNotEmpty) {
            initialRevision = 1;
            break;
          }
        }
      }
      await customStatement(
        'INSERT OR IGNORE INTO sync_metadata(id, revision) VALUES (1, ?)',
        [initialRevision],
      );
    }

    // Recreate triggers on open so later schema migrations are also tracked.
    for (final table in _revisionTrackedTables) {
      final tableSql = _quoteIdentifier(table);
      final columnRows = await customSelect('PRAGMA table_info($tableSql)')
          .get();
      final columns = [
        for (final row in columnRows) row.data['name'] as String,
      ];
      if (columns.isEmpty) continue;
      final changed = columns
          .map((column) {
            final name = _quoteIdentifier(column);
            return 'NEW.$name IS NOT OLD.$name';
          })
          .join(' OR ');

      final insertTrigger = _quoteIdentifier('sync_revision_${table}_insert');
      final updateTrigger = _quoteIdentifier('sync_revision_${table}_update');
      final deleteTrigger = _quoteIdentifier('sync_revision_${table}_delete');
      await customStatement('DROP TRIGGER IF EXISTS $insertTrigger');
      await customStatement('DROP TRIGGER IF EXISTS $updateTrigger');
      await customStatement('DROP TRIGGER IF EXISTS $deleteTrigger');
      await customStatement(
        'CREATE TRIGGER $insertTrigger AFTER INSERT ON $tableSql '
        'BEGIN UPDATE sync_metadata SET revision = revision + 1 WHERE id = 1; END',
      );
      await customStatement(
        'CREATE TRIGGER $updateTrigger AFTER UPDATE ON $tableSql '
        'WHEN $changed '
        'BEGIN UPDATE sync_metadata SET revision = revision + 1 WHERE id = 1; END',
      );
      await customStatement(
        'CREATE TRIGGER $deleteTrigger AFTER DELETE ON $tableSql '
        'BEGIN UPDATE sync_metadata SET revision = revision + 1 WHERE id = 1; END',
      );
    }
  }

  String _quoteIdentifier(String value) => '"${value.replaceAll('"', '""')}"';
}
