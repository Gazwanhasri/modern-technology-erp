import 'package:material_ui/material_ui.dart';
import 'currency_service.dart';

/// Displays a USD amount alongside its exact LBP equivalent using integer math.
class DualCurrencyBadge extends StatelessWidget {
  const DualCurrencyBadge({
    super.key,
    required this.usdCents,
    required this.rateLbpPerUsd,
    this.compact = false,
  });

  final int usdCents;
  final int rateLbpPerUsd;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final usdText = CurrencyService.formatUsd(usdCents);
    final lbpText = CurrencyService.formatLbp(
      CurrencyService.usdCentsToLbp(usdCents, rateLbpPerUsd),
    );

    if (compact) {
      return Text(
        '$usdText  •  $lbpText',
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            usdText,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: scheme.onPrimaryContainer,
            ),
          ),
          Text(
            lbpText,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
