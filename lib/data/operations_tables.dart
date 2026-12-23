import 'package:drift/drift.dart';

import 'invoice_tables.dart';

/// جداول المرحلة 6: المشاريع والصيانة.
///
/// نفس القرارات الثابتة: مفاتيح UUID نصية، مبالغ أعداد صحيحة بأصغر
/// وحدة للعملة، لا حذف فعلي (أرشفة عبر `archivedAt` أو إلغاء بحالة).
/// المشروع والصيانة يرتبطان اختياريًا بفواتير قائمة (بيع/شراء) عبر
/// معرفات نصية حتى تبقى التكلفة المحققة محسوبة من الفواتير الفعلية
/// غير الملغاة، لا من أرقام حرة قد تنحرف عن المحاسبة.

/// حالة المشروع.
enum ProjectStatus { planned, active, onHold, completed, cancelled }

/// حالة طلب الصيانة.
enum MaintenanceStatus {
  received,
  diagnosing,
  inRepair,
  ready,
  delivered,
  cancelled,
}

class Projects extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get code => text().nullable()();
  TextColumn get customerId => text().nullable()();
  TextColumn get customerName => text().nullable()();
  TextColumn get location => text().nullable()();
  TextColumn get description => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('planned'))();
  IntColumn get budgetMinor => integer().withDefault(const Constant(0))();
  DateTimeColumn get startAt => dateTime().nullable()();
  DateTimeColumn get dueAt => dateTime().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get archivedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// بند تقدم/مرحلة داخل مشروع. النسبة المنجزة تُحسب من البنود المكتملة.
class ProjectTasks extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text().references(Projects, #id)();
  TextColumn get title => text().withLength(min: 1, max: 200)();
  TextColumn get notes => text().nullable()();
  BoolColumn get isDone => boolean().withDefault(const Constant(false))();
  DateTimeColumn get dueAt => dateTime().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// مصروف مباشر على مشروع (وقود، نقل، عمالة مؤقتة...). المصروف
/// الاختياري قد يرتبط بفاتورة شراء فيُحسب من الفاتورة بدل تكرار المبلغ.
class ProjectExpenses extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text().references(Projects, #id)();
  TextColumn get title => text().withLength(min: 1, max: 200)();
  IntColumn get amountMinor => integer()();
  TextColumn get category => text().withDefault(const Constant('عام'))();
  TextColumn get invoiceId => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// ربط صريح بين مشروع وفاتورة (بيع أو شراء) لاحتسابها في ملخص المشروع.
class ProjectInvoices extends Table {
  TextColumn get id => text()();
  TextColumn get projectId => text().references(Projects, #id)();
  TextColumn get invoiceId => text().references(Invoices, #id)();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class MaintenanceOrders extends Table {
  TextColumn get id => text()();
  TextColumn get number => text().withLength(min: 1, max: 30)();
  TextColumn get customerId => text().nullable()();
  TextColumn get customerName => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get device => text().withLength(min: 1, max: 200)();
  TextColumn get serialNumber => text().nullable()();
  TextColumn get faultDescription => text().nullable()();
  TextColumn get diagnosis => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('received'))();
  IntColumn get estimatedCostMinor =>
      integer().withDefault(const Constant(0))();
  IntColumn get laborCostMinor => integer().withDefault(const Constant(0))();
  DateTimeColumn get receivedAt => dateTime()();
  DateTimeColumn get promisedAt => dateTime().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  DateTimeColumn get deliveredAt => dateTime().nullable()();
  TextColumn get invoiceId => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get archivedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// قطعة مستخدمة في طلب صيانة. سعر القطعة يُنسخ وقت التسجيل.
class MaintenanceParts extends Table {
  TextColumn get id => text()();
  TextColumn get orderId => text().references(MaintenanceOrders, #id)();
  TextColumn get productId => text().nullable()();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  IntColumn get quantityMilli => integer()();
  IntColumn get unitPriceMinor => integer()();
  IntColumn get lineTotalMinor => integer()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
