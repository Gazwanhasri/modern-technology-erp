import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/validators.dart' as v;
import '../../data/app_database.dart';
import '../../data/invoice_tables.dart';
import '../../data/invoices_repository.dart';
import '../../data/messaging_repository.dart';
import '../../data/operations_repository.dart';
import '../../data/operations_tables.dart';
import '../../data/parties_repository.dart';
import '../../data/products_repository.dart';
import '../../shared/load_error.dart';
import '../../whatsapp/launcher.dart';
import 'maintenance_labels.dart';

/// تفاصيل طلب صيانة: حالة، تشخيص، قطع، عمالة، فاتورة مرتبطة.
class MaintenanceDetailsSheet extends StatelessWidget {
  const MaintenanceDetailsSheet({
    super.key,
    required this.maintenance,
    required this.products,
    required this.invoices,
    required this.customers,
    required this.messaging,
    required this.orderId,
  });

  final MaintenanceRepository maintenance;
  final ProductsRepository products;
  final InvoicesRepository invoices;
  final CustomersRepository customers;
  final MessagingRepository messaging;
  final String orderId;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.9,
      child: FutureBuilder<MaintenanceSummary>(
        future: maintenance.summary(orderId),
        builder: (context, snapshot) {
          if (snapshot.hasError) return const LoadError();
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final s = snapshot.data!;
          final o = s.order;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${o.number} · ${o.device}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  '${maintenanceStatusLabel(o.status)}'
                  '${o.customerName != null ? ' · ${o.customerName}' : ''}'
                  '${o.serialNumber != null ? ' · تسلسلي ${o.serialNumber}' : ''}',
                ),
                if (o.faultDescription != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('العطل: ${o.faultDescription}'),
                  ),
                const SizedBox(height: 12),
                _statusActions(context, o),
                const SizedBox(height: 16),
                _diagnosisSection(context, o),
                const SizedBox(height: 16),
                _partsSection(context, s),
                const SizedBox(height: 16),
                _invoiceSection(context, s),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _statusActions(BuildContext context, MaintenanceOrder o) {
    final current = MaintenanceStatus.values.byName(o.status);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final st in MaintenanceStatus.values)
          ChoiceChip(
            label: Text(maintenanceStatusLabel(st.name)),
            selected: current == st,
            onSelected: (_) async {
              try {
                await maintenance.setStatus(o.id, st);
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

  Widget _diagnosisSection(BuildContext context, MaintenanceOrder o) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'التشخيص والعمالة',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.edit_outlined),
              label: const Text('تحرير'),
              onPressed: () => _editDiagnosis(context, o),
            ),
          ],
        ),
        Text(o.diagnosis ?? 'لم يُسجَّل تشخيص بعد.'),
        const SizedBox(height: 8),
        Text('تكلفة العمالة: ${formatMoney(o.laborCostMinor)}'),
        if (o.estimatedCostMinor > 0)
          Text('التقدير الأولي: ${formatMoney(o.estimatedCostMinor)}'),
      ],
    );
  }

  Future<void> _editDiagnosis(BuildContext context, MaintenanceOrder o) async {
    final diag = TextEditingController(text: o.diagnosis ?? '');
    final labor = TextEditingController(
      text: o.laborCostMinor == 0 ? '' : formatMoney(o.laborCostMinor),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('التشخيص والعمالة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: diag,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'نتيجة التشخيص',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: labor,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'تكلفة العمالة',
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
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final laborValue = labor.text.trim().isEmpty ? 0 : parseMoney(labor.text);
    if (laborValue == null) return;
    await maintenance.setDiagnosis(o.id, diag.text);
    await maintenance.setLaborCost(o.id, laborValue);
    if (context.mounted) Navigator.pop(context);
  }

  Widget _partsSection(BuildContext context, MaintenanceSummary s) {
    final o = s.order;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'القطع المستخدمة',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('قطعة'),
              onPressed: () => _addPart(context, o),
            ),
          ],
        ),
        StreamBuilder<List<MaintenancePart>>(
          stream: maintenance.watchParts(o.id),
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <MaintenancePart>[];
            if (rows.isEmpty) {
              return const Text('لا توجد قطع مسجلة بعد.');
            }
            return Column(
              children: [
                for (final part in rows)
                  ListTile(
                    dense: true,
                    title: Text(part.name),
                    subtitle: Text(
                      '${v.formatQuantity(part.quantityMilli)} × ${formatMoney(part.unitPriceMinor)}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(formatMoney(part.lineTotalMinor)),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'حذف القطعة',
                          onPressed: () async {
                            await maintenance.removePart(part.id);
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
        const Divider(),
        Text('إجمالي القطع: ${formatMoney(s.partsMinor)}'),
        Text(
          'إجمالي التكلفة (قطع + عمالة): ${formatMoney(s.totalMinor)}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  Future<void> _addPart(BuildContext context, MaintenanceOrder o) async {
    final all = await products.watchActive().first;
    if (!context.mounted) return;
    final picked = await showModalBottomSheet<Product>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ListView(
        shrinkWrap: true,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'اختر قطعة من المخزون',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          if (all.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('لا توجد أصناف. أضف أصنافًا من قسم الأصناف أولًا.'),
            ),
          for (final p in all)
            ListTile(
              title: Text(p.name),
              subtitle: Text(
                'سعر التكلفة ${formatMoney(p.costPriceMinor)} · مخزون ${v.formatQuantity(p.stockMilli)}',
              ),
              onTap: () => Navigator.pop(context, p),
            ),
        ],
      ),
    );
    if (picked == null || !context.mounted) return;
    await maintenance.addPart(
      orderId: o.id,
      name: picked.name,
      productId: picked.id,
      quantityMilli: 1000,
      unitPriceMinor: picked.costPriceMinor,
    );
    if (context.mounted) Navigator.pop(context);
  }

  Widget _invoiceSection(BuildContext context, MaintenanceSummary s) {
    final o = s.order;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'فاتورة البيع المرتبطة',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (o.invoiceId == null)
          Text(
            'لا توجد فاتورة بعد. إجمالي التكلفة الحالي ${formatMoney(s.totalMinor)}.',
          )
        else
          Text('إجمالي الفاتورة المرتبطة: ${formatMoney(s.invoiceTotalMinor)}'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.receipt_long_outlined),
              label: Text(
                o.invoiceId == null ? 'إصدار فاتورة بيع' : 'فاتورة جديدة',
              ),
              onPressed: () => _createInvoice(context, s),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.chat_outlined),
              label: const Text('WhatsApp'),
              onPressed: () => _sendWhatsApp(context, o),
            ),
            if (o.invoiceId == null)
              OutlinedButton.icon(
                icon: const Icon(Icons.link),
                label: const Text('ربط فاتورة موجودة'),
                onPressed: () => _linkExisting(context, o),
              ),
          ],
        ),
      ],
    );
  }

  /// إشعار العميل عبر WhatsApp: قالب «جاهز للاستلام» عند الجاهزية
  /// وإلا قالب «استلام الطلب»، بهاتف الطلب المسجل.
  Future<void> _sendWhatsApp(BuildContext context, MaintenanceOrder o) async {
    final normalized = normalizePhone(o.phone);
    if (normalized == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا يوجد رقم هاتف صالح في طلب الصيانة')),
      );
      return;
    }
    final template = o.status == 'ready' || o.status == 'delivered'
        ? defaultTemplates[2]
        : defaultTemplates[3];
    final body = renderTemplate(template.body, {
      'name': o.customerName ?? 'عميلنا العزيز',
      'device': o.device,
      'number': o.number,
    });
    final opened = await openExternal(whatsappUri(normalized, body));
    if (!context.mounted) return;
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح WhatsApp على هذا الجهاز')),
      );
      return;
    }
    await messaging.logMessage(
      MessageLogDraft(
        recipientName: o.customerName,
        recipientPhone: normalized,
        body: body,
        referenceType: 'maintenance',
        referenceId: o.id,
      ),
    );
  }

  Future<void> _createInvoice(
    BuildContext context,
    MaintenanceSummary s,
  ) async {
    final o = s.order;
    // بناء البنود أولًا والتحقق منها قبل أي إنشاء عميل أو فاتورة،
    // حتى لا يبقى عميل نقدي يتيم عند غياب القطع والعمالة.
    final lines = <InvoiceLineDraft>[];
    final parts = await maintenance.watchParts(o.id).first;
    for (final part in parts) {
      lines.add(
        InvoiceLineDraft(
          name: 'قطعة: ${part.name}',
          // المخزون خُصم عند تسجيل القطعة في الطلب؛ لا نمرر productId
          // هنا حتى لا تخصم الفاتورة الكمية مرة ثانية.
          productId: null,
          quantityMilli: part.quantityMilli,
          unitPriceMinor: part.unitPriceMinor,
        ),
      );
    }
    if (o.laborCostMinor > 0) {
      lines.add(
        InvoiceLineDraft(
          name: 'عمالة صيانة ${o.number}',
          quantityMilli: 1000,
          unitPriceMinor: o.laborCostMinor,
        ),
      );
    }
    if (lines.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('أضف قطعة أو عمالة أولًا قبل إصدار الفاتورة'),
          ),
        );
      }
      return;
    }
    // إن وُجدت فاتورة مرتبطة أصلًا، نؤكد قبل إصدار أخرى حتى لا
    // تتكرر القطع والعمالة نفسها في فاتورتين بالخطأ.
    if (o.invoiceId != null && context.mounted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('توجد فاتورة مرتبطة'),
          content: const Text(
            'سيؤدي إصدار فاتورة جديدة إلى تكرار القطع والعمالة نفسها. '
            'متابعة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إصدار فاتورة جديدة'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      // العميل المسجل إن وُجد، وإلا العميل النقدي المشترك الواحد.
      String partyId;
      String partyName;
      if (o.customerId != null) {
        partyId = o.customerId!;
        partyName = o.customerName ?? o.customerId!;
        if (o.customerName == null) {
          final rows = await customers.watchActive().first;
          final archived = await customers.watchArchived().first;
          final found = [
            ...rows,
            ...archived,
          ].where((c) => c.id == o.customerId);
          if (found.isNotEmpty) partyName = found.first.name;
        }
      } else {
        final cash = await customers.ensureCashCustomer();
        partyId = cash.id;
        partyName = cash.name;
      }
      final created = await invoices.create(
        InvoiceDraft(
          kind: InvoiceKind.sale,
          partyId: partyId,
          partyName: partyName,
          lines: lines,
          notes: 'صيانة ${o.number} — ${o.device}',
        ),
      );
      await maintenance.linkInvoice(o.id, created.invoice.id);
      if (context.mounted) Navigator.pop(context);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذر إصدار الفاتورة: $e')));
      }
    }
  }

  Future<void> _linkExisting(BuildContext context, MaintenanceOrder o) async {
    final all = await invoices.watchAll(kind: InvoiceKind.sale).first;
    if (!context.mounted) return;
    // استبعاد الفواتير المرتبطة أصلًا بطلبات صيانة أخرى.
    final orders = await maintenance.watchActive().first;
    if (!context.mounted) return;
    final linkedIds = {
      for (final x in orders)
        if (x.invoiceId != null && x.id != o.id) x.invoiceId!,
    };
    final available = all
        .where((i) => i.cancelledAt == null && !linkedIds.contains(i.id))
        .toList();
    if (available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد فواتير بيع متاحة للربط')),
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
              'اختر فاتورة بيع للربط',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          for (final inv in available)
            ListTile(
              title: Text('${inv.number} · ${inv.partyName}'),
              subtitle: Text('الإجمالي ${formatMoney(inv.totalMinor)}'),
              onTap: () => Navigator.pop(context, inv),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await maintenance.linkInvoice(o.id, picked.id);
    if (context.mounted) Navigator.pop(context);
  }
}
