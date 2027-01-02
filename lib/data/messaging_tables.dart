import 'package:drift/drift.dart';

/// جداول المرحلة 7: قوالب رسائل WhatsApp وسجل المراسلات.
///
/// الإرسال يتم عبر روابط `https://wa.me` الرسمية (يفتح WhatsApp أو
/// WhatsApp Web برسالة جاهزة) فلا حاجة لحساب Meta أو مفتاح API.
/// السجل يحفظ نص الرسالة الفعلي ووقت فتحها لتبقى المراسلة موثقة
/// داخل النظام حتى لو لم تُرسل عبر API رسمي لاحقًا.

/// قالب رسالة قابل لإعادة الاستخدام مع متغيرات بين قوسين معقوفين
/// مثل `{name}` و`{total}` و`{number}`.
class MessageTemplates extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 100)();
  TextColumn get body => text().withLength(min: 1, max: 2000)();
  TextColumn get category => text().withDefault(
    const Constant('عام'),
  )(); // عام | فاتورة | صيانة | تذكير
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get archivedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// سجل رسالة واحدة أُرسلت (أو فُتح رابطها) لطرف معين.
class MessageLog extends Table {
  TextColumn get id => text()();
  TextColumn get templateId => text().nullable()();
  TextColumn get recipientName => text().nullable()();
  TextColumn get recipientPhone => text()(); // بصيغة دولية بعد التنقية
  TextColumn get body => text().withLength(min: 1, max: 4000)();
  TextColumn get channel => text().withDefault(const Constant('whatsapp'))();
  TextColumn get status =>
      text().withDefault(const Constant('opened'))(); // opened | sent | failed
  TextColumn get referenceType =>
      text().nullable()(); // invoice | maintenance | party
  TextColumn get referenceId => text().nullable()();
  DateTimeColumn get sentAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
