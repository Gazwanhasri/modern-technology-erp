import 'package:material_ui/material_ui.dart';

import 'empty_state.dart';

/// صفحة قائمة موحّدة: بحث + زر إضافة + قائمة بطاقات، مع حالة فارغة وحالة أرشيف.
class EntityListScaffold extends StatefulWidget {
  const EntityListScaffold({
    super.key,
    required this.title,
    required this.icon,
    required this.emptyMessage,
    required this.onAdd,
    required this.body,
    this.searchHint = 'بحث بالاسم…',
    this.onSearchChanged,
    this.trailingActions = const [],
  });

  final String title;
  final IconData icon;
  final String emptyMessage;
  final VoidCallback onAdd;

  /// يُبنى بمعيار البحث الحالي (نص حر).
  final Widget Function(String query) body;
  final String searchHint;
  final ValueChanged<String>? onSearchChanged;
  final List<Widget> trailingActions;

  @override
  State<EntityListScaffold> createState() => _EntityListScaffoldState();
}

class _EntityListScaffoldState extends State<EntityListScaffold> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Icon(widget.icon, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              for (final a in widget.trailingActions) ...[
                a,
                const SizedBox(width: 4),
              ],
              FilledButton.icon(
                onPressed: widget.onAdd,
                icon: const Icon(Icons.add),
                label: const Text('إضافة'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: widget.searchHint,
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              isDense: true,
            ),
            onChanged: (v) {
              setState(() => _query = v.trim());
              widget.onSearchChanged?.call(v.trim());
            },
          ),
        ),
        Expanded(child: widget.body(_query)),
      ],
    );
  }
}

/// قائمة بطاقات موحّدة من بث بيانات، مع بحث محلي وحالة فارغة.
class EntityStreamList<T> extends StatelessWidget {
  const EntityStreamList({
    super.key,
    required this.stream,
    required this.emptyTitle,
    required this.emptyMessage,
    required this.itemTitle,
    required this.itemSubtitle,
    required this.onTap,
    this.query = '',
    this.matches,
    this.trailingIcon,
    this.onTrailing,
    this.itemIcon,
  });

  final Stream<List<T>> stream;
  final String emptyTitle;
  final String emptyMessage;
  final String Function(T item) itemTitle;
  final String? Function(T item) itemSubtitle;
  final ValueChanged<T> onTap;
  final String query;

  /// مطابقة بحث اختيارية؛ الافتراضي مطابقة العنوان والعنوان الفرعي.
  final bool Function(T item, String query)? matches;
  final IconData? trailingIcon;
  final ValueChanged<T>? onTrailing;
  final IconData? itemIcon;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<T>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: EmptyState(
              icon: Icons.error_outline,
              title: 'تعذر تحميل البيانات',
              message: '${snapshot.error}',
            ),
          );
        }
        final items = snapshot.data ?? const [];
        final q = query.trim().toLowerCase();
        final filtered = q.isEmpty
            ? items
            : items.where((item) {
                if (matches != null) return matches!(item, q);
                final hay = '${itemTitle(item)} ${itemSubtitle(item) ?? ''}'
                    .toLowerCase();
                return hay.contains(q);
              }).toList();
        if (filtered.isEmpty) {
          return Center(
            child: EmptyState(
              icon: q.isEmpty ? Icons.inbox_outlined : Icons.search_off,
              title: q.isEmpty ? emptyTitle : 'لا نتائج للبحث',
              message: q.isEmpty ? emptyMessage : 'جرّب كلمة بحث أخرى',
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          itemCount: filtered.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            final item = filtered[i];
            final subtitle = itemSubtitle(item);
            return Card(
              child: ListTile(
                leading: itemIcon == null ? null : Icon(itemIcon),
                title: Text(itemTitle(item)),
                subtitle: subtitle == null || subtitle.isEmpty
                    ? null
                    : Text(subtitle),
                trailing: trailingIcon == null
                    ? const Icon(Icons.chevron_left)
                    : IconButton(
                        icon: Icon(trailingIcon),
                        tooltip: 'إجراءات',
                        onPressed: onTrailing == null
                            ? null
                            : () => onTrailing!(item),
                      ),
                onTap: () => onTap(item),
              ),
            );
          },
        );
      },
    );
  }
}

/// حقل نصي موحّد للنماذج مع حاشية اختيارية.
class FormTextField extends StatelessWidget {
  const FormTextField({
    super.key,
    required this.controller,
    required this.label,
    this.validator,
    this.keyboardType,
    this.maxLines = 1,
    this.hint,
    this.suffixText,
  });

  final TextEditingController controller;
  final String label;
  final String? Function(String?)? validator;
  final TextInputType? keyboardType;
  final int maxLines;
  final String? hint;
  final String? suffixText;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        validator: validator,
        keyboardType: keyboardType,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          suffixText: suffixText,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}
