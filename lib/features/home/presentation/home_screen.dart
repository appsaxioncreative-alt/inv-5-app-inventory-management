import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../../core/router/routes.dart';
import '../../../core/utils/financial_year.dart';
import '../../../core/utils/money.dart';
import '../../auth/data/auth_repository.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/permissions.dart';
import '../../capital_screen/capital_screen.dart';
import '../../sales/data/sale_repository.dart';
import '../../sales/domain/sale.dart';
import '../../stock/data/stock_repository.dart';

/// Money put in by people through purchases. Cancelled purchases are marked
/// 'reversed', so they drop out of this total.
final _contributedCapitalProvider = StreamProvider.autoDispose<int>(
      (ref) => FirebaseFirestore.instance
      .collection(FirestorePaths.capitalEntries)
      .where('status', isEqualTo: 'active')
      .snapshots()
      .map((s) => s.docs.fold<int>(
    0,
        (total, d) => total + ((d.data()['amountPaise'] as num?)?.toInt() ?? 0),
  )),
);

/// First name of the logged-in user from members/{uid}, falling back to the
/// part of the email before '@'.
final _userNameProvider = StreamProvider.autoDispose<String?>((ref) {
  final user = ref.watch(authRepositoryProvider).currentUser;
  if (user == null) return Stream.value(null);
  return FirebaseFirestore.instance
      .collection('members')
      .doc(user.uid)
      .snapshots()
      .map((s) {
    final name = (s.data()?['name'] as String?)?.trim() ?? '';
    if (name.isNotEmpty) return name.split(' ').first;
    return (s.data()?['email'] as String?)?.split('@').first;
  });
});

/// Dashboard. Expenses stay at zero until expense tracking exists (Phase 7).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final business = ref.watch(activeBusinessProvider).valueOrNull;
    final inventoryValue = ref.watch(inventoryValueProvider);
    final overview = ref.watch(salesOverviewProvider);
    final canWrite = ref.watch(currentRoleProvider).valueOrNull.canWrite;
    final contributed = ref.watch(_contributedCapitalProvider).valueOrNull;
    final name = ref.watch(_userNameProvider).valueOrNull;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final fy = business == null
        ? null
        : FinancialYear.forDate(now, business.financialYearStartMonth);
    final greeting = now.hour < 12
        ? 'Good morning'
        : now.hour < 17
        ? 'Good afternoon'
        : 'Good evening';

    return Scaffold(
      appBar: AppBar(title: Text(business?.name ?? 'Business Manager')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          // Greeting and total capital.
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [scheme.primaryContainer, scheme.tertiaryContainer],
              ),
              borderRadius: BorderRadius.circular(28),
            ),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name == null ? '$greeting 👋' : '$greeting, $name 👋',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  fy == null ? 'Business Overview' : 'FY ${fy.label}',
                  style: TextStyle(color: scheme.onPrimaryContainer),
                ),
                const SizedBox(height: 16),
                _StatCard(
                  label: 'Total Capital',
                  icon: Icons.account_balance_wallet_outlined,
                  value: business == null || contributed == null
                      ? '—'
                      : Money.format(
                      business.openingCapitalPaise + contributed),
                  onTap: () =>
                      Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute<void>(
                            builder: (_) => const CapitalScreen()),
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _Section(
            title: 'Today',
            icon: Icons.today_outlined,
            child: _pair(
              _StatCard(
                label: 'Sales',
                icon: Icons.trending_up,
                value: Money.format(overview.today.salesPaise),
              ),
              _StatCard(
                label: 'Profit',
                icon: Icons.savings_outlined,
                value: Money.format(overview.today.profitPaise),
                color: _profitColor(context, overview.today.profitPaise),
              ),
            ),
          ),
          _Section(
            title: 'This month',
            icon: Icons.calendar_month_outlined,
            child: _pair(
              _StatCard(
                label: 'Sales',
                icon: Icons.trending_up,
                value: Money.format(overview.month.salesPaise),
              ),
              _StatCard(
                label: 'Profit',
                icon: Icons.savings_outlined,
                value: Money.format(overview.month.profitPaise),
                color: _profitColor(context, overview.month.profitPaise),
              ),
            ),
          ),
          _Section(
            title: 'Stock',
            icon: Icons.inventory_2_outlined,
            child: _StatCard(
              label: 'Inventory Value',
              icon: Icons.warehouse_outlined,
              value: Money.format(inventoryValue),
            ),
          ),
          _Section(
            title: 'Quick Actions',
            icon: Icons.bolt_outlined,
            child: LayoutBuilder(
              builder: (context, box) {
                final width = (box.maxWidth - 20) / 3;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final action in [
                      _QuickAction(
                        icon: Icons.shopping_cart_outlined,
                        label: 'Purchase',
                        onPressed: canWrite
                            ? () => context.push(Routes.purchaseNew)
                            : null,
                      ),
                      _QuickAction(
                        icon: Icons.precision_manufacturing_outlined,
                        label: 'Produce',
                        onPressed: canWrite
                            ? () => context.push(Routes.productionNew)
                            : null,
                      ),
                      _QuickAction(
                        icon: Icons.point_of_sale,
                        label: 'Sell',
                        onPressed: canWrite
                            ? () => context.push(Routes.saleNew,
                            extra: SaleChannel.sale)
                            : null,
                      ),
                      _QuickAction(
                        icon: Icons.local_shipping_outlined,
                        label: 'Delivery',
                        onPressed: canWrite
                            ? () => context.push(Routes.saleNew,
                            extra: SaleChannel.delivery)
                            : null,
                      ),
                      const _QuickAction(
                          icon: Icons.payments_outlined, label: 'Expense'),
                    ])
                      SizedBox(width: width, child: action),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _pair(Widget left, Widget right) => Row(
    children: [
      Expanded(child: left),
      const SizedBox(width: 10),
      Expanded(child: right),
    ],
  );

  Color? _profitColor(BuildContext context, int paise) {
    if (paise == 0) return null;
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (paise < 0) return Theme.of(context).colorScheme.error;
    return dark ? Colors.green.shade300 : Colors.green.shade700;
  }
}

/// A titled, rounded container for one part of the dashboard.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.icon,
    required this.child,
  });
  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Text(title,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    this.color,
    this.onTap,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 16, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 6),
                        Flexible(
                          child:
                          Text(label, style: theme.textTheme.bodySmall),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        value,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null) const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, this.onPressed});
  final IconData icon;
  final String label;

  /// Null = disabled (module not built yet, or the role cannot write).
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = onPressed != null;
    final color = enabled ? scheme.onSecondaryContainer : scheme.outline;

    return Material(
      color: enabled ? scheme.secondaryContainer : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          child: Column(
            children: [
              Icon(icon, color: color),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}