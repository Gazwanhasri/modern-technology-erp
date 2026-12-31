import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/currency/dual_currency_badge.dart';
import '../../../core/money.dart';
import '../../../data/app_database.dart';

/// عروض أسعار مشاريع الطاقة الشمسية والكهرباء مع عرض الدولار والليرة.
class ProjectQuotesPage extends StatelessWidget {
  const ProjectQuotesPage({
    super.key,
    required this.database,
    required this.rateLbpPerUsd,
  });

  final AppDatabase database;
  final int rateLbpPerUsd;

  static const _uuid = Uuid();

  String _statusLabel(String status) => switch (status) {
    'sent' => 'مرسل',
    'approved' => 'معتمد',
    'rejected' => 'مرفوض',
    _ => 'مسودة',
  };

  Future<void> _addQuote(BuildContext context) async {
    final titleCtrl = TextEditingController();
    final customerCtrl = TextEditingController();
    final subtotalCtrl = TextEditingController();
    final discountCtrl = TextEditingController(text: '0');
    final notesCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('عرض سعر جديد'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'عنوان العرض *',
                  hintText: 'مثال: منظومة شمسية 10 أمبير',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: customerCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم العميل / المرجع',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: subtotalCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'المبلغ الإجمالي (USD) *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: discountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'الخصم (USD)',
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
            child: const Text('حفظ العرض'),
          ),
        ],
      ),
    );

    if (ok != true || titleCtrl.text.trim().isEmpty) return;
    final subtotal = parseMoney(subtotalCtrl.text) ?? 0;
    if (subtotal <= 0) return;
    final discount = (parseMoney(discountCtrl.text) ?? 0).clamp(0, subtotal);
    final total = subtotal - discount;
    final now = DateTime.now().millisecondsSinceEpoch;
    final numSuffix = (now % 100000).toString().padLeft(5, '0');

    await database
        .into(database.projectQuotes)
        .insert(
          ProjectQuotesCompanion.insert(
            id: _uuid.v4(),
            quoteNumber: 'QT-$numSuffix',
            customerId: customerCtrl.text.trim().isEmpty
                ? 'عام'
                : customerCtrl.text.trim(),
            title: titleCtrl.text.trim(),
            subtotalCents: subtotal,
            discountCents: Value(discount),
            totalCents: total,
            notes: Value(notesCtrl.text.trim()),
            createdAt: now,
            updatedAt: now,
          ),
        );
  }

  Future<void> _setStatus(ProjectQuote q, String status) async {
    await (database.update(database.projectQuotes)
          ..where((t) => t.id.equals(q.id)))
        .write(
          ProjectQuotesCompanion(
            status: Value(status),
            updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final stream = database.select(database.projectQuotes).watch();

    return Scaffold(
      appBar: AppBar(title: const Text('عروض أسعار المشاريع')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addQuote(context),
        icon: const Icon(Icons.add),
        label: const Text('عرض سعر'),
      ),
      body: StreamBuilder<List<ProjectQuote>>(
        stream: stream,
        builder: (context, snapshot) {
          final items = snapshot.data ?? const <ProjectQuote>[];
          if (items.isEmpty) {
            return const Center(child: Text('لا توجد عروض أسعار بعد.'));
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final q = items[index];
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  leading: const Icon(Icons.request_quote_outlined),
                  title: Text('${q.quoteNumber} • ${q.title}'),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (q.customerId.isNotEmpty)
                        Text('العميل: ${q.customerId}'),
                      const SizedBox(height: 4),
                      DualCurrencyBadge(
                        usdCents: q.totalCents,
                        rateLbpPerUsd: rateLbpPerUsd,
                        compact: true,
                      ),
                    ],
                  ),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'تغيير الحالة',
                    onSelected: (st) => _setStatus(q, st),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'draft', child: Text('مسودة')),
                      PopupMenuItem(value: 'sent', child: Text('مرسل')),
                      PopupMenuItem(value: 'approved', child: Text('معتمد')),
                      PopupMenuItem(value: 'rejected', child: Text('مرفوض')),
                    ],
                    child: Chip(label: Text(_statusLabel(q.status))),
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
