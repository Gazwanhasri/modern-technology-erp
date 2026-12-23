import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import 'tables.dart';

part 'database.g.dart';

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
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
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
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
