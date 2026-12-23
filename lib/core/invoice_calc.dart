/// حسابات الفاتورة بأعداد صحيحة فقط: مبالغ بأصغر وحدة، كميات بالألف.
library;

/// إجمالي بند واحد مع تقريب نصف لأعلى عند وجود كسور.
int lineTotalMinorCalc(int quantityMilli, int unitPriceMinor) =>
    (quantityMilli * unitPriceMinor + 500) ~/ 1000;

/// ضريبة بنسبة مئوية (مثال 15 تعني 15%) على مبلغ بعد الخصم.
int taxOn(int baseMinor, int ratePercent) =>
    (baseMinor * ratePercent + 50) ~/ 100;

/// حالة السداد من الإجمالي والمدفوع.
String paymentStatus(int totalMinor, int paidMinor) {
  if (totalMinor > 0 && paidMinor >= totalMinor) return 'paid';
  if (paidMinor > 0) return 'partial';
  return 'open';
}

/// المتبقي المستحق.
int remainingMinor(int totalMinor, int paidMinor) {
  final r = totalMinor - paidMinor;
  return r < 0 ? 0 : r;
}
