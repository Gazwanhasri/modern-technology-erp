import 'package:drift/drift.dart';
import 'package:drift/native.dart';

/// احتياطي للمنصات غير المدعومة.
QueryExecutor openMemoryDatabaseImpl() => NativeDatabase.memory();
