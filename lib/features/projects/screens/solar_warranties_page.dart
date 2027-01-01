import 'package:material_ui/material_ui.dart';
import '../../../data/app_database.dart';

/// Tracks inverter, battery, and panel serial numbers and warranty expiration.
class SolarWarrantiesPage extends StatelessWidget {
  const SolarWarrantiesPage({super.key, required this.database});

  final AppDatabase database;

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

  @override
  Widget build(BuildContext context) {
    final stream = database.select(database.equipmentWarranties).watch();

    return Scaffold(
      appBar: AppBar(title: const Text('بطاقات الكفالة والسيريال')),
      body: StreamBuilder<List<EquipmentWarranty>>(
        stream: stream,
        builder: (context, snapshot) {
          final items = snapshot.data ?? const <EquipmentWarranty>[];
          if (items.isEmpty) {
            return const Center(
              child: Text('لا توجد بطاقات كفالة مسجّلة بعد.'),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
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
