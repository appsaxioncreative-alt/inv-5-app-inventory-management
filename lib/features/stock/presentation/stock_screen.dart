import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/date_format.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/quantity.dart';
import '../../items/data/item_repository.dart';
import '../../items/domain/item.dart';
import '../data/stock_repository.dart';

/// Stock on hand, grouped by item, with each batch and its cost.
/// Switch between raw materials and finished goods.
class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key});

  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  String _kind = ItemKind.raw;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(itemStockProvider);
    final total = ref.watch(inventoryValueProvider);
    final items = ref.watch(itemsProvider).valueOrNull ?? const <Item>[];
    final kindById = {for (final i in items) i.id: i.kind};
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onHero = scheme.onPrimaryContainer;

    // Items we cannot find in the item list are treated as raw materials.
    final stock = all
        .where((s) => (kindById[s.itemId] ?? ItemKind.raw) == _kind)
        .toList();
    final shownValue = stock.fold(0, (sum, s) => sum + s.valuePaise);
    final share = total <= 0 ? 0.0 : (shownValue / total).clamp(0.0, 1.0);
    final kindName =
    _kind == ItemKind.raw ? 'Raw materials' : 'Finished goods';

    return Scaffold(
      appBar: AppBar(title: const Text('Stock')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: ItemKind.raw,
                icon: Icon(Icons.inventory_2_outlined),
                label: Text('Raw materials'),
              ),
              ButtonSegment(
                value: ItemKind.finished,
                icon: Icon(Icons.shopping_bag_outlined),
                label: Text('Finished goods'),
              ),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() => _kind = s.first),
          ),
          const SizedBox(height: 14),

          // Value summary
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$kindName value', style: TextStyle(color: onHero)),
                FittedBox(
                  child: Text(
                    Money.format(shownValue),
                    style: theme.textTheme.displaySmall?.copyWith(
                        color: onHero, fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: share,
                  minHeight: 10,
                  borderRadius: BorderRadius.circular(10),
                  backgroundColor: onHero.withValues(alpha: 0.15),
                  color: onHero,
                ),
                const SizedBox(height: 8),
                Text(
                  '${(share * 100).round()}% of total inventory, ${Money.format(total)}',
                  style: TextStyle(color: onHero),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (stock.isEmpty)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Column(
                children: [
                  Icon(Icons.inventory_2_outlined, size: 48),
                  SizedBox(height: 12),
                  Text('Nothing in stock here yet.'),
                ],
              ),
            ),
          for (final s in stock)
            Card(
              key: ValueKey(s.itemId),
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 10),
              color: scheme.surfaceContainerLow,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              child: ExpansionTile(
                // No divider lines when opened; the card is the border.
                shape: const Border(),
                collapsedShape: const Border(),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                leading: CircleAvatar(
                  backgroundColor: scheme.secondaryContainer,
                  foregroundColor: scheme.onSecondaryContainer,
                  child: Text(s.itemName.isEmpty
                      ? '?'
                      : s.itemName.characters.first.toUpperCase()),
                ),
                title: Text(s.itemName,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                subtitle: Text('${Quantity.format(s.qtyMilli)} ${s.unit}'),
                trailing: Text(Money.format(s.valuePaise),
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800)),
                children: [
                  for (final b in s.batches)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${Quantity.format(b.remainingQtyMilli)} of '
                                      '${Quantity.format(b.qtyMilli)} ${b.unit} left',
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                              Text(Money.format(b.remainingValuePaise),
                                  style: theme.textTheme.titleSmall),
                            ],
                          ),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: b.qtyMilli <= 0
                                ? 0
                                : (b.remainingQtyMilli / b.qtyMilli)
                                .clamp(0.0, 1.0),
                            minHeight: 6,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${Money.format(b.unitCostPaise)} per ${b.unit}',
                            style: theme.textTheme.bodySmall,
                          ),
                          Text(
                            '${b.purchaseNumber}, ${b.supplierName}'
                                '${b.receivedDate == null ? '' : ', ${formatDate(b.receivedDate!)}'}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}