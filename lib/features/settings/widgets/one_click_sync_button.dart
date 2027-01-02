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
  String _label = 'مزامنة الآن';

  Future<void> _run() async {
    if (_running) return;
    setState(() {
      _running = true;
      _label = 'جاري التحضير...';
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
        confirmMerge: (rev) async {
          if (!mounted) return false;
          final approved = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('مراجعة دمج بيانات الخادم'),
              content: Text(
                'توجد نسخة أحدث أو أول نسخة من الخادم (revision $rev). '
                'قد تستبدل بيانات الخادم قيماً محلية للسجلات ذات المعرف نفسه. '
                'راجع التغييرات قبل المتابعة. هل تريد الدمج والرفع؟',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('إلغاء'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('بدء المزامنة'),
                ),
              ],
            ),
          );
          return approved == true;
        },
      );

      final message = result.cancelled
          ? result.summary
          : 'تمت المزامنة بنجاح: ${result.summary}';
      widget.onStatus?.call(message);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (e) {
      final message = 'تعذرت المزامنة: $e';
      widget.onStatus?.call(message);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      service.close();
      if (mounted) {
        setState(() {
          _running = false;
          _label = 'مزامنة الآن';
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
