/// Role-based access control (RBAC) for future multi-user / shop expansion.
enum StaffRole {
  owner('مدير / مالك'),
  accountant('محاسب'),
  technician('فني تركيب وصيانة'),
  viewer('عرض فقط');

  const StaffRole(this.labelAr);
  final String labelAr;
}

class StaffPermissions {
  const StaffPermissions(this.role);
  final StaffRole role;

  bool get canViewProfits =>
      role == StaffRole.owner || role == StaffRole.accountant;

  bool get canEditPrices =>
      role == StaffRole.owner || role == StaffRole.accountant;

  bool get canApproveQuotes =>
      role == StaffRole.owner || role == StaffRole.accountant;

  bool get canManageMaintenance =>
      role == StaffRole.owner || role == StaffRole.technician;

  bool get canManageWarranties =>
      role == StaffRole.owner || role == StaffRole.technician;

  bool get canManageSync => role == StaffRole.owner;

  bool get canManageStaff => role == StaffRole.owner;
}
