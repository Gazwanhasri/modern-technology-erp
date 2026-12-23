import 'dart:convert';

import 'app_database.dart';

/// خدمة النسخ الاحتياطي المحلي (المرحلة 8): تصدير كامل لقاعدة
/// البيانات إلى JSON واحد آمن للفحص، واستيراد يتحقق من البنية
/// والمبالغ قبل أي كتابة. الاستيراد يدمج بالمعرفات (UUID) ولا يحذف
/// سجلات غائبة من النسخة، حتى لا يمحو بيانات أحدث من النسخة.
///
/// ملاحظة الأمان: ملف النسخة نصي مقروء؛ احفظه في مكان آمن ولا
/// تشاركه علنًا لأنه يحتوي بيانات العملاء والمبالغ.
class BackupService {
  BackupService(this._db);

  final AppDatabase _db;

  static const format = 'modern-tech-erp-backup';
  static const formatVersion = 1;

  /// أسماء الجداول المصدَّرة بالترتيب الآمن للاستيراد (الأب أولًا).
  static const tableNames = <String>[
    'customers',
    'suppliers',
    'products',
    'accounts',
    'invoices',
    'invoice_items',
    'stock_movements',
    'journal_entries',
    'journal_lines',
    'cash_movements',
    'projects',
    'project_tasks',
    'project_expenses',
    'project_invoices',
    'maintenance_orders',
    'maintenance_parts',
    'message_templates',
    'message_log',
  ];

  /// تصدير كل الجداول إلى خريطة JSON جاهزة للترميز أو الإرسال.
  Future<Map<String, dynamic>> exportAll() async {
    final tables = <String, dynamic>{};
    for (final name in tableNames) {
      final rows = await _db.customSelect('SELECT * FROM $name').get();
      tables[name] = [
        for (final row in rows)
          row.data.map((k, v) => MapEntry(k, _jsonValue(v))),
      ];
    }
    return {
      'format': format,
      'formatVersion': formatVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'tables': tables,
    };
  }

  /// ترميز النسخة كنص JSON منسق.
  Future<String> exportToJson() async => jsonEncode(await exportAll());

  /// فحص نسخة قبل استيرادها: يتحقق من الصيغة والإصدار والجداول
  /// والمبالغ السالبة في الحقول المعروفة. يُعيد قائمة أخطاء فارغة
  /// عند السلامة.
  List<String> validateBackup(Map<String, dynamic> backup) {
    final errors = <String>[];
    if (backup['format'] != format) {
      errors.add('صيغة النسخة غير معروفة');
      return errors;
    }
    if (backup['formatVersion'] != formatVersion) {
      errors.add('إصدار النسخة غير مدعوم');
      return errors;
    }
    final tables = backup['tables'];
    if (tables is! Map) {
      errors.add('قسم الجداول مفقود');
      return errors;
    }
    for (final name in tableNames) {
      final rows = tables[name];
      if (rows == null) {
        errors.add('جدول مفقود: $name');
        continue;
      }
      if (rows is! List) {
        errors.add('جدول غير صالح: $name');
        continue;
      }
      for (final row in rows) {
        if (row is! Map) {
          errors.add('صف غير صالح في $name');
          continue;
        }
        if (row['id'] == null) {
          errors.add('صف بلا معرف في $name');
        }
        row.forEach((key, value) {
          if (key.toString().endsWith('Minor') && value is num && value < 0) {
            // الأرصدة الافتتاحية ودفعات العملاء قد تكون سالبة قصدًا
            // في جداول الأطراف فقط؛ بقية المبالغ يجب ألا تسالب.
            final allowed = name == 'customers' || name == 'suppliers';
            if (!allowed && key != 'openingBalanceMinor') {
              errors.add('مبلغ سالب في $name.$key');
            }
          }
        });
      }
    }
    return errors;
  }

  /// استيراد نسخة بعد التحقق: يدمج الصفوف بالمعرف داخل معاملة
  /// واحدة (إدراج جديد أو تحديث موجود) دون حذف أي سجل.
  Future<int> importBackup(Map<String, dynamic> backup) async {
    final errors = validateBackup(backup);
    if (errors.isNotEmpty) {
      throw ArgumentError('نسخة غير صالحة: ${errors.join('، ')}');
    }
    final tables = backup['tables'] as Map;
    var imported = 0;
    await _db.transaction(() async {
      for (final name in tableNames) {
        final rows = tables[name] as List;
        for (final raw in rows) {
          final row = (raw as Map).map((k, v) => MapEntry(k.toString(), v));
          final columns = row.keys.toList();
          final placeholders = columns.map((_) => '?').join(', ');
          final values = columns.map((c) => row[c]).toList();
          await _db.customStatement(
            'INSERT INTO $name (${columns.join(', ')}) '
            'VALUES ($placeholders) '
            'ON CONFLICT(id) DO UPDATE SET '
            '${columns.where((c) => c != 'id').map((c) => '$c=excluded.$c').join(', ')}',
            values,
          );
          imported++;
        }
      }
    });
    return imported;
  }

  dynamic _jsonValue(dynamic value) {
    if (value is int || value is String || value == null) return value;
    if (value is double) return value;
    if (value is bool) return value ? 1 : 0;
    return value.toString();
  }
}
