import 'package:material_ui/material_ui.dart';

import '../../app/sync_settings.dart';
import '../../data/report_analysis_service.dart';
import '../../data/reports_repository.dart';

/// بطاقة اختيارية لتحليل مؤشرات الفترة الحالية عبر Gemini من خلال الخادم.
class ReportAnalysisCard extends StatefulWidget {
  const ReportAnalysisCard({
    super.key,
    required this.reports,
    required this.settings,
    required this.range,
  });

  final ReportsRepository reports;
  final SyncSettings settings;
  final ReportRange range;

  @override
  State<ReportAnalysisCard> createState() => _ReportAnalysisCardState();
}

class _ReportAnalysisCardState extends State<ReportAnalysisCard> {
  late final ReportAnalysisService _service = ReportAnalysisService(
    widget.settings,
  );
  bool _loading = false;
  ReportAnalysisResult? _result;
  String? _error;

  @override
  void didUpdateWidget(covariant ReportAnalysisCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.range != widget.range) {
      _result = null;
      _error = null;
    }
  }

  @override
  void dispose() {
    _service.close();
    super.dispose();
  }

  Future<void> _analyze() async {
    final requestedRange = widget.range;
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });
    try {
      final metrics = await widget.reports.analysisMetrics(requestedRange);
      final result = await _service.analyze(
        range: requestedRange,
        metrics: metrics,
      );
      if (mounted && widget.range == requestedRange) {
        setState(() => _result = result);
      }
    } catch (error) {
      if (!mounted || widget.range != requestedRange) return;
      setState(() {
        _error = error is ReportAnalysisException
            ? error.message
            : 'تعذر تحليل التقرير؛ حاول مرة أخرى.';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final configured = widget.settings.isConfigured;
    return Card(
      color: colors.surfaceContainerLowest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('تحليل ذكي للتقرير', style: text.titleMedium),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Gemini',
                    style: text.labelMedium?.copyWith(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'احصل على ملخص وملاحظات عملية للفترة: ${widget.range.label}.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'عند الضغط، تُرسل مؤشرات رقمية مجمعة فقط إلى خادمك ثم Gemini؛ '
              'لا تُرسل أسماء العملاء أو الموردين أو تفاصيل الفواتير.',
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
            if (!configured) ...[
              const SizedBox(height: 8),
              Text(
                'للتفعيل، اضبط عنوان HTTPS ومفتاح API من الإعدادات. '
                'مفتاح Gemini يبقى على الخادم ولا يوضع في التطبيق.',
                style: text.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.icon(
                onPressed: configured && !_loading ? _analyze : null,
                icon: _loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome),
                label: Text(_loading ? 'جارٍ التحليل…' : 'تحليل التقرير'),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: text.bodyMedium?.copyWith(color: colors.error),
              ),
            ],
            if (_result != null) ...[
              const Divider(height: 24),
              Text(_result!.summary, style: text.bodyLarge),
              for (final insight in _result!.insights) ...[
                const SizedBox(height: 10),
                _InsightTile(insight: insight),
              ],
              const SizedBox(height: 8),
              Text(
                'التحليل آلي ومساعد؛ تحقّق من الأرقام قبل اتخاذ القرار.',
                style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InsightTile extends StatelessWidget {
  const _InsightTile({required this.insight});

  final ReportAnalysisInsight insight;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final (label, tint) = switch (insight.priority) {
      'high' => ('أولوية عالية', colors.error),
      'medium' => ('أولوية متوسطة', colors.tertiary),
      _ => ('ملاحظة', colors.primary),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(insight.title, style: text.titleSmall)),
              Text(label, style: text.labelSmall?.copyWith(color: tint)),
            ],
          ),
          const SizedBox(height: 4),
          Text(insight.evidence, style: text.bodySmall),
          const SizedBox(height: 4),
          Text(
            'إجراء مقترح: ${insight.recommendation}',
            style: text.bodySmall?.copyWith(fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}
