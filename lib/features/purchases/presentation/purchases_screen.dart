import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/utils/money.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/permissions.dart';
import '../data/purchase_repository.dart';
import '../domain/purchase.dart';

/// The "Bills" tab. Purchases for now; sales bills arrive in Phase 6.
class PurchasesScreen extends ConsumerWidget {
  const PurchasesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final purchases = ref.watch(purchasesProvider);
    final canWrite = ref.watch(currentRoleProvider).valueOrNull.canWrite;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onHero = scheme.onPrimaryContainer;

    return Scaffold(
      appBar: AppBar(title: const Text('Purchase bills')),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
        onPressed: () => context.push(Routes.purchaseNew),
        icon: const Icon(Icons.add),
        label: const Text('Purchase'),
      )
          : null,
      body: purchases.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load purchases.\n$e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(child: Text('No purchases yet.'));
          }
          final now = DateTime.now();
          final month = list.where((p) =>
          p.isPosted &&
              p.billDate.year == now.year &&
              p.billDate.month == now.month);
          final monthTotal = month.fold(0, (s, p) => s + p.grandTotalPaise);
          final due = list
              .where((p) => p.isPosted)
              .fold(0, (s, p) => s + p.duePaise);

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
                    Text('Bought this month, ${month.length} bills',
                        style: TextStyle(color: onHero)),
                    FittedBox(
                      child: Text(
                        Money.format(monthTotal),
                        style: theme.textTheme.displaySmall?.copyWith(
                            color: onHero, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('Unpaid on posted bills: ${Money.format(due)}',
                        style: TextStyle(color: onHero)),
                  ],
                ),
              ),
              for (final p in list) _card(context, p, canWrite),
            ],
          );
        },
      ),
    );
  }

  Widget _card(BuildContext context, Purchase p, bool canWrite) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = p.isDraft
        ? 'Draft'
        : p.isReversed
        ? 'Cancelled'
        : p.duePaise > 0
        ? 'Due ${Money.format(p.duePaise)}'
        : 'Paid';
    final color = p.isReversed
        ? scheme.error
        : (p.isDraft || p.duePaise > 0)
        ? scheme.tertiary
        : scheme.primary;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        onTap: () {
          if (p.isDraft && canWrite) {
            context.push(Routes.purchaseNew, extra: p);
          } else {
            context.push(Routes.purchase(p.id!));
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.14),
                foregroundColor: color,
                child: Icon(p.isDraft
                    ? Icons.edit_note
                    : Icons.shopping_cart_outlined),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.supplierName.isEmpty ? '(no supplier)' : p.supplierName,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${p.isDraft ? 'Draft' : p.number}, ${formatDate(p.billDate)}'
                          '${p.billNumber.isEmpty ? '' : ', Bill ${p.billNumber}'}',
                      style: theme.textTheme.bodySmall,
                    ),
                    Text(
                      'By ${p.paidById.isEmpty ? 'Company' : p.paidByName}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    Money.format(p.grandTotalPaise),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      decoration:
                      p.isReversed ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  Text(status,
                      style: theme.textTheme.labelMedium
                          ?.copyWith(color: color)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}