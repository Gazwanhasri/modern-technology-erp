import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/validators.dart' as v;
import '../../data/app_database.dart';
import '../../data/operations_repository.dart';
import '../../data/parties_repository.dart';
import '../../shared/entity_list.dart';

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
