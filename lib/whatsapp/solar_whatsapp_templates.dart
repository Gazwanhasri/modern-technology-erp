class SolarWhatsAppTemplates {
  static String quotation({
    required String customerName,
    required String quoteNumber,
    required String projectTitle,
    required String totalFormatted,
    required int validDays,
  }) {
    return '''
مرحباً $customerName،
نرسل لك عرض السعر رقم $quoteNumber من التقنية الحديثة:
• العمل: $projectTitle
• الإجمالي: $totalFormatted
• صلاحية العرض: $validDays أيام

للموافقة وتثبيت الموعد، يرجى الرد على هذه الرسالة.
التقنية الحديثة – طاقة شمسية وكهرباء منزلية''';
  }

  static String depositConfirmed({
    required String customerName,
    required String projectTitle,
    required String paidFormatted,
    required String remainingFormatted,
  }) {
    return '''
شكراً لك $customerName،
تم استلام عربون العمل بنجاح:
• المشروع: $projectTitle
• المبلغ المستلم: $paidFormatted
• المتبقي: $remainingFormatted

سنبدأ بالتجهيز والتنسيق معك للتركيب في أقرب وقت.''';
  }

  static String milestoneReminder({
    required String customerName,
    required String projectTitle,
    required String stageTitle,
    required String amountFormatted,
  }) {
    return '''
تحية طيبة $customerName،
تذكير لطيف باستحقاق الدفعة التالية:
• المشروع: $projectTitle
• المرحلة: $stageTitle
• المبلغ المستحق: $amountFormatted

شكراً لتعاونك، وفي حال تم الدفع يرجى تجاهل هذه الرسالة.''';
  }

  static String warrantyCard({
    required String customerName,
    required String deviceLabel,
    required String brandModel,
    required String serialNumber,
    required String expiresDate,
  }) {
    return '''
بطاقة كفالة – التقنية الحديثة
• العميل: $customerName
• الجهاز: $deviceLabel ($brandModel)
• الرقم التسلسلي: $serialNumber
• تنتهي الكفالة بتاريخ: $expiresDate

يرجى الاحتفاظ بهذه الرسالة للرجوع إليها عند أي صيانة.''';
  }

  static String maintenanceCompleted({
    required String customerName,
    required String ticketNumber,
    required String summary,
    required String totalFormatted,
  }) {
    return '''
مرحباً $customerName،
تم إنجاز طلب الصيانة رقم $ticketNumber بنجاح:
• العمل المنفّذ: $summary
• التكلفة: $totalFormatted

نحن جاهزون لأي استفسار أو متابعة.
التقنية الحديثة – طرابلس''';
  }

  static Uri buildWaMeUri({
    required String phoneE164,
    required String message,
  }) {
    final cleanDigits = phoneE164.replaceAll(RegExp(r'[^0-9]'), '');
    return Uri.https('wa.me', '/$cleanDigits', {'text': message});
  }
}
