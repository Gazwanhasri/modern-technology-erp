import 'package:material_ui/material_ui.dart';

import '../../core/currency/currency_service.dart';
import '../../core/date_format.dart';
import '../../core/money.dart';
import '../../data/app_database.dart';
import '../../data/invoices_repository.dart';
import '../../data/operations_repository.dart';
import '../../data/operations_tables.dart';
import '../../shared/load_error.dart';
import 'project_labels.dart';
import 'screens/project_milestones_page.dart';

/// تفاصيل مشروع: حالة، تقدم، بنود، مصروفات، فواتير مرتبطة، ملخص مالي.
class ProjectDetailsSheet extends StatelessWidget {
  const ProjectDetailsSheet({
    super.key,
    required this.projects,
    required this.invoices,
    required this.projectId,
    required this.onEdit,
    this.database,
  });

  final ProjectsRepository projects;
  final InvoicesRepository invoices;
  final String projectId;
  final VoidCallback onEdit;
  final AppDatabase? database;

  Future<void> _openMilestones(BuildContext context) async {
    final db = database;
    if (db == null) return;
    final rate = await CurrencyService.loadRate();
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProjectMilestonesPage(
          database: db,
          projectId: projectId,
          rateLbpPerUsd: rate,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.9,
      child: FutureBuilder<ProjectSummary>(
        future: projects.summary(projectId),
        builder: (context, snapshot) {
          if (snapshot.hasError) return const LoadError();
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final s = snapshot.data!;
          final p = s.project;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    if (database != null)
                      IconButton(
                        tooltip: 'مراحل الدفع',
                        icon: const Icon(Icons.payments_outlined),
                        onPressed: () => _openMilestones(context),
                      ),
                    IconButton(
                      tooltip: 'تحرير',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: onEdit,
                    ),
                  ],
                ),
                Text(
                  '${projectStatusLabel(p.status)}'
                  '${p.customerName != null ? ' · ${p.customerName}' : ''}'
                  '${p.location != null ? ' · ${p.location}' : ''}',
                ),
                if (p.description != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(p.description!),
                  ),
                const SizedBox(height: 12),
                _statusActions(context, p),
                const SizedBox(height: 16),
                _financeCard(context, s),
                const SizedBox(height: 16),
                _tasksSection(context),
                const SizedBox(height: 16),
                _expensesSection(context),
                const SizedBox(height: 16),
                _invoicesSection(context),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _statusActions(BuildContext context, Project p) {
    final current = ProjectStatus.values.byName(p.status);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final st in ProjectStatus.values)
          ChoiceChip(
            label: Text(projectStatusLabel(st.name)),
            selected: current == st,
            onSelected: (_) async {
              try {
                await projects.setStatus(p.id, st);
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('$e')));
                }
              }
            },
          ),
      ],
    );
  }

  Widget _financeCard(BuildContext context, ProjectSummary s) {
    final p = s.project;
    Widget row(String label, String value, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
          ),
          Text(
            value,
            style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
          ),
        ],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'الملخص المالي',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (p.budgetMinor > 0)
              row('الميزانية المعتمدة', formatMoney(p.budgetMinor)),
            row('مشتريات مرتبطة', formatMoney(s.purchaseInvoicesMinor)),
            row('مصروفات مباشرة', formatMoney(s.directExpensesMinor)),
            row('إجمالي التكلفة', formatMoney(s.totalCostMinor), bold: true),
            row('مبيعات مرتبطة', formatMoney(s.saleInvoicesMinor)),
            row('المحصّل من المبيعات', formatMoney(s.salePaidMinor)),
            row('الهامش التقريبي', formatMoney(s.marginMinor), bold: true),
            row(
              'تقدم البنود',
              '${s.progressPercent}% (${s.tasksDone}/${s.tasksTotal})',
            ),
            if (s.isOverBudget)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'تنبيه: التكلفة تجاوزت الميزانية المعتمدة',
                  style: TextStyle(color: Colors.red),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tasksSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'بنود التنفيذ',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('بند'),
              onPressed: () => _addTask(context),
            ),
          ],
        ),
        StreamBuilder<List<ProjectTask>>(
          stream: projects.watchTasks(projectId),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <ProjectTask>[];
            if (rows.isEmpty) {
              return const Text('لا توجد بنود بعد. أضف أول بند متابعة.');
            }
            return Column(
              children: [
                for (final t in rows)
                  CheckboxListTile(
                    dense: true,
                    title: Text(t.title),
                    subtitle: t.dueAt == null
                        ? null
                        : Text('الاستحقاق ${fmtDate(t.dueAt!)}'),
                    value: t.isDone,
                    onChanged: (val) =>
                        projects.setTaskDone(t.id, val ?? false),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _addTask(BuildContext context) async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('بند تنفيذ جديد'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'عنوان البند *',
            border: OutlineInputBorder(),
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
    if (ok != true || controller.text.trim().isEmpty) return;
    await projects.addTask(projectId: projectId, title: controller.text);
    if (context.mounted) Navigator.pop(context);
  }

  Widget _expensesSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'المصروفات المباشرة',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('مصروف'),
              onPressed: () => _addExpense(context),
            ),
          ],
        ),
        StreamBuilder<List<ProjectExpense>>(
          stream: projects.watchExpenses(projectId),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <ProjectExpense>[];
            if (rows.isEmpty) {
              return const Text('لا توجد مصروفات مباشرة بعد.');
            }
            return Column(
              children: [
                for (final e in rows)
                  ListTile(
                    dense: true,
                    title: Text(e.title),
                    subtitle: Text(
                      '${e.category} · ${fmtDate(e.occurredAt)}'
                      '${e.invoiceId != null ? ' · مرتبط بفاتورة' : ''}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(formatMoney(e.amountMinor)),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'حذف المصروف',
                          onPressed: () async {
                            await projects.removeExpense(e.id);
                            if (context.mounted) Navigator.pop(context);
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _addExpense(BuildContext context) async {
    final title = TextEditingController();
    final amount = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مصروف مباشر جديد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: title,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'العنوان *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'المبلغ *',
                border: OutlineInputBorder(),
              ),
            ),
          ],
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
    final value = parseMoney(amount.text);
    if (ok != true ||
        title.text.trim().isEmpty ||
        value == null ||
        value <= 0) {
      return;
    }
    await projects.addExpense(
      projectId: projectId,
      title: title.text,
      amountMinor: value,
    );
    if (context.mounted) Navigator.pop(context);
  }

  Widget _invoicesSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'الفواتير المرتبطة',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.link),
              label: const Text('ربط فاتورة'),
              onPressed: () => _linkInvoice(context),
            ),
          ],
        ),
        StreamBuilder<List<Invoice>>(
          stream: projects.watchLinkedInvoices(projectId),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <Invoice>[];
            if (rows.isEmpty) {
              return const Text(
                'لا توجد فواتير مرتبطة. اربط فاتورة بيع أو شراء لاحتسابها في الملخص.',
              );
            }
            return Column(
              children: [
                for (final inv in rows)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      inv.kind == 'sale'
                          ? Icons.sell_outlined
                          : Icons.shopping_cart_outlined,
                    ),
                    title: Text('${inv.number} · ${inv.partyName}'),
                    subtitle: Text(
                      'الإجمالي ${formatMoney(inv.totalMinor)}'
                      '${inv.cancelledAt != null ? ' · ملغاة (لا تُحتسب)' : ''}',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.link_off),
                      tooltip: 'فك الربط',
                      onPressed: () async {
                        await projects.unlinkInvoice(projectId, inv.id);
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _linkInvoice(BuildContext context) async {
    final all = await invoices.watchAll().first;
    if (!context.mounted) return;
    final available = all.where((i) => i.cancelledAt == null).toList();
    if (available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد فواتير متاحة للربط')),
      );
      return;
    }
    final picked = await showModalBottomSheet<Invoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ListView(
        shrinkWrap: true,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'اختر فاتورة للربط بالمشروع',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          for (final inv in available)
            ListTile(
              leading: Icon(
                inv.kind == 'sale'
                    ? Icons.sell_outlined
                    : Icons.shopping_cart_outlined,
              ),
              title: Text('${inv.number} · ${inv.partyName}'),
              subtitle: Text(
                '${inv.kind == 'sale' ? 'مبيعات' : 'مشتريات'} · ${formatMoney(inv.totalMinor)}',
              ),
              onTap: () => Navigator.pop(context, inv),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await projects.linkInvoice(projectId, picked.id);
    if (context.mounted) Navigator.pop(context);
  }
}
