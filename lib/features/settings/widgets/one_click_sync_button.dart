import 'package:material_ui/material_ui.dart';
import '../../../app/sync_settings.dart';
import '../../../data/app_database.dart';
import '../../../sync/one_click_sync_service.dart';

class OneClickSyncButton extends StatefulWidget {
  const OneClickSyncButton({
    super.key,
    required this.database,
    required this.syncSettings,
    this.beforeSync,
    this.onStatus,
    this.compact = false,
  });

  final AppDatabase database;
  final SyncSettings syncSettings;
  final Future<bool> Function()? beforeSync;
  final void Function(String message)? onStatus;
  final bool compact;

  @override
  State<OneClickSyncButton> createState() => _OneClickSyncButtonState();
}

class _OneClickSyncButtonState extends State<OneClickSyncButton> {
  bool _running = false;
  String _label = 'Ù…Ø²Ø§Ù…Ù†Ø© Ø§Ù„Ø¢Ù†';

  Future<void> _run() async {
    if (_running) return;
    setState(() {
      _running = true;
      _label = 'Ø¬Ø§Ø±ÙŠ Ø§Ù„ØªØ­Ø¶ÙŠØ±...';
    });

    final service = OneClickSyncService(
      database: widget.database,
      syncSettings: widget.syncSettings,
    );

    try {
      if (widget.beforeSync != null && !await widget.beforeSync!()) {
        return;
      }

      final result = await service.syncNow(
        onProgress: (_, msg) {
          if (!mounted) return;
          setState(() => _label = msg);
          widget.onStatus?.call(msg);
        },
        confirmInitialMerge: (rev) async {
          if (!mounted) return false;
          final approved = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Ø£ÙˆÙ„ Ù…Ø²Ø§Ù…Ù†Ø© Ù…Ø¹ Ø§Ù„Ø®Ø§Ø¯Ù…'),
              content: Text(
                'Ø§Ù„Ø®Ø§Ø¯Ù… ÙŠØ­ØªÙˆÙŠ Ø¨ÙŠØ§Ù†Ø§Øª Ø­Ø§Ù„ÙŠØ© (revision $rev). '
                'Ø³ØªÙØ¯Ù…Ø¬ Ù…Ø¹ Ù‡Ø°Ø§ Ø§Ù„Ø¬Ù‡Ø§Ø² Ø£ÙˆÙ„Ø§Ù‹ Ø¯ÙˆÙ† Ø­Ø°Ù Ø§Ù„Ø³Ø¬Ù„Ø§Øª Ø§Ù„Ù…Ø­Ù„ÙŠØ©ØŒ Ø«Ù… ØªÙØ±ÙØ¹ '
                'Ø¨ÙŠØ§Ù†Ø§Øª Ø§Ù„Ø¬Ù‡Ø§Ø² Ø§Ù„Ù…ÙˆØ­Ù‘Ø¯Ø©. Ù…ØªØ§Ø¨Ø¹Ø©ØŸ',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Ø¥Ù„ØºØ§Ø¡'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Ø¨Ø¯Ø¡ Ø§Ù„Ù…Ø²Ø§Ù…Ù†Ø©'),
                ),
              ],
            ),
          );
          return approved == true;
        },
      );

      final message = result.cancelled
          ? result.summary
          : 'ØªÙ…Øª Ø§Ù„Ù…Ø²Ø§Ù…Ù†Ø© Ø¨Ù†Ø¬Ø§Ø­: ${result.summary}';
      widget.onStatus?.call(message);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } catch (e) {
      final message = 'ØªØ¹Ø°Ø±Øª Ø§Ù„Ù…Ø²Ø§Ù…Ù†Ø©: $e';
      widget.onStatus?.call(message);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } finally {
      service.close();
      if (mounted) {
        setState(() {
          _running = false;
          _label = 'Ù…Ø²Ø§Ù…Ù†Ø© Ø§Ù„Ø¢Ù†';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.compact) {
      return IconButton(
        tooltip: _label,
        onPressed: _running ? null : _run,
        icon: _running
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.sync),
      );
    }

    return FilledButton.icon(
      onPressed: _running ? null : _run,
      icon: _running
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.sync),
      label: Text(_label),
    );
  }
}
