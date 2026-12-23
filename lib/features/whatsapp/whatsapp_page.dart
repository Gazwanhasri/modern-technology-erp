import 'package:material_ui/material_ui.dart';

import '../../data/app_database.dart';
import '../../data/messaging_repository.dart';
import '../../shared/entity_list.dart';
import '../../whatsapp/launcher.dart';

/// صفحة WhatsApp: قوالب رسائل جاهزة، إرسال عبر رابط wa.me الرسمي،
/// وسجل بكل الرسائل المفتوحة من النظام. الإرسال التلقائي عبر
/// WhatsApp Business API يتطلب حساب Meta لاحقًا (المرحلة 8).
class WhatsAppPage extends StatefulWidget {
  const WhatsAppPage({super.key, required this.messaging});

  final MessagingRepository messaging;

  @override
  State<WhatsAppPage> createState() => _WhatsAppPageState();
}

class _WhatsAppPageState extends State<WhatsAppPage> {
  @override
  void initState() {
    super.initState();
    widget.messaging.ensureDefaultTemplates();
  }

  @override
  Widget build(BuildContext context) {
    return EntityListScaffold(
      title: 'WhatsApp',
      icon: Icons.chat_outlined,
      searchHint: 'بحث في القوالب…',
      emptyMessage: 'أنشئ أول قالب رسالة للبدء.',
      onAdd: () => _showTemplateForm(context),
      trailingActions: [
        IconButton(
          tooltip: 'سجل المراسلات',
          icon: const Icon(Icons.history_outlined),
          onPressed: () => _showLog(context),
        ),
        IconButton(
          tooltip: 'رسالة سريعة',
          icon: const Icon(Icons.send_outlined),
          onPressed: () => _showQuickSend(context),
        ),
      ],
      body: (query) => EntityStreamList<MessageTemplate>(
        stream: widget.messaging.watchTemplates(),
        query: query,
        emptyTitle: 'لا توجد قوالب بعد',
        emptyMessage: 'أنشئ أول قالب رسالة للبدء.',
        itemIcon: Icons.chat_outlined,
        itemTitle: (t) => t.name,
        itemSubtitle: (t) => t.body.replaceAll('\n', ' '),
        matches: (t, q) =>
            '${t.name} ${t.body} ${t.category}'.toLowerCase().contains(q),
        onTap: (t) => _showTemplateActions(context, t),
        trailingIcon: Icons.delete_outline,
        onTrailing: (t) => _confirmArchive(context, t),
      ),
    );
  }

  Future<void> _showTemplateForm(
    BuildContext context, {
    MessageTemplate? existing,
  }) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final body = TextEditingController(text: existing?.body ?? '');
    final category = TextEditingController(text: existing?.category ?? 'عام');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'قالب جديد' : 'تحرير قالب'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'اسم القالب *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: category,
                decoration: const InputDecoration(
                  labelText: 'التصنيف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: body,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'نص الرسالة *',
                  hintText: 'يمكن استخدام {name} و{total} و{number}',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (name.text.trim().isEmpty || body.text.trim().isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('الاسم والنص مطلوبان')));
      }
      return;
    }
    final draft = MessageTemplateDraft(
      name: name.text,
      body: body.text,
      category: category.text,
    );
    if (existing == null) {
      await widget.messaging.createTemplate(draft);
    } else {
      await widget.messaging.updateTemplate(existing.id, draft);
    }
  }

  Future<void> _confirmArchive(BuildContext context, MessageTemplate t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('أرشفة قالب «${t.name}»؟'),
        content: const Text('سيُخفى القالب من القائمة.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('أرشفة'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await widget.messaging.archiveTemplate(t.id);
    }
  }

  Future<void> _showTemplateActions(
    BuildContext context,
    MessageTemplate t,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.name, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(t.body),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.send_outlined),
              label: const Text('إرسال عبر WhatsApp'),
              onPressed: () {
                Navigator.pop(context);
                _showQuickSend(context, template: t);
              },
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.edit_outlined),
              label: const Text('تحرير القالب'),
              onPressed: () {
                Navigator.pop(context);
                _showTemplateForm(context, existing: t);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showQuickSend(
    BuildContext context, {
    MessageTemplate? template,
  }) async {
    final phone = TextEditingController();
    final name = TextEditingController();
    final body = TextEditingController(text: template?.body ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          template == null ? 'رسالة سريعة' : 'إرسال: ${template.name}',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'رقم الهاتف *',
                  hintText: 'مثال: 0771234567 أو +967771234567',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'اسم المستلم',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: body,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'نص الرسالة *',
                  border: OutlineInputBorder(),
                ),
              ),
              if (template != null)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'استبدل {name} و{total} و{number} بالقيم قبل الإرسال.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('فتح WhatsApp'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final normalized = normalizePhone(phone.text);
    if (normalized == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('رقم الهاتف غير صالح')));
      }
      return;
    }
    if (body.text.trim().isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('نص الرسالة فارغ')));
      }
      return;
    }
    final opened = await openExternal(whatsappUri(normalized, body.text));
    if (!opened) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح WhatsApp على هذا الجهاز')),
        );
      }
      return;
    }
    await widget.messaging.logMessage(
      MessageLogDraft(
        templateId: template?.id,
        recipientName: name.text,
        recipientPhone: normalized,
        body: body.text,
      ),
    );
  }

  Future<void> _showLog(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'سجل المراسلات',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: EntityStreamList<MessageLogData>(
                stream: widget.messaging.watchLog(),
                emptyTitle: 'السجل فارغ',
                emptyMessage: 'الرسائل المفتوحة من النظام ستظهر هنا.',
                itemIcon: Icons.chat_outlined,
                itemTitle: (m) =>
                    '${m.recipientName ?? 'بدون اسم'} · ${m.recipientPhone}',
                itemSubtitle: (m) => m.body.replaceAll('\n', ' '),
                onTap: (_) {},
              ),
            ),
          ],
        ),
      ),
    );
  }
}
