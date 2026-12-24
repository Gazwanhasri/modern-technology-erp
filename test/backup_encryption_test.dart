import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:modern_tech_erp/data/app_database.dart';
import 'package:modern_tech_erp/data/backup_encryption_service.dart';
import 'package:modern_tech_erp/data/backup_service.dart';
import 'package:modern_tech_erp/data/parties_repository.dart';

void main() {
  group('تشفير النسخ الاحتياطية', () {
    const password = 'correct horse battery staple';
    final encryption = BackupEncryptionService();

    test('يشفّر النسخة ثم يفكها دون كشف النص الأصلي', () async {
      final backup = <String, dynamic>{
        'format': BackupService.format,
        'formatVersion': BackupService.formatVersion,
        'exportedAt': '2026-12-23T00:00:00.000Z',
        'tables': <String, dynamic>{
          'customers': [
            {'id': 'customer-secret-id', 'name': 'اسم سري'},
          ],
        },
      };

      final encrypted = await encryption.encryptToJson(
        backup,
        password: password,
      );
      expect(encrypted, contains(BackupEncryptionService.format));
      expect(encrypted, isNot(contains('اسم سري')));
      expect(encrypted, isNot(contains('customer-secret-id')));

      final restored = await encryption.decryptFromJson(
        encrypted,
        password: password,
      );
      expect(restored, equals(backup));
    });

    test('يرفض كلمة المرور الخاطئة والبيانات المعدلة', () async {
      final encrypted = await encryption.encryptToJson({
        'format': BackupService.format,
        'tables': <String, dynamic>{},
      }, password: password);

      await expectLater(
        encryption.decryptFromJson(encrypted, password: 'wrong password'),
        throwsFormatException,
      );

      final tampered = Map<String, dynamic>.from(jsonDecode(encrypted) as Map);
      final ciphertext = base64Url.decode(
        base64Url.normalize(tampered['ciphertext'] as String),
      );
      final changed = Uint8List.fromList(ciphertext)..[0] ^= 0x01;
      tampered['ciphertext'] = base64Url.encode(changed).replaceAll('=', '');
      await expectLater(
        encryption.decryptFromJson(jsonEncode(tampered), password: password),
        throwsFormatException,
      );
    });

    test('يرفض معاملات KDF المعدلة قبل محاولة فك التشفير', () async {
      final encrypted = await encryption.encryptToJson({
        'format': BackupService.format,
        'tables': <String, dynamic>{},
      }, password: password);
      final tampered = Map<String, dynamic>.from(jsonDecode(encrypted) as Map);
      (tampered['kdfParameters'] as Map)['memoryKiB'] = 1 << 30;

      await expectLater(
        encryption.decryptFromJson(jsonEncode(tampered), password: password),
        throwsFormatException,
      );
    });

    test('يفشل الاستيراد قبل أي كتابة عند فشل التحقق من التشفير', () async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      final customers = CustomersRepository(db);
      await customers.create(
        const PartyDraft(name: 'السجل الأصلي', phone: '0771234567'),
      );
      final backup = await BackupService(db).exportAll();
      final encrypted = await encryption.encryptToJson(
        backup,
        password: password,
      );

      await expectLater(
        encryption.decryptFromJson(encrypted, password: 'incorrect'),
        throwsFormatException,
      );

      final remaining = await customers.watchActive().first;
      expect(remaining, hasLength(1));
      expect(remaining.single.name, 'السجل الأصلي');
    });

    test('يرفض عبارة مرور تصدير قصيرة', () async {
      await expectLater(
        encryption.encryptToJson({
          'format': BackupService.format,
        }, password: 'short'),
        throwsArgumentError,
      );
    });
  });
}
