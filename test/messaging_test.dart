import 'package:flutter_test/flutter_test.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/messaging_repository.dart';

void main() {
  group('المراسلات WhatsApp (المرحلة 7)', () {
    late AppDatabase db;
    late MessagingRepository messaging;

    setUp(() {
      db = AppDatabase.inMemory();
      messaging = MessagingRepository(db);
    });
    tearDown(() => db.close());

    test('تنقية الهاتف: محلي ودولي وقصير مرفوض', () {
      expect(normalizePhone('0771234567'), '967771234567');
      expect(normalizePhone('+967 771 234 567'), '967771234567');
      expect(normalizePhone('00967771234567'), '967771234567');
      expect(normalizePhone('967771234567'), '967771234567');
      expect(normalizePhone('12345'), isNull);
      expect(normalizePhone(''), isNull);
      expect(normalizePhone(null), isNull);
    });

    test('رابط wa.me ورسم القالب بالمتغيرات', () {
      final uri = whatsappUri('967771234567', 'مرحبًا أحمد');
      expect(uri.scheme, 'https');
      expect(uri.host, 'wa.me');
      expect(uri.path, '/967771234567');
      expect(uri.queryParameters['text'], 'مرحبًا أحمد');
      final rendered = renderTemplate('مرحبًا {name} فاتورة {number}', {
        'name': 'أحمد',
        'number': 'INV-0007',
      });
      expect(rendered, 'مرحبًا أحمد فاتورة INV-0007');
    });

    test('زرع القوالب الافتراضية مرة واحدة وتسجيل رسالة', () async {
      await messaging.ensureDefaultTemplates();
      await messaging.ensureDefaultTemplates();
      final templates = await messaging.watchTemplates().first;
      expect(templates.length, defaultTemplates.length);
      expect(templates.map((t) => t.name), contains('تذكير بالدفع'));

      final created = await messaging.createTemplate(
        const MessageTemplateDraft(name: 'مخصص', body: 'أهلًا {name}'),
      );
      await messaging.updateTemplate(
        created.id,
        const MessageTemplateDraft(name: 'مخصص 2', body: 'أهلًا وسهلًا'),
      );
      final after = await messaging.watchTemplates().first;
      expect(after.firstWhere((t) => t.id == created.id).name, 'مخصص 2');

      await messaging.archiveTemplate(created.id);
      final active = await messaging.watchTemplates().first;
      expect(active.where((t) => t.id == created.id), isEmpty);

      final log = await messaging.logMessage(
        const MessageLogDraft(
          recipientName: 'أحمد',
          recipientPhone: '0771234567',
          body: 'مرحبًا أحمد',
          referenceType: 'invoice',
          referenceId: 'inv-1',
        ),
      );
      expect(log.recipientPhone, '967771234567');
      expect(log.status, 'opened');
      final history = await messaging.historyForPhone('+967771234567');
      expect(history.map((m) => m.id), contains(log.id));
      expect(
        () => messaging.logMessage(
          const MessageLogDraft(recipientPhone: '12', body: 'x'),
        ),
        throwsArgumentError,
      );
    });
  });
}
