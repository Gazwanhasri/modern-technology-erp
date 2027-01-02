String projectStatusLabel(String status) => switch (status) {
  'active' => 'قيد التنفيذ',
  'onHold' => 'متوقف',
  'completed' => 'مكتمل',
  'cancelled' => 'ملغى',
  _ => 'مخطط',
};
