import 'package:material_ui/material_ui.dart';

class QuickItemSuggestion {
  const QuickItemSuggestion({
    required this.id,
    required this.name,
    required this.lastPriceCents,
  });

  final String id;
  final String name;
  final int lastPriceCents;
}

class AutoSaveItemField extends StatelessWidget {
  const AutoSaveItemField({
    super.key,
    required this.items,
    required this.onSelectedOrCreated,
    required this.findOrCreate,
    this.label = 'Ø§Ø³Ù… Ø§Ù„ØµÙ†Ù / Ø§Ù„Ø®Ø¯Ù…Ø©',
  });

  final List<QuickItemSuggestion> items;
  final String label;
  final Future<QuickItemSuggestion> Function(String name) findOrCreate;
  final void Function(QuickItemSuggestion item) onSelectedOrCreated;

  @override
  Widget build(BuildContext context) {
    return Autocomplete<QuickItemSuggestion>(
      displayStringForOption: (opt) => opt.name,
      optionsBuilder: (text) {
        final q = text.text.trim().toLowerCase();
        if (q.isEmpty) return items.take(8);
        return items.where((i) => i.name.toLowerCase().contains(q));
      },
      onSelected: onSelectedOrCreated,
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
        return TextField(
          controller: controller,
          focusNode: focusNode,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: label,
            hintText: 'Ø§ÙƒØªØ¨ Ù…Ø«Ù„Ø§Ù‹: Ø¥Ù†ÙØ±ØªØ± 5.5kW Ø£Ùˆ Ù‚Ø§Ø·Ø¹ 63A',
            suffixIcon: IconButton(
              tooltip: 'Ø¥Ø¶Ø§ÙØ© / Ø­ÙØ¸ ØªÙ„Ù‚Ø§Ø¦ÙŠ',
              icon: const Icon(Icons.add_circle_outline),
              onPressed: () async {
                final name = controller.text.trim();
                if (name.isEmpty) return;
                final saved = await findOrCreate(name);
                onSelectedOrCreated(saved);
                controller.clear();
              },
            ),
          ),
          onSubmitted: (raw) async {
            final name = raw.trim();
            if (name.isEmpty) return;
            final saved = await findOrCreate(name);
            onSelectedOrCreated(saved);
            controller.clear();
          },
        );
      },
    );
  }
}
