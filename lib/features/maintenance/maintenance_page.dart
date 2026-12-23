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
import '../../shared/entity_list.dart';
import '../../whatsapp/launcher.dart';
import '../projects/projects_page.dart' show fmtDate;

String maintenanceStatusLabel(String status) => switch (status) {
  'diagnosing' => 'قيد التشخيص',
  'inRepair' => 'قيد الإصلاح',
  'ready' => 'جاهز للتسليم',
  'delivered' => 'تم التسليم',
  'cancelled' => 'ملغى',
  _ => 'مستلم',
};

/// صفحة الصيانة: استلام أجهزة، حالات، قطع وعمالة، ربط بفاتورة بيع.
class MaintenancePage extends StatelessWidget {
  const MaintenancePage({
    super.key,
    required this.maintenance,
    required this.customers,
    required this.products,
    required this.invoices,
    required this.messaging,
  });

  final MaintenanceRepository maintenance;
  final CustomersRepository customers;
  final ProductsRepository products;
  final InvoicesRepository invoices;
  final MessagingRepository messaging;

  Future<void> _showForm(
    BuildContext context, {
    MaintenanceOrder? existing,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MaintenanceFormSheet(
        title: existing == null ? 'طلب صيانة جديد' : 'تحرير طلب صيانة',
        customers: customers,
        initial: existing,
        onSave: (draft) async {
          if (existing == null) {
            await maintenance.create(draft);
          }
        },
      ),
    );
  }

  Future<void> _showDetails(
    BuildContext context,
    MaintenanceOrder order,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MaintenanceDetailsSheet(
        maintenance: maintenance,
        products: products,
        invoices: invoices,
        customers: customers,
        messaging: messaging,
        orderId: order.id,
      ),
    );
  }

  Future<void> _confirmArchive(
    BuildContext context,
    MaintenanceOrder order,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('أرشفة ${order.number}؟'),
        content: const Text(
          'سيُخفى الطلب من القائمة الرئيسية ويمكن استعادته من الأرشيف.',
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
      await maintenance.archive(order.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return EntityListScaffold(
      title: 'الصيانة',
      icon: Icons.build_outlined,
      searchHint: 'بحث برقم الطلب أو الجهاز أو العميل…',
      emptyMessage: 'استلم أول جهاز لبدء متابعة الصيانة.',
      onAdd: () => _showForm(context),
      trailingActions: [
        IconButton(
          tooltip: 'الأرشيف',
          icon: const Icon(Icons.archive_outlined),
          onPressed: () => _showArchived(context),
        ),
      ],
      body: (query) => EntityStreamList<MaintenanceOrder>(
        stream: maintenance.watchActive(),
        query: query,
        emptyTitle: 'لا توجد طلبات صيانة بعد',
        emptyMessage: 'استلم أول جهاز لبدء متابعة الصيانة.',
        itemIcon: Icons.build_outlined,
        itemTitle: (o) => '${o.number} · ${o.device}',
        itemSubtitle: (o) {
          final parts = <String>[maintenanceStatusLabel(o.status)];
          if (o.customerName != null) parts.add(o.customerName!);
          if (o.promisedAt != null) {
            parts.add('الوعد ${fmtDate(o.promisedAt!)}');
          }
          return parts.join(' · ');
        },
        matches: (o, q) =>
            '${o.number} ${o.device} ${o.customerName ?? ''} ${o.serialNumber ?? ''}'
                .toLowerCase()
                .contains(q),
        onTap: (o) => _showDetails(context, o),
        trailingIcon: Icons.archive_outlined,
        onTrailing: (o) => _confirmArchive(context, o),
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
                'طلبات الصيانة المؤرشفة',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: EntityStreamList<MaintenanceOrder>(
                stream: maintenance.watchArchived(),
                emptyTitle: 'الأرشيف فارغ',
                emptyMessage: 'لا توجد طلبات مؤرشفة.',
                itemTitle: (o) => '${o.number} · ${o.device}',
                itemSubtitle: (o) => maintenanceStatusLabel(o.status),
                onTap: (o) async {
                  await maintenance.restore(o.id);
                  if (context.mounted) Navigator.pop(context);
                },
                trailingIcon: Icons.restore_outlined,
                onTrailing: (o) => maintenance.restore(o.id),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// نموذج استلام جهاز جديد.
class MaintenanceFormSheet extends StatefulWidget {
  const MaintenanceFormSheet({
    super.key,
    required this.title,
    required this.customers,
    required this.onSave,
    this.initial,
  });

  final String title;
  final CustomersRepository customers;
  final Future<void> Function(MaintenanceDraft draft) onSave;
  final MaintenanceOrder? initial;

  @override
  State<MaintenanceFormSheet> createState() => _MaintenanceFormSheetState();
}

class _MaintenanceFormSheetState extends State<MaintenanceFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _device = TextEditingController(text: widget.initial?.device);
  late final _serial = TextEditingController(
    text: widget.initial?.serialNumber,
  );
  late final _phone = TextEditingController(text: widget.initial?.phone);
  late final _fault = TextEditingController(
    text: widget.initial?.faultDescription,
  );
  late final _estimate = TextEditingController(
    text: widget.initial == null || widget.initial!.estimatedCostMinor == 0
        ? ''
        : formatMoney(widget.initial!.estimatedCostMinor),
  );
  String? _customerId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _customerId = widget.initial?.customerId;
  }

  @override
  void dispose() {
    _device.dispose();
    _serial.dispose();
    _phone.dispose();
    _fault.dispose();
    _estimate.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final estimateText = _estimate.text.trim();
    final estimate = estimateText.isEmpty ? 0 : parseMoney(estimateText);
    if (estimate == null) {
      setState(() {});
      return;
    }
    String? customerName;
    String? phone = _phone.text.trim().isEmpty ? null : _phone.text.trim();
    if (_customerId != null) {
      final rows = await widget.customers.watchActive().first;
      final archived = await widget.customers.watchArchived().first;
      final all = [...rows, ...archived];
      final found = all.where((c) => c.id == _customerId);
      if (found.isNotEmpty) {
        customerName = found.first.name;
        phone ??= found.first.phone;
      }
    }
    setState(() => _saving = true);
    try {
      await widget.onSave(
        MaintenanceDraft(
          customerId: _customerId,
          customerName: customerName,
          phone: phone,
          device: _device.text,
          serialNumber: _serial.text,
          faultDescription: _fault.text,
          estimatedCostMinor: estimate,
          promisedAt: widget.initial?.promisedAt,
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذر الحفظ: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final estimateInvalid =
        _estimate.text.trim().isNotEmpty && parseMoney(_estimate.text) == null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              StreamBuilder<List<Customer>>(
                stream: widget.customers.watchActive(),
                builder: (context, snapshot) {
                  final rows = snapshot.data ?? const <Customer>[];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: DropdownButtonFormField<String?>(
                      initialValue: _customerId,
                      decoration: const InputDecoration(
                        labelText: 'العميل (اختياري)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(12)),
                        ),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('عميل نقدي / بدون حساب'),
                        ),
                        for (final c in rows)
                          DropdownMenuItem<String?>(
                            value: c.id,
                            child: Text(c.name),
                          ),
                      ],
                      onChanged: (val) => setState(() => _customerId = val),
                    ),
                  );
                },
              ),
              FormTextField(
                controller: _device,
                label: 'الجهاز *',
                validator: (x) => v.requiredText(x),
                hint: 'مثال: عاكس شمسي Growatt 5kW',
              ),
              Row(
                children: [
                  Expanded(
                    child: FormTextField(
                      controller: _serial,
                      label: 'الرقم التسلسلي',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FormTextField(
                      controller: _phone,
                      label: 'جوال العميل',
                      keyboardType: TextInputType.phone,
                      validator: (x) => v.phoneNumber(x),
                    ),
                  ),
                ],
              ),
              FormTextField(
                controller: _fault,
                label: 'وصف العطل',
                maxLines: 3,
              ),
              FormTextField(
                controller: _estimate,
                label: 'التكلفة التقديرية',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                hint: '0.00',
              ),
              if (estimateInvalid)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'مبلغ غير صالح',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('استلام الجهاز'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
