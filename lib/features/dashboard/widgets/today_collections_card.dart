import 'package:material_ui/material_ui.dart';

class PendingCollectionItem {
  const PendingCollectionItem({
    required this.customerName,
    required this.phoneE164,
    required this.projectTitle,
    required this.stageTitle,
    required this.amountFormatted,
  });

  final String customerName;
  final String phoneE164;
  final String projectTitle;
  final String stageTitle;
  final String amountFormatted;
}

class TodayCollectionsCard extends StatelessWidget {
  const TodayCollectionsCard({
    super.key,
    required this.items,
    required this.onRemindWhatsApp,
  });

  final List<PendingCollectionItem> items;
  final void Function(PendingCollectionItem item) onRemindWhatsApp;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.payments_outlined, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Ø¯ÙØ¹Ø§Øª Ø¨Ø§Ù†ØªØ¸Ø§Ø± Ø§Ù„ØªØ­ØµÙŠÙ„',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Chip(label: Text('${items.length}')),
              ],
            ),
            const SizedBox(height: 8),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Ù„Ø§ ØªÙˆØ¬Ø¯ Ø¯ÙØ¹Ø§Øª Ù…Ø³ØªØ­Ù‚Ø© Ø­Ø§Ù„ÙŠØ§Ù‹.'),
              )
            else
              for (final item in items.take(5))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${item.customerName} â€¢ ${item.amountFormatted}'),
                  subtitle: Text('${item.projectTitle} â€” ${item.stageTitle}'),
                  trailing: IconButton(
                    tooltip: 'Ø¥Ø±Ø³Ø§Ù„ ØªØ°ÙƒÙŠØ± ÙˆØ§ØªØ³Ø§Ø¨',
                    icon: const Icon(Icons.chat_outlined),
                    onPressed: () => onRemindWhatsApp(item),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
