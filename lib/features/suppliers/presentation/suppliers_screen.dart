import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/utils/money.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/permissions.dart';
import '../data/supplier_repository.dart';
import '../domain/supplier.dart';

class SuppliersScreen extends ConsumerWidget {
  const SuppliersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suppliers = ref.watch(suppliersProvider);
    final canWrite = ref.watch(currentRoleProvider).valueOrNull.canWrite;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onHero = scheme.onPrimaryContainer;

    return Scaffold(
      appBar: AppBar(title: const Text('Suppliers')),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
        onPressed: () => context.push(Routes.supplierForm),
        icon: const Icon(Icons.add),
        label: const Text('Supplier'),
      )
          : null,
      body: suppliers.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load suppliers.\n$e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.storefront_outlined, size: 48),
                  SizedBox(height: 12),
                  Text('No suppliers yet.'),
                ],
              ),
            );
          }
          // Only positive balances are money we still have to pay.
          final weOwe = list
              .where((s) => s.balancePaise > 0)
              .fold(0, (sum, s) => sum + s.balancePaise);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('We owe suppliers', style: TextStyle(color: onHero)),
                    FittedBox(
                      child: Text(
                        Money.format(weOwe),
                        style: theme.textTheme.displaySmall?.copyWith(
                            color: onHero, fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text('Suppliers: ${list.length}',
                        style: TextStyle(color: onHero)),
                  ],
                ),
              ),
              for (final s in list)
                _SupplierCard(
                  supplier: s,
                  onTap: canWrite
                      ? () => context.push(Routes.supplierForm, extra: s)
                      : null,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SupplierCard extends StatelessWidget {
  const _SupplierCard({required this.supplier, this.onTap});
  final Supplier supplier;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = supplier;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final owes = s.balancePaise;
    final color = owes > 0
        ? scheme.error
        : (owes < 0 ? scheme.tertiary : scheme.onSurfaceVariant);

    return Opacity(
      opacity: s.active ? 1 : 0.55,
      child: Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 10),
        color: scheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: scheme.secondaryContainer,
                  foregroundColor: scheme.onSecondaryContainer,
                  child: Text(s.name.isEmpty
                      ? '?'
                      : s.name.characters.first.toUpperCase()),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name,
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                        s.gstin.isEmpty ? 'No GSTIN' : 'GSTIN ${s.gstin}',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (s.phone.isNotEmpty)
                        Text(s.phone, style: theme.textTheme.bodySmall),
                      if (!s.active)
                        Text('Inactive', style: theme.textTheme.labelMedium),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      Money.format(owes.abs()),
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      owes > 0 ? 'we owe' : (owes < 0 ? 'they owe' : 'settled'),
                      style: theme.textTheme.labelMedium?.copyWith(color: color),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}