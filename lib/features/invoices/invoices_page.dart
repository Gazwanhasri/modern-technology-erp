import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../core/invoice_calc.dart';
import '../../core/money.dart';
import '../../core/validators.dart' as v;
import '../../data/app_database.dart';
import '../../data/invoice_tables.dart';
import '../../data/invoices_repository.dart';
import '../../data/messaging_repository.dart';
import '../../data/parties_repository.dart';
import '../../data/products_repository.dart';
import '../../printing/invoice_pdf.dart';
import '../../shared/empty_state.dart';
import '../../whatsapp/launcher.dart';

/// صفحة الفواتير: تبويبا بيع/شراء، قائمة، إنشاء، تفاصيل، دفع، إلغاء، طباعة.
class InvoicesPage extends StatefulWidget {
  const InvoicesPage({
    super.key,
    required this.invoices,
    required this.customers,
    required this.suppliers,
    required this.products,
    required this.messaging,
  });

  final InvoicesRepository invoices;
  final CustomersRepository customers;
  final SuppliersRepository suppliers;
  final ProductsRepository products;
  final MessagingRepository messaging;

  @override
  State<InvoicesPage> createState() => _InvoicesPageState();
}

class _InvoicesPageState extends State<InvoicesPage> {
  InvoiceKind _kind = InvoiceKind.sale;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final selector = SegmentedButton<InvoiceKind>(
                segments: const [
                  ButtonSegment(
                    value: InvoiceKind.sale,
                    icon: Icon(Icons.sell_outlined),
                    label: Text('مبيعات'),
                  ),
                  ButtonSegment(
                    value: InvoiceKind.purchase,
                    icon: Icon(Icons.shopping_cart_outlined),
                    label: Text('مشتريات'),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (s) => setState(() => _kind = s.first),
              );
              if (constraints.maxWidth < 600) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.receipt_long_outlined, size: 28),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'الفواتير',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: selector,
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: () => _showCreate(context),
                      icon: const Icon(Icons.add),
                      label: const Text('إنشاء فاتورة'),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  const Icon(Icons.receipt_long_outlined, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'الفواتير',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  selector,
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => _showCreate(context),
                    icon: const Icon(Icons.add),
                    label: const Text('فاتورة'),
                  ),
                ],
              );
            },
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Invoice>>(
            stream: widget.invoices.watchAll(kind: _kind),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: EmptyState(
                    icon: Icons.error_outline,
                    title: 'تعذر تحميل الفواتير',
                    message: '${snapshot.error}',
                  ),
                );
              }
              final rows = snapshot.data ?? const [];
              if (rows.isEmpty) {
                return Center(
                  child: EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: _kind == InvoiceKind.sale
                        ? 'لا توجد فواتير مبيعات بعد'
                        : 'لا توجد فواتير مشتريات بعد',
                    message: 'أنشئ أول فاتورة من زر «فاتورة».',
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                itemCount: rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final inv = rows[i];
                  final cancelled = inv.cancelledAt != null;
                  final remaining = inv.totalMinor - inv.paidMinor;
                  return Card(
                    child: ListTile(
                      leading: Icon(
                        cancelled
                            ? Icons.cancel_outlined
                            : _kind == InvoiceKind.sale
                            ? Icons.sell_outlined
                            : Icons.shopping_cart_outlined,
                        color: cancelled ? Colors.red : null,
                      ),
                      title: Text(
                        '${inv.number} · ${inv.partyName}',
                        style: TextStyle(
                          decoration: cancelled
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      subtitle: Text(
                        '${_fmtDate(inv.issuedAt)} · الإجمالي ${formatMoney(inv.totalMinor)}'
                        '${cancelled ? '' : ' · المتبقي ${formatMoney(remaining)}'}'
                        '${cancelled ? ' · ملغاة' : ' · ${_status(inv)}'}',
                      ),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => _showDetails(context, inv.id),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  String _status(Invoice inv) => switch (inv.status) {
    'paid' => 'مدفوعة',
    'partial' => 'جزئية',
    'cancelled' => 'ملغاة',
    _ => 'مفتوحة',
  };

  String _fmtDate(DateTime d) =>
      '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

  Future<void> _showCreate(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => InvoiceCreateSheet(
        kind: _kind,
        invoices: widget.invoices,
        customers: widget.customers,
        suppliers: widget.suppliers,
        products: widget.products,
      ),
    );
  }

  Future<void> _showDetails(BuildContext context, String id) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => InvoiceDetailsSheet(
        repository: widget.invoices,
        invoiceId: id,
        messaging: widget.messaging,
        customers: widget.customers,
        suppliers: widget.suppliers,
      ),
    );
  }
}

/// نموذج إنشاء فاتورة: طرف + بنود ديناميكية + خصم وضريبة ودفعة أولى.
class InvoiceCreateSheet extends StatefulWidget {
  const InvoiceCreateSheet({
    super.key,
    required this.kind,
    required this.invoices,
    required this.customers,
    required this.suppliers,
    required this.products,
  });

  final InvoiceKind kind;
  final InvoicesRepository invoices;
  final CustomersRepository customers;
  final SuppliersRepository suppliers;
  final ProductsRepository products;

  @override
  State<InvoiceCreateSheet> createState() => _InvoiceCreateSheetState();
}

class _Line {
  _Line();
  String? productId;
  final name = TextEditingController();
  final qty = TextEditingController(text: '1');
  final price = TextEditingController();
  String unit = 'حبة';
  void dispose() {
    name.dispose();
    qty.dispose();
    price.dispose();
  }
}

class _InvoiceCreateSheetState extends State<InvoiceCreateSheet> {
  final _formKey = GlobalKey<FormState>();
  final _lines = <_Line>[_Line()];
  final _discount = TextEditingController();
  final _paid = TextEditingController();
  String? _partyId;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _discount.dispose();
    _paid.dispose();
    super.dispose();
  }

  bool get _isSale => widget.kind == InvoiceKind.sale;

  int? _money(TextEditingController c) =>
      c.text.trim().isEmpty ? 0 : parseMoney(c.text);

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_partyId == null) {
      setState(() => _error = 'اختر العميل/المورد أولًا');
      return;
    }
    final drafts = <InvoiceLineDraft>[];
    for (final line in _lines) {
      final qty = v.parseQuantityMilli(line.qty.text);
      final price = _money(line.price);
      if (qty == null || qty <= 0 || price == null || price < 0) {
        setState(() => _error = 'تحقق من كميات وأسعار البنود');
        return;
      }
      drafts.add(
        InvoiceLineDraft(
          name: line.name.text.trim(),
          productId: line.productId,
          unit: line.unit,
          quantityMilli: qty,
          unitPriceMinor: price,
        ),
      );
    }
    final discount = _money(_discount) ?? 0;
    final paid = _money(_paid) ?? 0;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      // اسم الطرف يُنسخ وقت الإصدار
      String partyName = '';
      if (_isSale) {
        final rows = await widget.customers.watchActive().first;
        partyName = rows.firstWhere((c) => c.id == _partyId).name;
      } else {
        final rows = await widget.suppliers.watchActive().first;
        partyName = rows.firstWhere((s) => s.id == _partyId).name;
      }
      await widget.invoices.create(
        InvoiceDraft(
          kind: widget.kind,
          partyId: _partyId!,
          partyName: partyName,
          lines: drafts,
          discountMinor: discount,
          paidMinor: paid,
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'تعذر حفظ الفاتورة: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final partyStream = _isSale
        ? widget.customers.watchActive().map(
            (rows) => rows.map((c) => (c.id, c.name)).toList(),
          )
        : widget.suppliers.watchActive().map(
            (rows) => rows.map((s) => (s.id, s.name)).toList(),
          );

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
              Text(
                _isSale ? 'فاتورة مبيعات جديدة' : 'فاتورة مشتريات جديدة',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              StreamBuilder<List<(String, String)>>(
                stream: partyStream,
                builder: (context, snapshot) {
                  final parties = snapshot.data ?? const [];
                  return DropdownButtonFormField<String>(
                    initialValue: _partyId,
                    decoration: InputDecoration(
                      labelText: _isSale ? 'العميل *' : 'المورد *',
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (final p in parties)
                        DropdownMenuItem(value: p.$1, child: Text(p.$2)),
                    ],
                    onChanged: (val) => setState(() => _partyId = val),
                    validator: (_) => _partyId == null ? 'اختر الطرف' : null,
                  );
                },
              ),
              const SizedBox(height: 16),
              const Text(
                'البنود',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _lines.length; i++) _lineEditor(i),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => setState(() => _lines.add(_Line())),
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة بند'),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _discount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'الخصم',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _paid,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'دفعة أولى',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'الإجمالي التقديري: ${_previewTotal()}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('حفظ الفاتورة'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _previewTotal() {
    var subtotal = 0;
    for (final line in _lines) {
      final qty = v.parseQuantityMilli(line.qty.text) ?? 0;
      final price = _money(line.price) ?? 0;
      subtotal += lineTotalMinorCalc(qty, price);
    }
    final discount = _money(_discount) ?? 0;
    return formatMoney(subtotal - discount);
  }

  Widget _lineEditor(int index) {
    final line = _lines[index];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: line.name,
                    decoration: const InputDecoration(
                      labelText: 'اسم البند *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    validator: (x) => v.requiredText(x),
                  ),
                ),
                if (_lines.length > 1)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'حذف البند',
                    onPressed: () => setState(() {
                      line.dispose();
                      _lines.removeAt(index);
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            StreamBuilder<List<Product>>(
              stream: widget.products.watchActive(),
              builder: (context, snapshot) {
                final products = snapshot.data ?? const [];
                return DropdownButtonFormField<String?>(
                  initialValue: line.productId,
                  decoration: const InputDecoration(
                    labelText: 'صنف من الدليل (اختياري — يحدّث المخزون)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('بند حر (بدون مخزون)'),
                    ),
                    for (final p in products)
                      DropdownMenuItem<String?>(
                        value: p.id,
                        child: Text(
                          '${p.name} · مخزون ${v.formatQuantity(p.stockMilli)}',
                        ),
                      ),
                  ],
                  onChanged: (val) {
                    setState(() => line.productId = val);
                    if (val != null) {
                      final p = products.firstWhere((x) => x.id == val);
                      line.name.text = p.name;
                      line.unit = p.unit;
                      final price = _isSale
                          ? p.salePriceMinor
                          : p.costPriceMinor;
                      if (line.price.text.trim().isEmpty && price != 0) {
                        line.price.text = formatMoney(price);
                      }
                    }
                  },
                );
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: line.qty,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'الكمية *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    validator: (x) {
                      final qv = v.parseQuantityMilli(x ?? '');
                      return (qv == null || qv <= 0) ? 'كمية غير صالحة' : null;
                    },
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: line.price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'سعر الوحدة',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// تفاصيل فاتورة: بنود، إجماليات، دفع، إلغاء، طباعة PDF.
class InvoiceDetailsSheet extends StatelessWidget {
  const InvoiceDetailsSheet({
    super.key,
    required this.repository,
    required this.invoiceId,
    required this.messaging,
    required this.customers,
    required this.suppliers,
  });

  final InvoicesRepository repository;
  final String invoiceId;
  final MessagingRepository messaging;
  final CustomersRepository customers;
  final SuppliersRepository suppliers;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<InvoiceWithItems>(
      future: repository.getWithItems(invoiceId),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox(
            height: 200,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final inv = snapshot.data!.invoice;
        final items = snapshot.data!.items;
        final cancelled = inv.cancelledAt != null;
        final remaining = inv.totalMinor - inv.paidMinor;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${inv.number} · ${inv.partyName}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  '${inv.kind == 'sale' ? 'مبيعات' : 'مشتريات'} · ${inv.issuedAt.year}/${inv.issuedAt.month.toString().padLeft(2, '0')}/${inv.issuedAt.day.toString().padLeft(2, '0')}'
                  '${cancelled ? ' · ملغاة' : ''}',
                ),
                const SizedBox(height: 16),
                for (final item in items)
                  ListTile(
                    dense: true,
                    title: Text(item.name),
                    subtitle: Text(
                      '${v.formatQuantity(item.quantityMilli)} ${item.unit} × ${formatMoney(item.unitPriceMinor)}',
                    ),
                    trailing: Text(formatMoney(item.lineTotalMinor)),
                  ),
                const Divider(),
                _sumRow('المجموع الفرعي', formatMoney(inv.subtotalMinor)),
                if (inv.discountMinor != 0)
                  _sumRow('الخصم', formatMoney(inv.discountMinor)),
                if (inv.taxMinor != 0)
                  _sumRow('الضريبة', formatMoney(inv.taxMinor)),
                _sumRow('الإجمالي', formatMoney(inv.totalMinor), bold: true),
                _sumRow('المدفوع', formatMoney(inv.paidMinor)),
                _sumRow('المتبقي', formatMoney(remaining), bold: true),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _print(context, inv, items),
                      icon: const Icon(Icons.print_outlined),
                      label: const Text('طباعة / PDF'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _sendWhatsApp(context, inv, remaining),
                      icon: const Icon(Icons.chat_outlined),
                      label: const Text('WhatsApp'),
                    ),
                    if (!cancelled && remaining > 0)
                      OutlinedButton.icon(
                        onPressed: () => _pay(context, inv),
                        icon: const Icon(Icons.payments_outlined),
                        label: const Text('تسجيل دفعة'),
                      ),
                    if (!cancelled)
                      OutlinedButton.icon(
                        onPressed: () => _cancel(context, inv),
                        icon: const Icon(Icons.cancel_outlined),
                        label: const Text('إلغاء الفاتورة'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// إرسال تفاصيل الفاتورة عبر WhatsApp: يجلب هاتف الطرف من مستودعه،
  /// يبني نصًا من القالب الافتراضي، يفتح الرابط، ويسجل الرسالة.
  Future<void> _sendWhatsApp(
    BuildContext context,
    Invoice inv,
    int remaining,
  ) async {
    String? phone;
    if (inv.kind == 'sale') {
      final rows = await customers.watchActive().first;
      final archived = await customers.watchArchived().first;
      final found = [...rows, ...archived].where((c) => c.id == inv.partyId);
      if (found.isNotEmpty) phone = found.first.phone;
    } else {
      final rows = await suppliers.watchActive().first;
      final archived = await suppliers.watchArchived().first;
      final found = [...rows, ...archived].where((c) => c.id == inv.partyId);
      if (found.isNotEmpty) phone = found.first.phone;
    }
    if (!context.mounted) return;
    final normalized = normalizePhone(phone);
    if (normalized == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            phone == null
                ? 'لا يوجد رقم هاتف مسجل لهذا الطرف'
                : 'رقم هاتف الطرف غير صالح',
          ),
        ),
      );
      return;
    }
    final body = remaining > 0
        ? renderTemplate(defaultTemplates[1].body, {
            'name': inv.partyName,
            'remaining': formatMoney(remaining),
            'number': inv.number,
            'total': formatMoney(inv.totalMinor),
          })
        : renderTemplate(defaultTemplates[0].body, {
            'name': inv.partyName,
            'number': inv.number,
            'total': formatMoney(inv.totalMinor),
            'remaining': formatMoney(remaining),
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
        recipientName: inv.partyName,
        recipientPhone: normalized,
        body: body,
        referenceType: 'invoice',
        referenceId: inv.id,
      ),
    );
  }

  Widget _sumRow(String label, String value, {bool bold = false}) {
    return Padding(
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
  }

  Future<void> _print(
    BuildContext context,
    Invoice inv,
    List<InvoiceItem> items,
  ) async {
    final doc = await buildInvoicePdf(invoice: inv, items: items);
    final bytes = await doc.save();
    if (!context.mounted) return;
    await Printing.layoutPdf(
      onLayout: (format) async => bytes,
      name: 'invoice-${inv.number}.pdf',
    );
  }

  Future<void> _pay(BuildContext context, Invoice inv) async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل دفعة'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'المبلغ',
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
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final amount = parseMoney(controller.text);
    if (amount == null || amount <= 0) return;
    await repository.recordPayment(inv.id, amount);
    if (context.mounted) Navigator.pop(context);
  }

  Future<void> _cancel(BuildContext context, Invoice inv) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إلغاء ${inv.number}؟'),
        content: const Text(
          'ستُعكس حركات المخزون وستبقى الفاتورة ظاهرة كملغاة. لا يمكن التراجع من هنا.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('عودة'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إلغاء الفاتورة'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await repository.cancel(inv.id);
    if (context.mounted) Navigator.pop(context);
  }
}
