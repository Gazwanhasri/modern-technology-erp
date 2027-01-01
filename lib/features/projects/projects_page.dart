import 'package:material_ui/material_ui.dart';

import '../../core/currency/currency_service.dart';
import '../../core/date_format.dart';
import '../../core/money.dart';
import '../../data/app_database.dart';
import '../../data/invoices_repository.dart';
import '../../data/operations_repository.dart';
import '../../data/parties_repository.dart';
import '../../shared/entity_list.dart';
import 'project_details_sheet.dart';
import 'project_form_sheet.dart';
import 'project_labels.dart';
import 'screens/project_quotes_page.dart';
import 'screens/solar_packages_page.dart';
import 'screens/solar_warranties_page.dart';

export '../../core/date_format.dart' show fmtDate;
export 'project_details_sheet.dart';
export 'project_form_sheet.dart';
export 'project_labels.dart';

/// صفحة المشاريع: قائمة، نموذج، تفاصيل (بنود تقدم، مصروفات، فواتير مرتبطة).
class ProjectsPage extends StatelessWidget {
  const ProjectsPage({
    super.key,
    required this.projects,
    required this.customers,
    required this.invoices,
    this.database,
  });

  final ProjectsRepository projects;
  final CustomersRepository customers;
  final InvoicesRepository invoices;
  final AppDatabase? database;

  Future<void> _showForm(BuildContext context, {Project? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ProjectFormSheet(
        title: existing == null ? 'مشروع جديد' : 'تحرير مشروع',
        customers: customers,
        initial: existing,
        onSave: (draft) async {
          if (existing == null) {
            await projects.create(draft);
          } else {
            await projects.update(existing.id, draft);
          }
        },
      ),
    );
  }

  Future<void> _showDetails(BuildContext context, Project project) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ProjectDetailsSheet(
        projects: projects,
        invoices: invoices,
        projectId: project.id,
        onEdit: () => _showForm(context, existing: project),
        database: database,
      ),
    );
  }

  Future<void> _openSolarTool(BuildContext context, String action) async {
    final db = database;
    if (db == null) return;
    final rate = await CurrencyService.loadRate();
    if (!context.mounted) return;
    final Widget page = switch (action) {
      'packages' => SolarPackagesPage(database: db, rateLbpPerUsd: rate),
      'quotes' => ProjectQuotesPage(database: db, rateLbpPerUsd: rate),
      _ => SolarWarrantiesPage(database: db),
    };
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<void> _confirmArchive(BuildContext context, Project p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('أرشفة ${p.name}؟'),
        content: const Text(
          'سيُخفى المشروع من القائمة الرئيسية ويمكن استعادته من الأرشيف. '
          'لا يُحذف أي سجل فعليًا.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('أرشفة'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await projects.archive(p.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return EntityListScaffold(
      title: 'المشاريع',
      icon: Icons.solar_power_outlined,
      searchHint: 'بحث باسم المشروع أو العميل…',
      emptyMessage: 'أضف أول مشروع لمتابعة التنفيذ والتكاليف.',
      onAdd: () => _showForm(context),
      trailingActions: [
        if (database != null)
          PopupMenuButton<String>(
            tooltip: 'أدوات الطاقة الشمسية',
            icon: const Icon(Icons.wb_sunny_outlined),
            onSelected: (value) => _openSolarTool(context, value),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'packages',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.solar_power_outlined),
                  title: Text('الباقات الجاهزة'),
                ),
              ),
              PopupMenuItem(
                value: 'quotes',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.request_quote_outlined),
                  title: Text('عروض الأسعار'),
                ),
              ),
              PopupMenuItem(
                value: 'warranties',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.verified_user_outlined),
                  title: Text('بطاقات الكفالة'),
                ),
              ),
            ],
          ),
        IconButton(
          tooltip: 'الأرشيف',
          icon: const Icon(Icons.archive_outlined),
          onPressed: () => _showArchived(context),
        ),
      ],
      body: (query) => EntityStreamList<Project>(
        stream: projects.watchActive(),
        query: query,
        emptyTitle: 'لا توجد مشاريع بعد',
        emptyMessage: 'أضف أول مشروع لمتابعة التنفيذ والتكاليف.',
        itemIcon: Icons.solar_power_outlined,
        itemTitle: (p) => p.name,
        itemSubtitle: (p) {
          final parts = <String>[projectStatusLabel(p.status)];
          if (p.customerName != null) parts.add(p.customerName!);
          if (p.budgetMinor > 0) {
            parts.add('الميزانية ${formatMoney(p.budgetMinor)}');
          }
          if (p.dueAt != null) parts.add('الاستحقاق ${fmtDate(p.dueAt!)}');
          return parts.join(' · ');
        },
        onTap: (p) => _showDetails(context, p),
        trailingIcon: Icons.archive_outlined,
        onTrailing: (p) => _confirmArchive(context, p),
      ),
    );
  }

  Future<void> _showArchived(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'المشاريع المؤرشفة',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: EntityStreamList<Project>(
                stream: projects.watchArchived(),
                emptyTitle: 'الأرشيف فارغ',
                emptyMessage: 'لا توجد مشاريع مؤرشفة.',
                itemTitle: (p) => p.name,
                itemSubtitle: (p) => projectStatusLabel(p.status),
                onTap: (p) async {
                  await projects.restore(p.id);
                  if (context.mounted) Navigator.pop(context);
                },
                trailingIcon: Icons.restore_outlined,
                onTrailing: (p) => projects.restore(p.id),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
