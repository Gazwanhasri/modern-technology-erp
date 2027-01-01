import 'package:material_ui/material_ui.dart';
import '../../../core/currency/dual_currency_badge.dart';
import '../../../data/app_database.dart';

/// Displays solar/electrical project quotations with dual USD/LBP totals.
class ProjectQuotesPage extends StatelessWidget {
  const ProjectQuotesPage({
    super.key,
    required this.database,
    required this.rateLbpPerUsd,
  });

  final AppDatabase database;
  final int rateLbpPerUsd;

  @override
  Widget build(BuildContext context) {
    final stream = database.select(database.projectQuotes).watch();

    return Scaffold(
      appBar: AppBar(title: const Text('عروض أسعار المشاريع')),
      body: StreamBuilder<List<ProjectQuote>>(
        stream: stream,
        builder: (context, snapshot) {
          final items = snapshot.data ?? const <ProjectQuote>[];
          if (items.isEmpty) {
            return const Center(
              child: Text('لا توجد عروض أسعار بعد.'),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final q = items[index];
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  leading: const Icon(Icons.request_quote_outlined),
                  title: Text('${q.quoteNumber} • ${q.title}'),
                  subtitle: DualCurrencyBadge(
                    usdCents: q.totalCents,
                    rateLbpPerUsd: rateLbpPerUsd,
                    compact: true,
                  ),
                  trailing: Chip(label: Text(q.status)),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
