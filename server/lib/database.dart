import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import 'tables.dart';

part 'database.g.dart';

/// قاعدة بيانات الخادم (ملف SQLite أو ذاكرية للاختبارات).
@DriftDatabase(tables: [Customers, Suppliers, Products])
class ApiDatabase extends _$ApiDatabase {
  ApiDatabase(super.e);

  /// فتح ملف قاعدة بيانات على القرص.
  factory ApiDatabase.file(String path) =>
      ApiDatabase(LazyDatabase(() async => NativeDatabase(File(path))));

  /// قاعدة ذاكرية للاختبارات.
  factory ApiDatabase.inMemory() => ApiDatabase(NativeDatabase.memory());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
