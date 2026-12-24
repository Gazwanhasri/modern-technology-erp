import 'package:modern_tech_erp_api/database.dart';
import 'package:test/test.dart';

void main() {
  late ApiDatabase db;

  setUp(() async {
    db = ApiDatabase.inMemory();
    await db.syncRevision(); // يهيئ schema ومحفزات revision.
  });

  tearDown(() async => db.close());

  test('كل جدول متتبع يزيد revision عند INSERT/UPDATE/DELETE فقط', () async {
    final requiredColumns = <String, Map<String, Object?>>{
      'customers': {'name': 'عميل', 'created_at': 0, 'updated_at': 0},
      'suppliers': {'name': 'مورد', 'created_at': 0, 'updated_at': 0},
      'products': {'name': 'صنف', 'created_at': 0, 'updated_at': 0},
      'invoices': {
        'number': 'INV-REV',
        'kind': 'sale',
        'party_id': 'party',
        'party_name': 'طرف',
        'issued_at': 0,
        'created_at': 0,
        'updated_at': 0,
      },
      'invoice_items': {
        'invoice_id': 'invoice',
        'name': 'بند',
        'quantity_milli': 1000,
        'unit_price_minor': 10,
        'line_total_minor': 10,
      },
      'stock_movements': {
        'product_id': 'product',
        'delta_milli': 1,
        'reason': 'test',
        'created_at': 0,
      },
      'accounts': {
        'code': 'TEST',
        'name': 'حساب اختبار',
        'type': 'asset',
        'created_at': 0,
      },
      'journal_entries': {
        'kind': 'test',
        'reference': 'REF-REV',
        'occurred_at': 0,
        'created_at': 0,
      },
      'journal_lines': {'entry_id': 'entry', 'account_id': 'account'},
      'cash_movements': {
        'direction': 'in',
        'amount_minor': 1,
        'occurred_at': 0,
        'created_at': 0,
      },
      'projects': {'name': 'مشروع', 'created_at': 0, 'updated_at': 0},
      'project_tasks': {
        'project_id': 'project',
        'title': 'مهمة',
        'created_at': 0,
        'updated_at': 0,
      },
      'project_expenses': {
        'project_id': 'project',
        'title': 'مصروف',
        'amount_minor': 1,
        'occurred_at': 0,
        'created_at': 0,
      },
      'project_invoices': {
        'project_id': 'project',
        'invoice_id': 'invoice',
        'created_at': 0,
      },
      'maintenance_orders': {
        'number': 'MNT-REV',
        'device': 'جهاز',
        'received_at': 0,
        'created_at': 0,
        'updated_at': 0,
      },
      'maintenance_parts': {
        'order_id': 'order',
        'name': 'قطعة',
        'quantity_milli': 1,
        'unit_price_minor': 1,
        'line_total_minor': 1,
        'created_at': 0,
      },
      'message_templates': {
        'name': 'قالب',
        'body': 'نص',
        'created_at': 0,
        'updated_at': 0,
      },
      'message_log': {
        'recipient_phone': '0000000000',
        'body': 'رسالة اختبار',
        'sent_at': 0,
        'created_at': 0,
      },
    };

    expect(requiredColumns, hasLength(18));
    for (final entry in requiredColumns.entries) {
      final table = entry.key;
      final id = 'revision-$table';
      final updatedId = '$id-updated';
      final columns = ['id', ...entry.value.keys];
      final values = [id, ...entry.value.values];
      final placeholders = List.filled(columns.length, '?').join(', ');
      final columnSql = columns.map((column) => '"$column"').join(', ');
      final baseline = await db.syncRevision();

      await db.customStatement(
        'INSERT INTO "$table" ($columnSql) VALUES ($placeholders)',
        values,
      );
      expect(await db.syncRevision(), baseline + 1, reason: '$table INSERT');

      await db.customStatement('UPDATE "$table" SET id = ? WHERE id = ?', [
        updatedId,
        id,
      ]);
      expect(await db.syncRevision(), baseline + 2, reason: '$table UPDATE');

      await db.customStatement('UPDATE "$table" SET id = ? WHERE id = ?', [
        updatedId,
        updatedId,
      ]);
      expect(
        await db.syncRevision(),
        baseline + 2,
        reason: '$table no-op UPDATE must not increment',
      );

      await db.customStatement('DELETE FROM "$table" WHERE id = ?', [
        updatedId,
      ]);
      expect(await db.syncRevision(), baseline + 3, reason: '$table DELETE');
    }
  });
}
