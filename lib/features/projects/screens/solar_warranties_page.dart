import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../data/app_database.dart';

/// متابعة بطاقات الكفالة والأرقام التسلسلية للإنفرتر والبطاريات والألواح.
class SolarWarrantiesPage extends StatelessWidget {
  const SolarWarrantiesPage({super.key, required this.database});

  final AppDatabase database;

  static const _uuid = Uuid();

  String _deviceLabel(String type) {
    switch (type) {
      case 'inverter':
        return 'إنفرتر';
      case 'battery':
        return 'بطارية';
      case 'panel':
        return 'ألواح شمسية';
      case 'breaker':
        return 'قاطع / حماية';
      default:
        return 'جهاز';
    }
  }

  Future<void> _addWarranty(BuildContext context) async {
    String deviceType = 'inverter';
    final brandCtrl = TextEditingController();
    final serialCtrl = TextEditingController();
    final monthsCtrl = TextEditingController(text: '24');
    final notesCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('تسجيل بطاقة كفالة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: deviceType,
                  decoration: const InputDecoration(
                    labelText: 'نوع الجهاز',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'inverter', child: Text('إنفرتر')),
                    DropdownMenuItem(value: 'battery', child: Text('بطارية')),
                    DropdownMenuItem(
                      value: 'panel',
                      child: Text('ألواح شمسية'),
                    ),
                    DropdownMenuItem(
                      value: 'breaker',
                      child: Text('قاطع / حماية'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => deviceType = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: brandCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'الماركة والموديل *',
                    hintText: 'مثال: Deye 5kW Hybrid',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: serialCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الرقم التسلسلي (S/N) *',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: monthsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'مدة الكفالة (بالأشهر)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظات',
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

    if (ok != true ||
        brandCtrl.text.trim().isEmpty ||
        serialCtrl.text.trim().isEmpty) {
      return;
    }

    final months = (int.tryParse(monthsCtrl.text.trim()) ?? 12).clamp(1, 240);
    final now = DateTime.now();
    final expires = DateTime(now.year, now.month + months, now.day);

    await database
        .into(database.equipmentWarranties)
        .insert(
          EquipmentWarrantiesCompanion.insert(
            id: _uuid.v4(),
            projectId: '',
            customerId: '',
            deviceType: deviceType,
            brandModel: brandCtrl.text.trim(),
            serialNumber: serialCtrl.text.trim(),
            installedAt: now.millisecondsSinceEpoch,
            warrantyMonths: months,
            expiresAt: expires.millisecondsSinceEpoch,
            notes: Value(notesCtrl.text.trim()),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final stream = database.select(database.equipmentWarranties).watch();

    return Scaffold(
      appBar: AppBar(title: const Text('بطاقات الكفالة والسيريال')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addWarranty(context),
        icon: const Icon(Icons.add),
        label: const Text('كفالة جديدة'),
      ),
      body: StreamBuilder<List<EquipmentWarranty>>(
        stream: stream,
        builder: (context, snapshot) {
          final items = snapshot.data ?? const <EquipmentWarranty>[];
          if (items.isEmpty) {
            return const Center(child: Text('لا توجد بطاقات كفالة مسجّلة بعد.'));
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final w = items[index];
              final expires = DateTime.fromMillisecondsSinceEpoch(
                w.expiresAt,
                isUtc: true,
              ).toLocal();
              final daysLeft = expires.difference(DateTime.now()).inDays;
              final statusText = daysLeft < 0
                  ? 'منتهية'
                  : daysLeft <= 30
                  ? 'تنتهي خلال $daysLeft يوم'
                  : 'سارية';
              final dateText =
                  '${expires.year}-${expires.month.toString().padLeft(2, '0')}-${expires.day.toString().padLeft(2, '0')}';

              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: Text('${_deviceLabel(w.deviceType)} • ${w.brandModel}'),
                  subtitle: Text('السيريال: ${w.serialNumber}\nتنتهي: $dateText'),
                  isThreeLine: true,
                  trailing: Chip(label: Text(statusText)),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
