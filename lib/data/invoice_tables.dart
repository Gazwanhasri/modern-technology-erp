import 'package:drift/drift.dart';

/// جداول المرحلة 4: الفواتير وبنودها وحركات المخزون.
///
/// أسعار البنود تُنسخ داخل الفاتورة وقت الإصدار ولا تُقرأ لاحقًا من
/// دليل الأصناف. المبالغ أعداد صحيحة بأصغر وحدة، والكميات بالألف.
/// الفاتورة الملغاة تُعلَّم بـ `cancelledAt` ولا تُحذف أبدًا.

/// نوع الفاتورة: بيع لعميل أو شراء من مورد.
enum InvoiceKind { sale, purchase }

class Invoices extends Table {
  TextColumn get id => text()();
  TextColumn get number => text().withLength(min: 1, max: 30)();
  TextColumn get kind => text()(); // sale | purchase
  TextColumn get partyId => text()();
  TextColumn get partyName => text()(); // نسخة وقت الإصدار
  DateTimeColumn get issuedAt => dateTime()();
  DateTimeColumn get dueAt => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('open'))();
  // open | paid | partial | cancelled
  IntColumn get subtotalMinor => integer().withDefault(const Constant(0))();
  IntColumn get discountMinor => integer().withDefault(const Constant(0))();
  IntColumn get taxMinor => integer().withDefault(const Constant(0))();
  IntColumn get totalMinor => integer().withDefault(const Constant(0))();
  IntColumn get paidMinor => integer().withDefault(const Constant(0))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get cancelledAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class InvoiceItems extends Table {
  TextColumn get id => text()();
  TextColumn get invoiceId => text().references(Invoices, #id)();
  TextColumn get productId => text().nullable()();
  TextColumn get name => text().withLength(min: 1, max: 200)();
  TextColumn get unit => text().withDefault(const Constant('حبة'))();
  IntColumn get quantityMilli => integer()();
  IntColumn get unitPriceMinor => integer()();
  IntColumn get lineTotalMinor => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// حركة مخزون واحدة لكل بند فاتورة معتمدة. موجب = وارد، سالب = صادر.
class StockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text()();
  TextColumn get invoiceId => text().nullable()();
  IntColumn get deltaMilli => integer()();
  TextColumn get reason => text()(); // sale | purchase | opening | adjustment
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
