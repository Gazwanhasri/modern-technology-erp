import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'app_database.dart';

const _uuid = Uuid();

/// تنقية رقم هاتف إلى صيغة دولية بأرقام فقط مناسبة لرابط wa.me.
///
/// يقبل أرقامًا محلية تبدأ بـ `0` فيحوّلها بإضافة رمز الدولة الافتراضي
/// (967 اليمن ما لم يُمرَّر غيره)، وأرقامًا تبدأ بـ `+` أو برمز دولة
/// مباشرة. يُعيد `null` عند غياب رقم صالح (أقل من 9 أرقام).
String? normalizePhone(String? raw, {String defaultCountryCode = '967'}) {
  if (raw == null) return null;
  var digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.isEmpty) return null;
  if (digits.startsWith('+')) {
    digits = digits.substring(1);
  } else if (digits.startsWith('00')) {
    digits = digits.substring(2);
  } else if (digits.startsWith('0')) {
    digits = '$defaultCountryCode${digits.substring(1)}';
  }
  if (digits.length < 9 || digits.length > 15) return null;
  if (!RegExp(r'^[0-9]+$').hasMatch(digits)) return null;
  return digits;
}

/// رابط wa.me الرسمي برسالة جاهزة مشفرة.
Uri whatsappUri(String normalizedPhone, String body) => Uri.parse(
  'https://wa.me/$normalizedPhone?text=${Uri.encodeComponent(body)}',
);

/// استبدال متغيرات القالب `{key}` بالقيم المعطاة؛ المفاتيح الغائبة
/// تبقى كما هي حتى يلاحظها المستخدم قبل الإرسال.
String renderTemplate(String body, Map<String, String> variables) {
  var out = body;
  variables.forEach((key, value) {
    out = out.replaceAll('{$key}', value);
  });
  return out;
}

/// قوالب افتراضية عربية تُزرع عند أول تشغيل لصفحة المراسلات.
const defaultTemplates = <({String name, String body, String category})>[
  (
    name: 'فاتورة جديدة',
    body:
        'مرحبًا {name}،\n'
        'تم إصدار فاتورة رقم {number} بمبلغ {total}.\n'
        'شكرًا لتعاملكم معنا.',
    category: 'فاتورة',
  ),
  (
    name: 'تذكير بالدفع',
    body:
        'مرحبًا {name}،\n'
        'نذكّركم بأن مبلغ {remaining} من الفاتورة {number} '
        'لم يُسدَّد بعد. شكرًا لكم.',
    category: 'تذكير',
  ),
  (
    name: 'جهاز جاهز للاستلام',
    body:
        'مرحبًا {name}،\n'
        'جهازكم ({device}) أصبح جاهزًا للاستلام في قسم الصيانة.\n'
        'رقم الطلب {number}.',
    category: 'صيانة',
  ),
  (
    name: 'استلام طلب صيانة',
    body:
        'مرحبًا {name}،\n'
        'تم استلام جهازكم ({device}) برقم طلب {number} وسيتم إشعاركم '
        'عند جاهزيته.',
    category: 'صيانة',
  ),
  (
    name: 'شكر بعد الإصلاح',
    body:
        'مرحبًا {name}،\n'
        'شكرًا لثقتكم بنا. تم تسليم جهازكم ({device}) بعد الصيانة.\n'
        'نسعد بخدمتكم دائمًا.',
    category: 'صيانة',
  ),
];

/// بيانات إنشاء/تعديل قالب.
class MessageTemplateDraft {
  const MessageTemplateDraft({
    required this.name,
    required this.body,
    this.category = 'عام',
  });

  final String name;
  final String body;
  final String category;
}

/// بيانات تسجيل رسالة مرسلة.
class MessageLogDraft {
  const MessageLogDraft({
    required this.recipientPhone,
    required this.body,
    this.templateId,
    this.recipientName,
    this.channel = 'whatsapp',
    this.status = 'opened',
    this.referenceType,
    this.referenceId,
  });

  final String? templateId;
  final String? recipientName;

  /// رقم مُنقَّى مسبقًا عبر [normalizePhone].
  final String recipientPhone;
  final String body;
  final String channel;
  final String status;
  final String? referenceType;
  final String? referenceId;
}

/// مستودع قوالب وسجل مراسلات WhatsApp.
class MessagingRepository {
  MessagingRepository(this._db);

  final AppDatabase _db;

  Stream<List<MessageTemplate>> watchTemplates() =>
      (_db.select(_db.messageTemplates)
            ..where((t) => t.archivedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.name)]))
          .watch();

  Stream<List<MessageLogData>> watchLog() => (_db.select(
    _db.messageLog,
  )..orderBy([(t) => OrderingTerm.desc(t.sentAt)])).watch();

  /// زرع القوالب الافتراضية مرة واحدة عند خلو الجدول من القوالب النشطة.
  Future<void> ensureDefaultTemplates() async {
    final count =
        await (_db.selectOnly(_db.messageTemplates)
              ..addColumns([_db.messageTemplates.id.count()])
              ..where(_db.messageTemplates.archivedAt.isNull()))
            .getSingle();
    if ((count.read(_db.messageTemplates.id.count()) ?? 0) > 0) return;
    final now = DateTime.now();
    await _db.transaction(() async {
      for (final t in defaultTemplates) {
        await _db
            .into(_db.messageTemplates)
            .insert(
              MessageTemplatesCompanion.insert(
                id: _uuid.v4(),
                name: t.name,
                body: t.body,
                category: Value(t.category),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
    });
  }

  Future<MessageTemplate> createTemplate(MessageTemplateDraft draft) async {
    final now = DateTime.now();
    final id = _uuid.v4();
    await _db
        .into(_db.messageTemplates)
        .insert(
          MessageTemplatesCompanion.insert(
            id: id,
            name: draft.name.trim(),
            body: draft.body.trim(),
            category: Value(
              draft.category.trim().isEmpty ? 'عام' : draft.category.trim(),
            ),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return _templateById(id);
  }

  Future<void> updateTemplate(String id, MessageTemplateDraft draft) async {
    await (_db.update(
      _db.messageTemplates,
    )..where((t) => t.id.equals(id))).write(
      MessageTemplatesCompanion(
        name: Value(draft.name.trim()),
        body: Value(draft.body.trim()),
        category: Value(
          draft.category.trim().isEmpty ? 'عام' : draft.category.trim(),
        ),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> archiveTemplate(String id) =>
      (_db.update(_db.messageTemplates)..where((t) => t.id.equals(id))).write(
        MessageTemplatesCompanion(
          archivedAt: Value(DateTime.now()),
          updatedAt: Value(DateTime.now()),
        ),
      );

  Future<MessageTemplate> _templateById(String id) => (_db.select(
    _db.messageTemplates,
  )..where((t) => t.id.equals(id))).getSingle();

  /// تسجيل رسالة في السجل. الرقم يُنقَّى هنا دفاعيًا ويُرفض غير الصالح.
  Future<MessageLogData> logMessage(MessageLogDraft draft) async {
    final phone = normalizePhone(draft.recipientPhone);
    if (phone == null) {
      throw ArgumentError('رقم هاتف المستلم غير صالح');
    }
    if (draft.body.trim().isEmpty) {
      throw ArgumentError('نص الرسالة فارغ');
    }
    final now = DateTime.now();
    final id = _uuid.v4();
    await _db
        .into(_db.messageLog)
        .insert(
          MessageLogCompanion.insert(
            id: id,
            templateId: Value(draft.templateId),
            recipientName: Value(_trimOrNull(draft.recipientName)),
            recipientPhone: phone,
            body: draft.body.trim(),
            channel: Value(draft.channel),
            status: Value(draft.status),
            referenceType: Value(draft.referenceType),
            referenceId: Value(draft.referenceId),
            sentAt: now,
            createdAt: now,
          ),
        );
    return (_db.select(
      _db.messageLog,
    )..where((t) => t.id.equals(id))).getSingle();
  }

  /// آخر مراسلات لرقم معين (بعد التنقية) — لعرضها في تفاصيل الطرف.
  Future<List<MessageLogData>> historyForPhone(String rawPhone) async {
    final phone = normalizePhone(rawPhone);
    if (phone == null) return const [];
    return (_db.select(_db.messageLog)
          ..where((t) => t.recipientPhone.equals(phone))
          ..orderBy([(t) => OrderingTerm.desc(t.sentAt)]))
        .get();
  }
}

String? _trimOrNull(String? v) {
  final s = v?.trim() ?? '';
  return s.isEmpty ? null : s;
}
