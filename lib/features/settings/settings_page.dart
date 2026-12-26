import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sync_settings.dart';
import '../../app/theme_controller.dart';
import '../../data/app_database.dart';
import '../../data/auto_backup_service.dart';
import '../../data/backup_encryption_service.dart';
import '../../data/backup_service.dart';
import '../../data/diagnostic_analysis_service.dart';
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
  bool _autoBackupEnabled = false;
  DateTime? _autoBackupLastRun;
  int _autoBackupCount = 0;
  List<_DiagnosticFinding>? _diagnosticFindings;
  DiagnosticAnalysis? _diagnosticAnalysis;
  String? _diagnosticAnalysisError;

  @override
  void initState() {
    super.initState();
    _autoSync = widget.syncSettings.autoSync;
    _status = widget.syncSettings.lastSyncMessage;
    widget.syncSettings.addListener(_syncStatusChanged);
    _loadAutoBackupState();
  }

  Future<void> _loadAutoBackupState() async {
    final service = AutoBackupService(database: widget.database);
    if (!service.isSupported) return;
    try {
      final enabled = await service.isEnabled();
      final lastRun = await service.lastRun();
      final count = (await service.listBackups()).length;
      if (!mounted) return;
      setState(() {
        _autoBackupEnabled = enabled;
        _autoBackupLastRun = lastRun;
        _autoBackupCount = count;
      });
    } catch (_) {
      // حالة النسخ الآلي اختيارية؛ فشل قراءتها لا يعطل الصفحة.
    }
  }

  Future<void> _toggleAutoBackup(bool value) async {
    final service = AutoBackupService(database: widget.database);
    if (!value) {
      setState(() => _busy = true);
      try {
        await service.disable();
        if (mounted) {
          setState(() {
            _autoBackupEnabled = false;
            _autoBackupLastRun = null;
          });
        }
        _setStatus('أُوقف النسخ الآلي وحُذفت عبارة المرور المحفوظة.');
      } catch (e) {
        _setStatus('تعذر إيقاف النسخ الآلي: $e');
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }
    final password = await _askBackupPassword(exporting: true);
    if (password == null) return;
    setState(() => _busy = true);
    try {
      await service.enable(password);
      await service.createBackupNow();
      await _loadAutoBackupState();
      _setStatus(
        'فُعّل النسخ الآلي المشفّر؛ تُحفظ نسخة يومية مع الاحتفاظ بآخر '
        '${AutoBackupService.keepLast} نسخة.',
      );
    } catch (e) {
      _setStatus('تعذر تفعيل النسخ الآلي: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createAutoBackupNow() async {
    final service = AutoBackupService(database: widget.database);
    setState(() => _busy = true);
    try {
      final path = await service.createBackupNow();
      await _loadAutoBackupState();
      _setStatus('أُنشئت نسخة آلية مشفرة: $path');
    } catch (e) {
      _setStatus('تعذر إنشاء النسخة الآلية: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _syncStatusChanged() {
    if (mounted) {
      setState(() => _status = widget.syncSettings.lastSyncMessage);
    }
  }

  String _formatBackupTime(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}';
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

  Future<bool> _saveSync() async {
    try {
      await widget.syncSettings.save(
        baseUrl: _baseUrl.text,
        apiKey: _apiKey.text,
        autoSync: _autoSync,
      );
      _setStatus('حُفظت إعدادات المزامنة على هذا الجهاز');
      return true;
    } catch (e) {
      _setStatus('تعذر حفظ إعدادات المزامنة: $e');
      return false;
    }
  }

  Future<String?> _askBackupPassword({required bool exporting}) async {
    final password = TextEditingController();
    final confirmation = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(exporting ? 'تشفير النسخة الاحتياطية' : 'كلمة مرور النسخة'),
        content: SizedBox(
          width: 420,
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: password,
                  autofocus: true,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'عبارة المرور',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final text = value ?? '';
                    if (text.isEmpty) return 'أدخل عبارة المرور';
                    if (exporting &&
                        (text.runes.length <
                                BackupEncryptionService.minimumPasswordLength ||
                            text.trim().runes.length <
                                BackupEncryptionService
                                    .minimumPasswordLength)) {
                      return 'استخدم 12 محرفًا على الأقل';
                    }
                    return null;
                  },
                ),
                if (exporting) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: confirmation,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'تأكيد عبارة المرور',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) => value == password.text
                        ? null
                        : 'عبارتا المرور غير متطابقتين',
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'احتفظ بها منفصلة عن ملف النسخة؛ لا يمكن استعادة البيانات دونها.',
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(ctx, true);
              }
            },
            child: Text(exporting ? 'تشفير وتصدير' : 'فك التشفير'),
          ),
        ],
      ),
    );
    final result = accepted == true ? password.text : null;
    password.clear();
    confirmation.clear();
    password.dispose();
    confirmation.dispose();
    return result;
  }

  Future<void> _checkConnection() async {
    setState(() => _busy = true);
    final client = SyncClient(widget.syncSettings);
    try {
      if (!await _saveSync()) return;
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

  Future<void> _runDiagnostics() async {
    setState(() {
      _busy = true;
      _diagnosticAnalysis = null;
      _diagnosticAnalysisError = null;
    });
    final findings = <_DiagnosticFinding>[];
    final settings = widget.syncSettings;
    try {
      try {
        await widget.database.customSelect('SELECT 1').getSingle();
        findings.add(
          const _DiagnosticFinding(
            level: _DiagnosticLevel.success,
            title: 'قاعدة البيانات المحلية',
            detail: 'تعمل. نجح اختبار قراءة فقط دون قراءة سجلات ERP.',
          ),
        );
      } catch (_) {
        findings.add(
          const _DiagnosticFinding(
            level: _DiagnosticLevel.error,
            title: 'قاعدة البيانات المحلية',
            detail: 'تعذر فتح قاعدة البيانات. أعد تشغيل التطبيق، وأنشئ نسخة احتياطية قبل أي إجراء إصلاحي.',
            issue: DiagnosticIssue(
              component: DiagnosticComponent.database,
              code: DiagnosticCode.localDatabaseUnavailable,
              severity: DiagnosticSeverity.error,
            ),
          ),
        );
      }

      findings.add(
        settings.secureStorageAvailable
            ? const _DiagnosticFinding(
                level: _DiagnosticLevel.success,
                title: 'التخزين الآمن',
                detail: 'متاح على هذا الجهاز؛ لم تُقرأ قيمة المفتاح للتقرير.',
              )
            : const _DiagnosticFinding(
                level: _DiagnosticLevel.warning,
                title: 'التخزين الآمن',
                detail: 'غير متاح حاليًا؛ تحقق من إعدادات الجهاز أو HTTPS قبل حفظ مفتاح API.',
                issue: DiagnosticIssue(
                  component: DiagnosticComponent.secureStorage,
                  code: DiagnosticCode.secureStorageUnavailable,
                  severity: DiagnosticSeverity.warning,
                ),
              ),
      );
      findings.add(
        settings.apiKey.isNotEmpty
            ? const _DiagnosticFinding(
                level: _DiagnosticLevel.success,
                title: 'مفتاح API',
                detail: 'موجود على الجهاز؛ لم يُعرض أو يُرسل في فحص التشخيص.',
              )
            : const _DiagnosticFinding(
                level: _DiagnosticLevel.warning,
                title: 'مفتاح API',
                detail: 'غير مضبوط. فحص /health لا يحتاج المفتاح ولا يتحقق من صلاحيته.',
                issue: DiagnosticIssue(
                  component: DiagnosticComponent.apiKey,
                  code: DiagnosticCode.apiKeyMissing,
                  severity: DiagnosticSeverity.warning,
                ),
              ),
      );

      if (_baseUrl.text.trim() != settings.baseUrl) {
        findings.add(
          const _DiagnosticFinding(
            level: _DiagnosticLevel.warning,
            title: 'إعدادات الخادم',
            detail: 'يوجد عنوان غير محفوظ؛ احفظ الإعدادات ثم أعد تشغيل الفحص.',
            issue: DiagnosticIssue(
              component: DiagnosticComponent.serverConfig,
              code: DiagnosticCode.serverConfigUnsaved,
              severity: DiagnosticSeverity.warning,
            ),
          ),
        );
      } else if (settings.normalizedBaseUrl == null) {
        findings.add(
          const _DiagnosticFinding(
            level: _DiagnosticLevel.warning,
            title: 'إعدادات الخادم',
            detail: 'أدخل عنوان HTTPS صالحًا ثم احفظه لإجراء فحص الخادم.',
            issue: DiagnosticIssue(
              component: DiagnosticComponent.serverConfig,
              code: DiagnosticCode.serverUrlInvalid,
              severity: DiagnosticSeverity.warning,
            ),
          ),
        );
      } else {
        findings.add(
          const _DiagnosticFinding(
            level: _DiagnosticLevel.success,
            title: 'إعدادات الخادم',
            detail: 'عنوان HTTPS صالح. لا تُعرض قيمة العنوان في تقرير التشخيص.',
          ),
        );
        final client = SyncClient(settings);
        try {
          final health = await client.checkServerHealth();
          findings.add(
            _DiagnosticFinding(
              level: health.ok
                  ? _DiagnosticLevel.success
                  : _DiagnosticLevel.error,
              title: 'وصول الخادم',
              detail: health.ok
                  ? 'استجاب /health (HTTP ${health.statusCode ?? 200}). هذا لا يؤكد صلاحية المفتاح أو جاهزية المزامنة.'
                  : '${health.message}. راجع عنوان الخادم وحالة تشغيله.',
              issue: _issueForHealth(health),
            ),
          );
        } finally {
          client.close();
        }
      }
    } catch (_) {
      findings.add(
        const _DiagnosticFinding(
          level: _DiagnosticLevel.error,
          title: 'إكمال الفحص',
          detail:
              'تعذر إكمال جميع الفحوص؛ أعد المحاولة. لم تُعرض تفاصيل داخلية.',
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _diagnosticFindings = List.unmodifiable(findings);
          _busy = false;
        });
      }
    }
  }

  DiagnosticIssue? _issueForHealth(SyncHealth health) {
    if (health.ok) return null;
    final status = health.statusCode;
    if (status != null && status >= 400 && status <= 599) {
      return DiagnosticIssue(
        component: DiagnosticComponent.serverConnection,
        code: DiagnosticCode.serverHttpError,
        severity: DiagnosticSeverity.error,
        httpStatus: status,
      );
    }
    return const DiagnosticIssue(
      component: DiagnosticComponent.serverConnection,
      code: DiagnosticCode.serverUnreachable,
      severity: DiagnosticSeverity.error,
    );
  }

  Future<void> _analyzeDiagnosticsWithGemini() async {
    final findings = _diagnosticFindings;
    if (findings == null || !_canSendDiagnosticAnalysis) return;
    final issues = findings
        .map((finding) => finding.issue)
        .whereType<DiagnosticIssue>()
        .toList(growable: false);
    if (issues.isEmpty) return;

    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تحليل آمن باستخدام Gemini'),
        content: const Text(
          'سيُرسل إلى خادمك ثم Gemini عدد قليل من أكواد التشخيص الثابتة، مثل نوع الفحص ورمز HTTP عند وجوده. لن تُرسل رسائل الأخطاء أو عناوين الخادم أو مفاتيح API أو أسماء أو بيانات ERP. لن يبدأ التحليل إلا بعد موافقتك هنا.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('موافقة وتحليل'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;

    final service = DiagnosticAnalysisService(widget.syncSettings);
    setState(() {
      _busy = true;
      _diagnosticAnalysis = null;
      _diagnosticAnalysisError = null;
    });
    try {
      final analysis = await service.analyze(issues);
      if (mounted) setState(() => _diagnosticAnalysis = analysis);
    } on DiagnosticAnalysisException catch (error) {
      if (mounted) setState(() => _diagnosticAnalysisError = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _diagnosticAnalysisError =
              'تعذر إكمال التحليل؛ لم تُعرض تفاصيل داخلية.',
        );
      }
    } finally {
      service.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _canSendDiagnosticAnalysis {
    final settings = widget.syncSettings;
    return settings.isConfigured && _baseUrl.text.trim() == settings.baseUrl;
  }

  bool get _hasDiagnosticIssues =>
      _diagnosticFindings?.any((finding) => finding.issue != null) ?? false;

  Future<void> _exportBackup() async {
    final password = await _askBackupPassword(exporting: true);
    if (password == null) return;
    setState(() => _busy = true);
    try {
      final backup = BackupService(widget.database);
      final json = await BackupEncryptionService().encryptToJson(
        await backup.exportAll(),
        password: password,
      );
      await Clipboard.setData(ClipboardData(text: json));
      _setStatus(
        'نُسخت النسخة المشفرة إلى الحافظة (${json.length} حرف). '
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
    final source = controller.text;
    controller.clear();
    controller.dispose();
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final parsed = jsonDecode(source);
      if (parsed is! Map) {
        throw const FormatException('النسخة ليست JSON صالحًا');
      }
      final envelope = Map<String, dynamic>.from(parsed);
      final encrypted = BackupEncryptionService.isEncryptedEnvelope(envelope);
      late final Map<String, dynamic> decoded;
      if (encrypted) {
        final password = await _askBackupPassword(exporting: false);
        if (password == null) return;
        decoded = await BackupEncryptionService().decryptFromJson(
          source,
          password: password,
        );
      } else {
        decoded = envelope;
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
          content: Text(
            '${encrypted ? 'تم التحقق من النسخة وفك تشفيرها. ' : 'تحذير: هذه نسخة قديمة غير مشفرة؛ يمكن قراءة بياناتها من النص. '}'
            'سيُدمج محتواها بالمعرفات دون حذف أي سجل حالي، '
            'والبيانات المتعارضة ستُحدَّث بقيم النسخة. متابعة؟',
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
      if (!await _saveSync()) return;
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
      if (!await _saveSync()) return;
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
                    const SizedBox(height: 6),
                    Text(
                      'استخدم HTTPS في الخادم العام. يُسمح بـHTTP على localhost '
                      'للتطوير المحلي فقط؛ لا ترسل مفتاح API عبر شبكة غير مشفرة.',
                      style: text.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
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
            Text('تشخيص النظام', style: text.titleLarge),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'فحوص بسيطة لقاعدة البيانات المحلية والتخزين وإعدادات الخادم.',
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'عند التشغيل يُرسل طلب /health فقط؛ لا يُرسل مفتاح API أو بيانات ERP، ولا تُرسل النتائج لأي جهة.',
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _runDiagnostics,
                      icon: const Icon(Icons.health_and_safety_outlined),
                      label: const Text('تشغيل الفحوص'),
                    ),
                    if (_diagnosticFindings == null)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('لم يتم تشغيل أي فحص بعد.'),
                      )
                    else ...[
                      const Divider(height: 24),
                      for (final finding in _diagnosticFindings!)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            switch (finding.level) {
                              _DiagnosticLevel.success =>
                                Icons.check_circle_outline,
                              _DiagnosticLevel.warning =>
                                Icons.warning_amber_outlined,
                              _DiagnosticLevel.error => Icons.error_outline,
                            },
                            color: switch (finding.level) {
                              _DiagnosticLevel.success => Theme.of(
                                context,
                              ).colorScheme.primary,
                              _DiagnosticLevel.warning => Theme.of(
                                context,
                              ).colorScheme.tertiary,
                              _DiagnosticLevel.error => Theme.of(
                                context,
                              ).colorScheme.error,
                            },
                          ),
                          title: Text(finding.title),
                          subtitle: Text(finding.detail),
                        ),
                      if (_hasDiagnosticIssues) ...[
                        const Divider(height: 24),
                        const Text(
                          'يمكن طلب تفسير إضافي من Gemini. لا يعمل تلقائيًا، ويتطلب تأكيدك في الخطوة التالية.',
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: _busy || !_canSendDiagnosticAnalysis
                              ? null
                              : _analyzeDiagnosticsWithGemini,
                          icon: const Icon(Icons.auto_awesome_outlined),
                          label: const Text(
                            'تحليل الرموز المنقحة بواسطة Gemini',
                          ),
                        ),
                        if (!_canSendDiagnosticAnalysis)
                          const Text(
                            'احفظ عنوان HTTPS ومفتاح API أولًا لاستخدام خدمة التحليل على الخادم.',
                          ),
                      ] else ...[
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text('لا توجد مؤشرات تحذير أو خطأ لتحليلها.'),
                        ),
                      ],
                      if (_diagnosticAnalysisError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            _diagnosticAnalysisError!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (_diagnosticAnalysis case final analysis?) ...[
                        const Divider(height: 24),
                        Text(
                          'ملخص Gemini',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(analysis.summary),
                        for (final action in analysis.actions)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.arrow_forward_outlined),
                            title: Text(action.step),
                            subtitle: Text('الأولوية: ${action.priority}'),
                          ),
                        const Text(
                          'اقتراح آلي غير مؤكد؛ راجع الإعدادات يدويًا. لا ينفذ التطبيق إصلاحًا تلقائيًا.',
                        ),
                      ],
                    ],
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
                      'تُصدَّر النسخة محمية افتراضيًا بعبارة مرور؛ احتفظ بها منفصلة '
                      'عن الملف. يقبل التطبيق النسخ القديمة غير المشفرة مع تحذير. '
                      'الاستيراد يدمج بالمعرفات ولا يحذف أي سجل.',
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('النسخ الاحتياطي الآلي المشفّر'),
                      subtitle: Text(
                        _autoBackupEnabled
                            ? 'مفعّل: نسخة يومية في مجلد بيانات التطبيق، مع الاحتفاظ بآخر ${AutoBackupService.keepLast} نسخة. آخر نسخة: ${_autoBackupLastRun == null ? 'لم تُنشأ بعد' : _formatBackupTime(_autoBackupLastRun!)} ($_autoBackupCount نسخة محفوظة).'
                            : 'إنشاء نسخة مشفرة يوميًا تلقائيًا في مجلد بيانات التطبيق مع الاحتفاظ بآخر ${AutoBackupService.keepLast} نسخة.',
                      ),
                      value: _autoBackupEnabled,
                      onChanged: _busy ? null : _toggleAutoBackup,
                    ),
                    if (_autoBackupEnabled)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _createAutoBackupNow,
                          icon: const Icon(Icons.backup_outlined),
                          label: const Text('إنشاء نسخة آلية الآن'),
                        ),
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
                  'مفتاح API يُحفظ في التخزين الآمن للمنصة ويُرسل عبر HTTPS في الإنتاج. '
                  'النسخ المحلية الجديدة مشفرة ومحمية بعبارة مرور؛ لا يمكن استعادتها '
                  'إذا فُقدت العبارة. استيراد النسخة القديمة غير المشفرة يظهر تحذيرًا. '
                  'على الويب استخدم HTTPS أو localhost للتخزين الآمن. على الخادم: '
                  'استخدم مفتاحًا قويًا مختلفًا عن مفتاح التطوير.',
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

enum _DiagnosticLevel { success, warning, error }

class _DiagnosticFinding {
  const _DiagnosticFinding({
    required this.level,
    required this.title,
    required this.detail,
    this.issue,
  });

  final _DiagnosticLevel level;
  final String title;
  final String detail;
  final DiagnosticIssue? issue;
}
