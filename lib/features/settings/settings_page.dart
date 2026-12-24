import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sync_settings.dart';
import '../../app/theme_controller.dart';
import '../../data/app_database.dart';
import '../../data/backup_service.dart';
import '../../sync/sync_client.dart';

/// صفحة الإعدادات: المظهر، المزامنة مع الخادم، النسخ الاحتياطي، والأمان.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.theme,
    required this.syncSettings,
    required this.database,
  });

  final ThemeController theme;
  final SyncSettings syncSettings;
  final AppDatabase database;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const _modes = <(ThemeMode, String, IconData)>[
    (ThemeMode.system, 'حسب الجهاز', Icons.brightness_auto_outlined),
    (ThemeMode.light, 'فاتح', Icons.light_mode_outlined),
    (ThemeMode.dark, 'داكن', Icons.dark_mode_outlined),
  ];

  late final _baseUrl = TextEditingController(
    text: widget.syncSettings.baseUrl,
  );
  late final _apiKey = TextEditingController(text: widget.syncSettings.apiKey);
  bool _autoSync = false;
  bool _busy = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    _autoSync = widget.syncSettings.autoSync;
    _status = widget.syncSettings.lastSyncMessage;
    widget.syncSettings.addListener(_syncStatusChanged);
  }

  void _syncStatusChanged() {
    if (mounted) {
      setState(() => _status = widget.syncSettings.lastSyncMessage);
    }
  }

  @override
  void dispose() {
    widget.syncSettings.removeListener(_syncStatusChanged);
    _baseUrl.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  void _setStatus(String message) {
    if (mounted) setState(() => _status = message);
  }

  Future<void> _saveSync() async {
    await widget.syncSettings.save(
      baseUrl: _baseUrl.text,
      apiKey: _apiKey.text,
      autoSync: _autoSync,
    );
    _setStatus('حُفظت إعدادات المزامنة على هذا الجهاز');
  }

  Future<void> _checkConnection() async {
    setState(() => _busy = true);
    final client = SyncClient(widget.syncSettings);
    try {
      await _saveSync();
      final result = await client.checkConnection();
      _setStatus(
        result.ok
            ? 'نجح الاتصال: ${result.message}'
            : 'فشل الاتصال: ${result.message}',
      );
    } catch (e) {
      _setStatus('فشل فحص الاتصال: $e');
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportBackup() async {
    setState(() => _busy = true);
    try {
      final backup = BackupService(widget.database);
      final json = await backup.exportToJson();
      await Clipboard.setData(ClipboardData(text: json));
      _setStatus(
        'نُسخت النسخة الاحتياطية إلى الحافظة (${json.length} حرف). '
        'احفظها في ملف آمن ثم احذفها من الحافظة.',
      );
    } catch (e) {
      _setStatus('تعذر التصدير: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importBackup() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('استيراد نسخة احتياطية'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: controller,
            maxLines: 8,
            decoration: const InputDecoration(
              labelText: 'الصق نص النسخة JSON هنا',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('استيراد'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final decoded = jsonDecode(controller.text);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('النسخة ليست JSON صالحًا');
      }
      final backup = BackupService(widget.database);
      final errors = backup.validateBackup(decoded);
      if (errors.isNotEmpty) {
        _setStatus('نسخة مرفوضة: ${errors.join('، ')}');
        return;
      }
      if (!mounted) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('تأكيد الاستيراد'),
          content: const Text(
            'سيُدمج محتوى النسخة بالمعرفات دون حذف أي سجل حالي. '
            'البيانات المتعارضة ستُحدَّث بقيم النسخة. متابعة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('استيراد'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
      final count = await backup.importBackup(decoded);
      _setStatus('اكتمل الاستيراد: $count صفًا');
    } catch (e) {
      _setStatus('تعذر الاستيراد: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pushToServer() async {
    setState(() => _busy = true);
    final client = SyncClient(widget.syncSettings);
    try {
      await _saveSync();
      final backup = await BackupService(widget.database).exportAll();
      final result = await client.pushBackup(backup);
      _setStatus(
        'رُفعت النسخة إلى الخادم: ${result.imported} صفًا، '
        'revision ${result.serverRevision}'
        '${result.baselineSaved ? '' : '؛ لم يُحفظ baseline لأن إعدادات الخادم تغيرت'}',
      );
    } catch (e) {
      _setStatus('تعذر الرفع إلى الخادم: $e');
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pullFromServer() async {
    setState(() => _busy = true);
    final client = SyncClient(widget.syncSettings);
    try {
      await _saveSync();
      final pulled = await client.pullBackup();
      final remoteBackup = pulled.backup;
      final backup = BackupService(widget.database);
      final errors = backup.validateBackup(remoteBackup);
      if (errors.isNotEmpty) {
        throw FormatException('نسخة الخادم غير صالحة: ${errors.join('، ')}');
      }
      if (!mounted) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('استعادة نسخة من الخادم'),
          content: const Text(
            'سيُدمج محتوى الخادم مع بيانات هذا الجهاز. السجلات ذات المعرف '
            'المتطابق ستُحدَّث بقيم الخادم، ولن تُحذف السجلات المحلية غير '
            'الموجودة على الخادم. إذا كانت بيانات الجهاز أحدث، صدّر نسخة '
            'محلية أولًا. متابعة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('دمج نسخة الخادم'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
      final count = await backup.importBackup(remoteBackup);
      await client.recordPulledBackupApplied(pulled);
      _setStatus(
        'دُمجت نسخة الخادم على الجهاز: $count صفًا؛ '
        'حُفظ baseline عند revision ${pulled.serverRevision}',
      );
    } catch (e) {
      _setStatus('تعذرت الاستعادة من الخادم: $e');
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('المظهر', style: text.titleLarge),
            const SizedBox(height: 8),
            Card(
              child: ValueListenableBuilder<ThemeMode>(
                valueListenable: widget.theme,
                builder: (context, current, _) => Column(
                  children: [
                    for (final (mode, label, icon) in _modes)
                      ListTile(
                        leading: Icon(icon),
                        title: Text(label),
                        selected: mode == current,
                        trailing: mode == current
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => widget.theme.set(mode),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text('المزامنة مع الخادم', style: text.titleLarge),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _baseUrl,
                      enabled: !_busy,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الخادم',
                        hintText: 'https://your-server.example.com',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _apiKey,
                      obscureText: true,
                      enabled: !_busy,
                      decoration: const InputDecoration(
                        labelText: 'مفتاح API',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('المزامنة التلقائية عند فتح التطبيق'),
                      subtitle: const Text(
                        'عند الفتح تُرفع نسخة كاملة بعد فحص revision. '
                        'إذا كان الخادم غير فارغ ولا يوجد baseline، يتوقف الرفع '
                        'حتى تدمج نسخة الخادم يدويًا. أي تعارض يرفض الرفع؛ لا '
                        'توجد مزامنة تفاضلية.',
                      ),
                      value: _autoSync,
                      onChanged: (v) => setState(() => _autoSync = v),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _busy ? null : _saveSync,
                          icon: const Icon(Icons.save_outlined),
                          label: const Text('حفظ الإعدادات'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _checkConnection,
                          icon: const Icon(Icons.wifi_find_outlined),
                          label: const Text('فحص الاتصال'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _pushToServer,
                          icon: const Icon(Icons.cloud_upload_outlined),
                          label: const Text('رفع نسخة إلى الخادم'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _pullFromServer,
                          icon: const Icon(Icons.cloud_download_outlined),
                          label: const Text('استعادة نسخة من الخادم'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text('النسخ الاحتياطي', style: text.titleLarge),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'تصدير كامل لقاعدة البيانات كملف JSON واحد. '
                      'الاستيراد يدمج بالمعرفات ولا يحذف أي سجل.',
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _busy ? null : _exportBackup,
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('تصدير النسخة'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _importBackup,
                          icon: const Icon(Icons.upload_outlined),
                          label: const Text('استيراد نسخة'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text('الأمان', style: text.titleLarge),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'مفتاح API يُحفظ على الجهاز فقط ويُرسل عبر HTTPS في الإنتاج. '
                  'ملف النسخة الاحتياطية نصي مقروء: احفظه في مكان آمن ولا تشاركه. '
                  'على الخادم: استخدم مفتاحًا قويًا مختلفًا عن مفتاح التطوير، '
                  'وحدّد حجم الطلبات وعدد المحاولات من إعدادات النشر.',
                  style: text.bodyMedium,
                ),
              ),
            ),
            if (_status != null) ...[
              const SizedBox(height: 16),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text(_status!),
                ),
              ),
            ],
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
        ),
      ),
    );
  }
}
