import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/validators.dart' as v;
import '../../data/app_database.dart';
import '../../data/operations_repository.dart';
import '../../data/parties_repository.dart';
import '../../shared/entity_list.dart';

/// نموذج مشروع: اسم، عميل اختياري، ميزانية، تواريخ.
class ProjectFormSheet extends StatefulWidget {
  const ProjectFormSheet({
    super.key,
    required this.title,
    required this.customers,
    required this.onSave,
    this.initial,
  });

  final String title;
  final CustomersRepository customers;
  final Future<void> Function(ProjectDraft draft) onSave;
  final Project? initial;

  @override
  State<ProjectFormSheet> createState() => _ProjectFormSheetState();
}

class _ProjectFormSheetState extends State<ProjectFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial?.name);
  late final _code = TextEditingController(text: widget.initial?.code);
  late final _location = TextEditingController(text: widget.initial?.location);
  late final _description = TextEditingController(
    text: widget.initial?.description,
  );
  late final _budget = TextEditingController(
    text: widget.initial == null || widget.initial!.budgetMinor == 0
        ? ''
        : formatMoney(widget.initial!.budgetMinor),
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
    _name.dispose();
    _code.dispose();
    _location.dispose();
    _description.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final budgetText = _budget.text.trim();
    final budget = budgetText.isEmpty ? 0 : parseMoney(budgetText);
    if (budget == null) {
      setState(() {});
      return;
    }
    String? customerName = widget.initial?.customerName;
    if (_customerId != null) {
      final rows = await widget.customers.watchActive().first;
      final archived = await widget.customers.watchArchived().first;
      final all = [...rows, ...archived];
      final found = all.where((c) => c.id == _customerId);
      if (found.isNotEmpty) customerName = found.first.name;
    } else {
      customerName = null;
    }
    setState(() => _saving = true);
    try {
      await widget.onSave(
        ProjectDraft(
          name: _name.text,
          code: _code.text,
          customerId: _customerId,
          customerName: customerName,
          location: _location.text,
          description: _description.text,
          budgetMinor: budget,
          startAt: widget.initial?.startAt,
          dueAt: widget.initial?.dueAt,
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
    final budgetInvalid =
        _budget.text.trim().isNotEmpty && parseMoney(_budget.text) == null;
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
              FormTextField(
                controller: _name,
                label: 'اسم المشروع *',
                validator: (x) => v.requiredText(x),
              ),
              Row(
                children: [
                  Expanded(
                    child: FormTextField(
                      controller: _code,
                      label: 'الكود (اختياري)',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FormTextField(
                      controller: _location,
                      label: 'الموقع',
                    ),
                  ),
                ],
              ),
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
                          child: Text('بدون عميل محدد'),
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
                controller: _budget,
                label: 'الميزانية المعتمدة',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                hint: '0.00',
              ),
              if (budgetInvalid)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'مبلغ غير صالح',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              FormTextField(
                controller: _description,
                label: 'الوصف',
                maxLines: 3,
              ),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
