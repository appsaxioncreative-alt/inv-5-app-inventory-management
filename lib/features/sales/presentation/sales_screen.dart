import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/utils/money.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/permissions.dart';
import '../data/sale_repository.dart';
import '../domain/sale.dart';
import 'sales_ui.dart';

/// Bill history with today's and this month's sales and profit.
/// Used for the Sales tab (channel "sale") and the Delivery page ("delivery").
class SalesScreen extends ConsumerWidget {
  const SalesScreen({super.key, this.channel = SaleChannel.sale});
  final String channel;

  bool get _isDelivery => channel == SaleChannel.delivery;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(salesProvider);
    final canWrite = ref.watch(currentRoleProvider).valueOrNull.canWrite;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final sales = all.valueOrNull ?? const <Sale>[];
    final todayTotals = SalesSummary.compute(
        sales, today, today.add(const Duration(days: 1)), channel: channel);
    final monthTotals = SalesSummary.compute(
        sales, DateTime(now.year, now.month, 1), DateTime(now.year, now.month + 1, 1),
        channel: channel);
    final onHero = scheme.onPrimaryContainer;

    return Scaffold(
      appBar: AppBar(title: Text(_isDelivery ? 'Delivery' : 'Sales')),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
        onPressed: () => context.push(Routes.saleNew, extra: channel),
        icon: const Icon(Icons.add),
        label: Text(_isDelivery ? 'Delivery' : 'New bill'),
      )
          : null,
      body: all.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load bills.\n$e')),
        data: (_) {
          final list = sales.where((s) => s.channel == channel).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              // Today
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Today, ${todayTotals.count} '
                        '${_isDelivery ? 'deliveries' : 'bills'}',
                        style: TextStyle(color: onHero)),
                    const SizedBox(height: 4),
                    FittedBox(
                      child: Text(
                        Money.format(todayTotals.salesPaise),
                        style: theme.textTheme.displaySmall?.copyWith(
                            color: onHero, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ProfitPill(paise: todayTotals.profitPaise),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Month
              SalePanel(
                children: [
                  AmountRow('This month (${monthTotals.count})',
                      monthTotals.salesPaise, bold: true),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ProfitPill(paise: monthTotals.profitPaise),
                  ),
                ],
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    children: [
                      Icon(Icons.receipt_long_outlined,
                          size: 48, color: scheme.outline),
                      const SizedBox(height: 12),
                      Text(_isDelivery ? 'No deliveries yet.' : 'No bills yet.'),
                    ],
                  ),
                ),
              for (final s in list) _BillCard(sale: s, isDelivery: _isDelivery),
            ],
          );
        },
      ),
    );
  }
}

class _BillCard extends StatelessWidget {
  const _BillCard({required this.sale, required this.isDelivery});
  final Sale sale;
  final bool isDelivery;

  @override
  Widget build(BuildContext context) {
    final s = sale;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = s.customerName.isEmpty
        ? (isDelivery ? 'Delivery' : 'Walk-in customer')
        : s.customerName;
    final strike = s.isReversed ? TextDecoration.lineThrough : null;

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
        onTap: () => context.push(Routes.sale(s.id!)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: scheme.secondaryContainer,
                foregroundColor: scheme.onSecondaryContainer,
                child: Icon(isDelivery
                    ? Icons.local_shipping_outlined
                    : Icons.receipt_long_outlined),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700, decoration: strike)),
                    const SizedBox(height: 2),
                    Text('${s.number}, ${formatDate(s.date)}',
                        style: theme.textTheme.bodySmall),
                    if (s.isReversed)
                      Text('Cancelled',
                          style: theme.textTheme.labelMedium
                              ?.copyWith(color: scheme.error)),
                    if (!s.isReversed && !isDelivery && s.duePaise > 0)
                      Text('To receive ${Money.format(s.duePaise)}',
                          style: theme.textTheme.labelMedium
                              ?.copyWith(color: scheme.tertiary)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(Money.format(s.grandTotalPaise),
                      style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800, decoration: strike)),
                  if (!s.isReversed) ...[
                    const SizedBox(height: 4),
                    ProfitPill(paise: s.profitPaise),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}