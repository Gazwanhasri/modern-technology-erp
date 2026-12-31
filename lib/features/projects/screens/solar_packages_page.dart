import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/currency/currency_service.dart';
import '../../../core/currency/dual_currency_badge.dart';
import '../../../core/money.dart';
import '../../../data/app_database.dart';

/// شاشة الباقات الجاهزة لأنظمة الطاقة الشمسية والكهرباء.
class SolarPackagesPage extends StatelessWidget {
  const SolarPackagesPage({
    super.key,
    required this.database,
    required this.rateLbpPerUsd,
  });

  final AppDatabase database;
  final int rateLbpPerUsd;

  static const _uuid = Uuid();

  Future<void> _addPackage(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final laborCtrl = TextEditingController(text: '0');
    String category = 'solar';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('إضافة باقة جاهزة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'اسم الباقة *',
                    hintText: 'مثال: باقة 5kW هجينة',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(
                    labelText: 'التصنيف',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'solar', child: Text('طاقة شمسية')),
                    DropdownMenuItem(
                      value: 'electrical',
                      child: Text('كهرباء منزلية'),
                    ),
                    DropdownMenuItem(
                      value: 'backup',
                      child: Text('نظام بطاريات / احتياط'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => category = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: laborCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'تكلفة التركيب الافتراضية (USD)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'الوصف ومكونات الباقة',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    final laborCents = parseMoney(laborCtrl.text) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    await database
        .into(database.solarPackages)
        .insert(
          SolarPackagesCompanion.insert(
            id: _uuid.v4(),
            name: nameCtrl.text.trim(),
            category: Value(category),
            description: Value(descCtrl.text.trim()),
            defaultLaborCents: Value(laborCents < 0 ? 0 : laborCents),
            updatedAt: now,
          ),
        );
  }

  Future<void> _archivePackage(SolarPackage pkg) async {
    await (database.update(database.solarPackages)
          ..where((t) => t.id.equals(pkg.id)))
        .write(
          SolarPackagesCompanion(
            isArchived: const Value(true),
            updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final stream = (database.select(database.solarPackages)
          ..where((t) => t.isArchived.equals(false)))
        .watch();

    return Scaffold(
      appBar: AppBar(title: const Text('الباقات الجاهزة')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addPackage(context),
        icon: const Icon(Icons.add),
        label: const Text('باقة جديدة'),
      ),
      body: StreamBuilder<List<SolarPackage>>(
        stream: stream,
        builder: (context, snapshot) {
          final items = snapshot.data ?? const <SolarPackage>[];
          if (items.isEmpty) {
            return const Center(child: Text('لا توجد باقات جاهزة بعد.'));
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final pkg = items[index];
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  leading: const Icon(Icons.solar_power_outlined),
                  title: Text(pkg.name),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (pkg.description.isNotEmpty) Text(pkg.description),
                      const SizedBox(height: 4),
                      DualCurrencyBadge(
                        usdCents: pkg.defaultLaborCents,
                        rateLbpPerUsd: rateLbpPerUsd,
                        compact: true,
                      ),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        CurrencyService.formatUsd(pkg.defaultLaborCents),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      IconButton(
                        tooltip: 'أرشفة الباقة',
                        icon: const Icon(Icons.archive_outlined),
                        onPressed: () => _archivePackage(pkg),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
