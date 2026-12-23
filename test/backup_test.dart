import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/backup_service.dart';
import 'package:modern_tech_erp/data/parties_repository.dart';

void main() {
  group('النسخ الاحتياطي والمزامنة (المرحلة 8)', () {
    late AppDatabase db;
    late BackupService backup;
    late CustomersRepository customers;

    setUp(() {
      db = AppDatabase.inMemory();
      backup = BackupService(db);
      customers = CustomersRepository(db);
    });
    tearDown(() => db.close());

    test('تصدير ثم استيراد إلى قاعدة فارغة يعيد السجلات', () async {
      final created = await customers.create(
        const PartyDraft(name: 'عميل النسخة', phone: '0771234567'),
      );
      final exported = await backup.exportAll();
      expect(exported['format'], BackupService.format);
      expect(backup.validateBackup(exported), isEmpty);
      final customersTable = (exported['tables'] as Map)['customers'] as List;
      expect(customersTable, hasLength(1));
      expect(customersTable.single['name'], 'عميل النسخة');

      final db2 = AppDatabase.inMemory();
      final backup2 = BackupService(db2);
      final count = await backup2.importBackup(exported);
      expect(count, greaterThanOrEqualTo(1));
      final restored = await CustomersRepository(db2).watchActive().first;
      expect(restored.single.id, created.id);
      expect(restored.single.name, 'عميل النسخة');
      await db2.close();

      // الاستيراد الثاني لنفس النسخة يدمج ولا يكرر
      final again = await backup.importBackup(exported);
      expect(again, greaterThanOrEqualTo(1));
      final all = await customers.watchActive().first;
      expect(all.where((c) => c.id == created.id), hasLength(1));
    });

    test('نسخة تالفة تُرفض قبل أي كتابة', () async {
      final bad = <String, dynamic>{
        'format': 'other',
        'formatVersion': 1,
        'tables': <String, dynamic>{},
      };
      expect(backup.validateBackup(bad), isNotEmpty);
      expect(() => backup.importBackup(bad), throwsArgumentError);

      final exported = await backup.exportAll();
      final broken = jsonDecode(jsonEncode(exported)) as Map<String, dynamic>;
      (broken['tables'] as Map).remove('customers');
      expect(backup.validateBackup(broken), isNotEmpty);
    });

    test('عمود أو جدول مجهول في النسخة يُرفض قبل أي كتابة', () async {
      await customers.create(
        const PartyDraft(name: 'عميل الحماية', phone: '0771234567'),
      );
      final exported = await backup.exportAll();

      // عمود خارج القائمة المسموحة (محاولة حقن عبر مفتاح)
      final evilColumn =
          jsonDecode(jsonEncode(exported)) as Map<String, dynamic>;
      final rows = (evilColumn['tables'] as Map)['customers'] as List;
      (rows.single as Map)['name) VALUES (1); DROP TABLE customers; --'] = 'x';
      expect(backup.validateBackup(evilColumn), isNotEmpty);
      expect(() => backup.importBackup(evilColumn), throwsArgumentError);

      // جدول غير معروف
      final evilTable =
          jsonDecode(jsonEncode(exported)) as Map<String, dynamic>;
      (evilTable['tables'] as Map)['users'] = <dynamic>[];
      expect(backup.validateBackup(evilTable), isNotEmpty);

      // معرف غير نصي
      final badId = jsonDecode(jsonEncode(exported)) as Map<String, dynamic>;
      ((badId['tables'] as Map)['customers'] as List).single['id'] = 42;
      expect(backup.validateBackup(badId), isNotEmpty);

      // لم يتغير شيء في القاعدة
      final all = await customers.watchActive().first;
      expect(all, hasLength(1));
      expect(all.single.name, 'عميل الحماية');
    });
  });
}
