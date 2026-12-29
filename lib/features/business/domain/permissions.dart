import '../../../core/firebase/firestore_paths.dart';

/// Role checks that mirror the helper functions in firestore.rules.
/// The UI uses these to hide actions; the rules are what actually enforce them.
extension RolePermissions on String? {
  /// owner, admin, accountant, staff
  bool get canWrite =>
      this == Roles.owner ||
      this == Roles.admin ||
      this == Roles.accountant ||
      this == Roles.staff;

  /// owner, admin, accountant
  bool get isAccountant =>
      this == Roles.owner || this == Roles.admin || this == Roles.accountant;

  /// owner, admin
  bool get isAdmin => this == Roles.owner || this == Roles.admin;
}
