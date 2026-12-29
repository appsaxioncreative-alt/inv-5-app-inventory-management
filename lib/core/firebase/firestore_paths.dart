/// Central place for Firestore collection names so they are never typed twice.
///
/// This app serves ONE firm, so every collection is at the root:
///
///   business/main                  -> profile, GSTIN, opening capital
///   members/{uid}                  -> email, role (owner|admin|accountant|staff|viewer)
///   invites/{emailLowercase}       -> pending team invite
///   users/{uid}                    -> access record read by the web app
///   counters, capital_entries, suppliers, customers, items, recipes,
///   purchases, sales, productions, batches, stock_movements,
///   journal_entries, audit_logs, partners, staff
class FirestorePaths {
  FirestorePaths._();

  static const users = 'users';
  static const business = 'business';

  /// ID of the single business document.
  static const businessId = 'main';

  // Root collections
  static const members = 'members';
  static const invites = 'invites';
  static const counters = 'counters';
  static const capitalEntries = 'capital_entries';
  static const suppliers = 'suppliers';
  static const customers = 'customers';
  static const items = 'items';
  static const recipes = 'recipes';
  static const purchases = 'purchases';
  static const sales = 'sales';
  static const productions = 'productions';
  static const batches = 'batches';
  static const stockMovements = 'stock_movements';
  static const journalEntries = 'journal_entries';
  static const auditLogs = 'audit_logs';
  static const partners = 'partners';
  static const staff = 'staff';
}

class Roles {
  Roles._();
  static const owner = 'owner';
  static const admin = 'admin';
  static const accountant = 'accountant';
  static const staff = 'staff';
  static const viewer = 'viewer';

  /// Roles that can be handed out through invites (never 'owner').
  static const assignable = [admin, accountant, staff, viewer];
}
