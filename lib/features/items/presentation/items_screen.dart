import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/quantity.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/permissions.dart';
import '../../stock/data/stock_repository.dart';
import '../data/item_repository.dart';
import '../domain/item.dart';

class ItemsScreen extends ConsumerStatefulWidget {
  const ItemsScreen({super.key});

  @override
  ConsumerState<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends ConsumerState<ItemsScreen> {
  /// '' shows every type.
  String _kind = '';

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(itemsProvider);
    final canWrite = ref.watch(currentRoleProvider).valueOrNull.canWrite;
    final stock = {
      for (final s in ref.watch(itemStockProvider)) s.itemId: s.qtyMilli,
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Items')),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
        onPressed: () => context.push(Routes.itemForm),
        icon: const Icon(Icons.add),
        label: const Text('Item'),
      )
          : null,
      body: items.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load items.\n$e')),
        data: (all) {
          final list = all
              .where((i) => _kind.isEmpty || i.kind == _kind)
              .toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  const ButtonSegment(value: '', label: Text('All')),
                  for (final k in [ItemKind.raw, ItemKind.finished])
                    ButtonSegment(value: k, label: Text(ItemKind.label(k))),
                ],
                selected: {_kind},
                onSelectionChanged: (v) => setState(() => _kind = v.first),
              ),
              const SizedBox(height: 14),
              if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Column(
                    children: [
                      Icon(Icons.inventory_2_outlined, size: 48),
                      SizedBox(height: 12),
                      Text('No items yet.'),
                    ],
                  ),
                ),
              for (final it in list)
                _ItemCard(
                  item: it,
                  stockMilli: stock[it.id] ?? 0,
                  onTap: canWrite
                      ? () => context.push(Routes.itemForm, extra: it)
                      : null,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({required this.item, required this.stockMilli, this.onTap});
  final Item item;
  final int stockMilli;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final it = item;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final finished = it.kind == ItemKind.finished;

    return Opacity(
      opacity: it.active ? 1 : 0.55,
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
                  backgroundColor: finished
                      ? scheme.primaryContainer
                      : scheme.tertiaryContainer,
                  foregroundColor: finished
                      ? scheme.onPrimaryContainer
                      : scheme.onTertiaryContainer,
                  child: Icon(finished
                      ? Icons.shopping_bag_outlined
                      : Icons.inventory_2_outlined),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(it.name,
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                        '${ItemKind.label(it.kind)}, GST ${gstRateLabel(it.gstRateBp)}',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (it.hsnCode.isNotEmpty)
                        Text('HSN ${it.hsnCode}',
                            style: theme.textTheme.bodySmall),
                      if (finished && it.sellingPricePaise > 0)
                        Text(
                          '${Money.format(it.sellingPricePaise)} per ${it.unit}',
                          style: theme.textTheme.labelLarge
                              ?.copyWith(color: scheme.primary),
                        ),
                      if (!it.active)
                        Text('Inactive', style: theme.textTheme.labelMedium),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${Quantity.format(stockMilli)} ${it.unit}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: stockMilli <= 0 ? scheme.error : null,
                      ),
                    ),
                    Text(stockMilli <= 0 ? 'Out of stock' : 'In stock',
                        style: theme.textTheme.bodySmall),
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