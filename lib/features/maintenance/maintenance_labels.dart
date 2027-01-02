String maintenanceStatusLabel(String status) => switch (status) {
  'diagnosing' => 'قيد التشخيص',
  'inRepair' => 'قيد الإصلاح',
  'ready' => 'جاهز للتسليم',
  'delivered' => 'تم التسليم',
  'cancelled' => 'ملغى',
  _ => 'مستلم',
};
