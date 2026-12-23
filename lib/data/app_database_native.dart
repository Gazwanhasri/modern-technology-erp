import 'package:drift/drift.dart';
import 'package:drift/native.dart';

/// على Android/Windows: قاعدة SQLite ذاكرية للاختبارات.
QueryExecutor openMemoryDatabaseImpl() => NativeDatabase.memory();
