import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/currency/dual_currency_badge.dart';
import '../../../core/money.dart';
import '../../../data/app_database.dart';

/// مراحل دفع المشروع (عربون، توريد، تسليم).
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

  static const _uuid = Uuid();

  Future<void> _addMilestone(BuildContext context, int nextOrder) async {
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة مرحلة دفع'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'اسم المرحلة *',
                  hintText: 'مثال: دفعة أولى / توريد الألواح',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'المبلغ (USD) *',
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
            child: const Text('إضافة'),
          ),
        ],
      ),
    );

    if (ok != true || titleCtrl.text.trim().isEmpty) return;
    final amountCents = parseMoney(amountCtrl.text) ?? 0;
    if (amountCents <= 0) return;

    await database
        .into(database.projectMilestones)
        .insert(
          ProjectMilestonesCompanion.insert(
            id: _uuid.v4(),
            projectId: projectId,
            title: titleCtrl.text.trim(),
            sequenceOrder: nextOrder,
            amountCents: amountCents,
            notes: Value(notesCtrl.text.trim()),
          ),
        );
  }

  Future<void> _togglePaid(ProjectMilestone m) async {
    final markPaid = m.status != 'paid';
    await (database.update(database.projectMilestones)
          ..where((t) => t.id.equals(m.id)))
        .write(
          ProjectMilestonesCompanion(
            status: Value(markPaid ? 'paid' : 'pending'),
            paidAt: Value(
              markPaid ? DateTime.now().millisecondsSinceEpoch : null,
            ),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final stream = (database.select(database.projectMilestones)
          ..where((t) => t.projectId.equals(projectId)))
        .watch();

    return StreamBuilder<List<ProjectMilestone>>(
      stream: stream,
      builder: (context, snapshot) {
        final items = snapshot.data ?? const <ProjectMilestone>[];
        return Scaffold(
          appBar: AppBar(title: const Text('مراحل دفع المشروع')),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _addMilestone(context, items.length + 1),
            icon: const Icon(Icons.add),
            label: const Text('مرحلة جديدة'),
          ),
          body: items.isEmpty
              ? const Center(child: Text('لم تُضف مراحل دفع لهذا المشروع بعد.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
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
                        trailing: ActionChip(
                          label: Text(isPaid ? 'مدفوع' : 'بانتظار الدفع'),
                          onPressed: () => _togglePaid(m),
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}
