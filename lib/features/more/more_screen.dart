import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/routes.dart';
import '../../core/utils/date_format.dart';
import '../../core/utils/financial_year.dart';
import '../auth/data/auth_repository.dart';
import '../business/data/business_repository.dart';

typedef _Link = ({
IconData icon,
String title,
String subtitle,
String route,
});

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).valueOrNull;
    final business = ref.watch(activeBusinessProvider).valueOrNull;
    final role = ref.watch(currentRoleProvider).valueOrNull;

    final businessId = ref.watch(businessIdProvider);
    final upiId = ref.watch(businessUpiIdProvider).valueOrNull;

    final isUpiConfigured =
        upiId != null && upiId.trim().isNotEmpty;

    final fy = business == null
        ? null
        : FinancialYear.forDate(
      DateTime.now(),
      business.financialYearStartMonth,
    );

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onHero = scheme.onPrimaryContainer;

    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // Business and signed-in user
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundColor: onHero,
                      foregroundColor: scheme.primaryContainer,
                      child: const Icon(Icons.store_outlined),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        business?.name ?? '-',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: onHero,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  (business != null && business.isGstRegistered)
                      ? 'GSTIN ${business.gstin}'
                      : 'Not GST registered',
                  style: TextStyle(color: onHero),
                ),
                if (fy != null)
                  Text(
                    'FY ${fy.label} (${formatDate(fy.start)} to ${formatDate(fy.end)})',
                    style: TextStyle(color: onHero),
                  ),
                Divider(
                  height: 24,
                  color: onHero.withValues(alpha: 0.25),
                ),
                Text(
                  user?.email ?? 'Unknown',
                  style: TextStyle(color: onHero),
                ),
                Text(
                  'Signed in${role == null ? '' : ' as $role'}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: onHero,
                  ),
                ),
              ],
            ),
          ),

          // UPI setup
          const SizedBox(height: 22),
          Text(
            'Payment settings',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),

          Card(
            margin: EdgeInsets.zero,
            color: scheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: scheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: scheme.secondaryContainer,
                    foregroundColor: scheme.onSecondaryContainer,
                    child: const Icon(Icons.qr_code_2),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'UPI payments',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              isUpiConfigured
                                  ? Icons.check_circle
                                  : Icons.info_outline,
                              size: 15,
                              color: isUpiConfigured
                                  ? Colors.green
                                  : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                isUpiConfigured
                                    ? 'UPI configured'
                                    : 'Not configured',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: businessId == null
                        ? null
                        : () => _editUpiId(
                      context,
                      ref,
                      businessId,
                    ),
                    child: Text(
                      isUpiConfigured ? 'Edit' : 'Set up',
                    ),
                  ),
                ],
              ),
            ),
          ),

          _group(context, 'Daily work', [
            (
            icon: Icons.shopping_cart_outlined,
            title: 'Purchases',
            subtitle: 'Supplier bills',
            route: Routes.purchases,
            ),(
            icon: Icons.group,
            title: 'Customers',
            subtitle: 'Manage Customers',
            route: Routes.customers,
            ),
            (
            icon: Icons.local_shipping_outlined,
            title: 'Delivery',
            subtitle: 'Sales and profit sheet',
            route: Routes.delivery,
            ),
            (
            icon: Icons.menu_book_outlined,
            title: 'Recipes',
            subtitle: 'What goes into products',
            route: Routes.recipes,
            ),
            (
            icon: Icons.bar_chart_outlined,
            title: 'Reports',
            subtitle: 'Business figures',
            route: Routes.reports,
            ),
          ]),

          _group(context, 'Manage', [
            (
            icon: Icons.category_outlined,
            title: 'Items',
            subtitle: 'Materials and products',
            route: Routes.items,
            ),
            (
            icon: Icons.storefront_outlined,
            title: 'Suppliers',
            subtitle: 'Who you buy from',
            route: Routes.suppliers,
            ),
            (
            icon: Icons.group_outlined,
            title: 'Team',
            subtitle: 'App users',
            route: Routes.team,
            ),
            (
            icon: Icons.work_outline,
            title: 'Workers',
            subtitle: 'Staff and wages',
            route: Routes.workers,
            ),
          ]),

          const SizedBox(height: 24),

          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.error,
            ),
            onPressed: () =>
                ref.read(authRepositoryProvider).signOut(),
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
          ),
        ],
      ),
    );
  }

  Widget _group(
      BuildContext context,
      String title,
      List<_Link> links,
      ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
          child: Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, box) => Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final l in links)
                SizedBox(
                  width: (box.maxWidth - 12) / 2,
                  child: Material(
                    color: scheme.surfaceContainerLow,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: scheme.outlineVariant,
                      ),
                    ),
                    child: InkWell(
                      onTap: () => context.push(l.route),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment:
                          CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              backgroundColor:
                              scheme.secondaryContainer,
                              foregroundColor:
                              scheme.onSecondaryContainer,
                              child: Icon(l.icon),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              l.title,
                              style: theme.textTheme.titleSmall
                                  ?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              l.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<void> _editUpiId(
    BuildContext context,
    WidgetRef ref,
    String businessId,
    ) async {
  String enteredUpiId = '';

  final upiId = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Set up UPI'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Enter your shop UPI ID. It will be used '
                      'to generate payment QR codes for bills.',
                ),
                const SizedBox(height: 16),
                TextField(
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  onChanged: (value) {
                    enteredUpiId = value.trim();
                  },
                  decoration: const InputDecoration(
                    labelText: 'UPI ID',
                    hintText: 'yourname@bank',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final value = enteredUpiId.trim();

                  if (value.isEmpty ||
                      !value.contains('@') ||
                      value.contains(' ')) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      const SnackBar(
                        content: Text('Enter a valid UPI ID'),
                      ),
                    );
                    return;
                  }

                  Navigator.pop(dialogContext, value);
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      );
    },
  );

  if (upiId == null || !context.mounted) return;

  try {
    await ref.read(businessRepositoryProvider).saveUpiId(
      upiId: upiId,
    );

    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('UPI ID saved successfully'),
      ),
    );
  } catch (e) {
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Could not save UPI ID: $e'),
      ),
    );
  }
}