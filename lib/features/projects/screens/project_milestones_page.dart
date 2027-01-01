import 'package:material_ui/material_ui.dart';
import '../../../core/currency/dual_currency_badge.dart';
import '../../../data/app_database.dart';

/// Displays installment milestones for a project (deposit, supply, handover).
class ProjectMilestonesPage extends StatelessWidget {
  const ProjectMilestonesPage({
    super.key,
    required this.database,
    required this.projectId,
    required this.rateLbpPerUsd,
  });

  final AppDatabase database;
  final String projectId;
  final int rateLbpPerUsd;

  @override
  Widget build(BuildContext context) {
    final stream = (database.select(database.projectMilestones)
          ..where((t) => t.projectId.equals(projectId)))
        .watch();

    return Scaffold(
      appBar: AppBar(title: const Text('مراحل دفع المشروع')),
      body: StreamBuilder<List<ProjectMilestone>>(
        stream: stream,
        builder: (context, snapshot) {
          final items = snapshot.data ?? const <ProjectMilestone>[];
          if (items.isEmpty) {
            return const Center(
              child: Text('لم تُضف مراحل دفع لهذا المشروع بعد.'),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final m = items[index];
              final isPaid = m.status == 'paid';
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  leading: Icon(
                    isPaid
                        ? Icons.check_circle_outline
                        : Icons.schedule_outlined,
                  ),
                  title: Text(m.title),
                  subtitle: DualCurrencyBadge(
                    usdCents: m.amountCents,
                    rateLbpPerUsd: rateLbpPerUsd,
                    compact: true,
                  ),
                  trailing: Chip(label: Text(isPaid ? 'مدفوع' : 'بانتظار الدفع')),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
