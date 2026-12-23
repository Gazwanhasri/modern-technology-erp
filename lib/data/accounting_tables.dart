import 'package:drift/drift.dart';

/// جداول المرحلة 5: المحاسبة المزدوجة والصندوق وكشوف الحساب.
///
/// كل فاتورة معتمدة تولّد قيدًا محاسبيًا متوازنًا (مدين = دائن):
/// - فاتورة بيع: مدين صندوق/عميل، دائن إيرادات (+ ضريبة مستحقة).
/// - فاتورة شراء: مدين مخزون/مصروفات، دائن صندوق/مورد.
/// الإلغاء يسجّل قيدًا عكسيًا ولا يُحذف أي قيد أبدًا.
/// المبالغ أعداد صحيحة بأصغر وحدة للعملة.

/// حساب محاسبي ضمن شجرة حسابات بسيطة.
class Accounts extends Table {
  TextColumn get id => text()();
  TextColumn get code => text().withLength(min: 1, max: 20)();
  TextColumn get name => text().withLength(min: 1, max: 200)();

  /// asset | liability | equity | revenue | expense
  TextColumn get type => text()();
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// قيد محاسبي: رأس القيد، وبنوده في [JournalLines].
class JournalEntries extends Table {
  TextColumn get id => text()();

  /// sale_invoice | purchase_invoice | payment_in | payment_out |
  /// cash_in | cash_out | reversal | opening
  TextColumn get kind => text()();
  TextColumn get reference => text().withLength(min: 1, max: 100)();
  TextColumn get description => text().nullable()();
  TextColumn get partyId => text().nullable()();

  /// عميل | مورد
  TextColumn get partyKind => text().nullable()();
  TextColumn get invoiceId => text().nullable()();
  TextColumn get reversalOfId => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// بند قيد: مدين أو دائن على حساب واحد. أحدهما صفر دائمًا.
class JournalLines extends Table {
  TextColumn get id => text()();
  TextColumn get entryId => text().references(JournalEntries, #id)();
  TextColumn get accountId => text().references(Accounts, #id)();
  IntColumn get debitMinor => integer().withDefault(const Constant(0))();
  IntColumn get creditMinor => integer().withDefault(const Constant(0))();
  TextColumn get memo => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// حركة صندوق فعلية (نقدية): واردة أو صادرة.
class CashMovements extends Table {
  TextColumn get id => text()();

  /// in | out
  TextColumn get direction => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get category => text().withDefault(const Constant('عام'))();
  TextColumn get description => text().nullable()();
  TextColumn get partyId => text().nullable()();
  TextColumn get partyName => text().nullable()();
  TextColumn get invoiceId => text().nullable()();
  TextColumn get journalEntryId => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
