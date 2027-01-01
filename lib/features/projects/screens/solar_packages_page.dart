import 'package:material_ui/material_ui.dart';
import '../../../core/currency/currency_service.dart';
import '../../../core/currency/dual_currency_badge.dart';
import '../../../data/app_database.dart';

/// Ready-made solar/electrical package list screen backed by SolarPackages.
class SolarPackagesPage extends StatelessWidget {
  const SolarPackagesPage({
    super.key,
    required this.database,
    required this.rateLbpPerUsd,
  });

  final AppDatabase database;
  final int rateLbpPerUsd;

  @override
  Widget build(BuildContext context) {
    final stream = (database.select(database.solarPackages)
          ..where((t) => t.isArchived.equals(false)))
        .watch();

    return Scaffold(
      appBar: AppBar(title: const Text('الباقات الجاهزة')),
      body: StreamBuilder<List<SolarPackage>>(
        stream: stream,
        builder: (context, snapshot) {
          final items = snapshot.data ?? const <SolarPackage>[];
          if (items.isEmpty) {
            return const Center(
              child: Text('لا توجد باقات جاهزة بعد.'),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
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
                  trailing: Text(
                    CurrencyService.formatUsd(pkg.defaultLaborCents),
                    style: const TextStyle(fontWeight: FontWeight.bold),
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
