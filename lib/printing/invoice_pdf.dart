import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/money.dart';
import '../core/validators.dart' as v;
import '../data/app_database.dart';

/// إعدادات تظهر في رأس الفاتورة المطبوعة.
class InvoicePrintSettings {
  const InvoicePrintSettings({
    this.companyName = 'التقنية الحديثة',
    this.companySubtitle = 'Modern Technology ERP',
    this.phone,
    this.email,
    this.address,
    this.taxNumber,
    this.currencyLabel = '',
  });

  final String companyName;
  final String companySubtitle;
  final String? phone;
  final String? email;
  final String? address;
  final String? taxNumber;
  final String currencyLabel;
}

/// توليد PDF فاتورة A4 بالعربية (RTL) مع جدول بنود وإجماليات.
/// الخط العربي Tajawal يُحمَّل من أصول التطبيق.
Future<pw.Document> buildInvoicePdf({
  required Invoice invoice,
  required List<InvoiceItem> items,
  InvoicePrintSettings settings = const InvoicePrintSettings(),
}) async {
  final regular = await rootBundle.load('assets/fonts/Tajawal-Regular.ttf');
  final bold = await rootBundle.load('assets/fonts/Tajawal-Bold.ttf');
  final font = pw.Font.ttf(regular.buffer.asByteData());
  final fontBold = pw.Font.ttf(bold.buffer.asByteData());

  final doc = pw.Document(title: 'فاتورة ${invoice.number}');
  final isSale = invoice.kind == 'sale';
  final remaining = invoice.totalMinor - invoice.paidMinor;
  String money(int minor) =>
      '${formatMoney(minor)}${settings.currencyLabel.isEmpty ? '' : ' ${settings.currencyLabel}'}';

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      textDirection: pw.TextDirection.rtl,
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    settings.companyName,
                    style: pw.TextStyle(font: fontBold, fontSize: 20),
                  ),
                  pw.Text(
                    settings.companySubtitle,
                    style: pw.TextStyle(font: font, fontSize: 10),
                  ),
                  if (settings.address != null)
                    pw.Text(
                      settings.address!,
                      style: pw.TextStyle(font: font, fontSize: 10),
                    ),
                  if (settings.phone != null)
                    pw.Text(
                      'جوال: ${settings.phone}',
                      style: pw.TextStyle(font: font, fontSize: 10),
                    ),
                  if (settings.taxNumber != null)
                    pw.Text(
                      'الرقم الضريبي: ${settings.taxNumber}',
                      style: pw.TextStyle(font: font, fontSize: 10),
                    ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    isSale ? 'فاتورة مبيعات' : 'فاتورة مشتريات',
                    style: pw.TextStyle(font: fontBold, fontSize: 18),
                  ),
                  pw.Text(
                    'رقم: ${invoice.number}',
                    style: pw.TextStyle(font: font, fontSize: 12),
                  ),
                  pw.Text(
                    'التاريخ: ${_date(invoice.issuedAt)}',
                    style: pw.TextStyle(font: font, fontSize: 12),
                  ),
                  if (invoice.dueAt != null)
                    pw.Text(
                      'الاستحقاق: ${_date(invoice.dueAt!)}',
                      style: pw.TextStyle(font: font, fontSize: 12),
                    ),
                  pw.Text(
                    'الحالة: ${_statusLabel(invoice)}',
                    style: pw.TextStyle(font: font, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Divider(),
          pw.SizedBox(height: 8),
          pw.Text(
            isSale
                ? 'عميل: ${invoice.partyName}'
                : 'مورد: ${invoice.partyName}',
            style: pw.TextStyle(font: fontBold, fontSize: 13),
          ),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              font: fontBold,
              color: PdfColors.white,
              fontSize: 11,
            ),
            cellStyle: pw.TextStyle(font: font, fontSize: 11),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.blueGrey800,
            ),
            headers: ['البند', 'الوحدة', 'الكمية', 'السعر', 'الإجمالي'],
            data: [
              for (final item in items)
                [
                  item.name,
                  item.unit,
                  v.formatQuantity(item.quantityMilli),
                  money(item.unitPriceMinor),
                  money(item.lineTotalMinor),
                ],
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Align(
            alignment: pw.Alignment.centerLeft,
            child: pw.Container(
              width: 220,
              child: pw.Column(
                children: [
                  _row(font, 'المجموع الفرعي', money(invoice.subtotalMinor)),
                  if (invoice.discountMinor != 0)
                    _row(font, 'الخصم', money(invoice.discountMinor)),
                  if (invoice.taxMinor != 0)
                    _row(font, 'الضريبة', money(invoice.taxMinor)),
                  pw.Divider(),
                  _row(fontBold, 'الإجمالي', money(invoice.totalMinor)),
                  _row(font, 'المدفوع', money(invoice.paidMinor)),
                  _row(fontBold, 'المتبقي', money(remaining)),
                ],
              ),
            ),
          ),
          if (invoice.notes != null && invoice.notes!.isNotEmpty) ...[
            pw.SizedBox(height: 12),
            pw.Text(
              'ملاحظات: ${invoice.notes}',
              style: pw.TextStyle(font: font, fontSize: 11),
            ),
          ],
          pw.Spacer(),
          pw.Center(
            child: pw.Text(
              'شكرًا لتعاملكم مع ${settings.companyName}',
              style: pw.TextStyle(font: font, fontSize: 11),
            ),
          ),
        ],
      ),
    ),
  );
  return doc;
}

pw.Widget _row(pw.Font font, String label, String value) {
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: pw.TextStyle(font: font, fontSize: 12)),
        pw.Text(value, style: pw.TextStyle(font: font, fontSize: 12)),
      ],
    ),
  );
}

String _date(DateTime d) =>
    '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

String _statusLabel(Invoice invoice) {
  if (invoice.cancelledAt != null) return 'ملغاة';
  return switch (invoice.status) {
    'paid' => 'مدفوعة',
    'partial' => 'مدفوعة جزئيًا',
    _ => 'مفتوحة',
  };
}
