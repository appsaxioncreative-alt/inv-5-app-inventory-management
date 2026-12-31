import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/date_format.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/posting_guard.dart';
import '../../../core/utils/quantity.dart';
import '../../auth/data/auth_repository.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/permissions.dart';
import '../data/production_repository.dart';
import '../domain/production.dart';
import 'production_ui.dart';

class ProductionDetailScreen extends ConsumerWidget {
  const ProductionDetailScreen({super.key, required this.productionId});
  final String productionId;

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this production?'),
        content: const Text(
          'The raw materials, oil and gas go back into the batches they came '
              'from and the finished goods are removed. The record stays, marked '
              'as cancelled.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cancel production')),
        ],
      ),
    );
    if (ok != true) return;

    final bid = ref.read(businessIdProvider);
    final user = ref.read(authRepositoryProvider).currentUser;
    if (bid == null || user == null) return;
    try {
      requireOnline(ref);
      await ref.read(productionRepositoryProvider).cancel(bid, productionId, user.uid);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(productionProvider(productionId)).valueOrNull;
    final role = ref.watch(currentRoleProvider).valueOrNull;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (p == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Production')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final parts = costParts(context, p);
    final materials = p.inputs.where((i) => !i.isOil && !i.isGas).toList();
    final oil = p.inputs.where((i) => i.isOil).toList();
    final gas = p.inputs.where((i) => i.isGas).toList();
    final onHero = scheme.onPrimaryContainer;

    // Older records may have only one of the two figures.
    final output = [
      if (p.outputKgMilli > 0) '${Quantity.format(p.outputKgMilli)} kg',
      if (p.outputPcsMilli > 0) '${Quantity.format(p.outputPcsMilli)} pcs',
    ];

    return Scaffold(
      appBar: AppBar(title: Text(p.number.isEmpty ? 'Production' : p.number)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (p.isReversed)
            Card(
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'This production was cancelled. Materials were returned to stock.',
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            ),

          // Summary
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.outputItemName,
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(color: onHero, fontWeight: FontWeight.w700)),
                Text('${p.recipeName}, ${formatDate(p.date)}',
                    style: TextStyle(color: onHero)),
                const SizedBox(height: 20),
                Text(
                  output.isEmpty
                      ? '${Quantity.format(p.outputQtyMilli)} ${p.outputUnit}'
                      : output.join('  |  '),
                  style: theme.textTheme.displaySmall
                      ?.copyWith(color: onHero, fontWeight: FontWeight.w800),
                ),
                Text('${Money.format(p.unitCostPaise)} per ${p.outputUnit}',
                    style: theme.textTheme.titleMedium?.copyWith(color: onHero)),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Waste
          _Panel(
            children: [
              Row(
                children: [
                  Icon(Icons.delete_outline, color: scheme.error),
                  const SizedBox(width: 10),
                  Text('Waste', style: theme.textTheme.titleMedium),
                  const Spacer(),
                  Text(
                    p.wasteQtyMilli > 0
                        ? '${Quantity.format(p.wasteQtyMilli)} ${p.wasteUnit}'
                        : 'None',
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Cost breakdown
          _Panel(
            children: [
              Row(
                children: [
                  Text('Production cost', style: theme.textTheme.titleMedium),
                  const Spacer(),
                  Text(Money.format(p.totalCostPaise),
                      style: theme.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 12),
              CostBar(parts: parts, height: 14),
              const SizedBox(height: 8),
              for (final c in parts)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Icon(c.icon, size: 20, color: c.color),
                      const SizedBox(width: 10),
                      Text(c.label),
                      const Spacer(),
                      Text(Money.format(c.paise)),
                    ],
                  ),
                ),
            ],
          ),

          if (materials.isNotEmpty) ..._inputs(context, 'Materials used', parts[0], materials),
          if (oil.isNotEmpty) ..._inputs(context, 'Oil used', parts[1], oil),
          if (gas.isNotEmpty) ..._inputs(context, 'Gas used', parts[2], gas),

          if (p.staff.isNotEmpty) ...[
            _heading(context, 'Staff'),
            _Panel(
              children: [
                for (final s in p.staff)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: parts[3].color.withValues(alpha: 0.15),
                      foregroundColor: parts[3].color,
                      child: Text(s.name.isEmpty
                          ? '?'
                          : s.name.characters.first.toUpperCase()),
                    ),
                    title: Text(s.name),
                    trailing: Text(Money.format(s.wagePaise)),
                  ),
              ],
            ),
          ],

          if (p.notes.isNotEmpty) ...[
            _heading(context, 'Notes'),
            _Panel(children: [Text(p.notes)]),
          ],
          const SizedBox(height: 24),
          if (p.isPosted && role.isAccountant)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
              onPressed: () => _cancel(context, ref),
              icon: const Icon(Icons.undo),
              label: const Text('Cancel production'),
            ),
        ],
      ),
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  List<Widget> _inputs(BuildContext context, String title, CostPart part,
      List<ProductionInput> inputs) {
    final theme = Theme.of(context);
    return [
      _heading(context, title),
      _Panel(
        children: [
          for (var n = 0; n < inputs.length; n++) ...[
            if (n > 0) const Divider(height: 24),
            Row(
              children: [
                Icon(part.icon, color: part.color),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(inputs[n].itemName, style: theme.textTheme.titleSmall),
                      Text('${Quantity.format(inputs[n].qtyMilli)} ${inputs[n].unit}'),
                    ],
                  ),
                ),
                Text(Money.format(inputs[n].costPaise),
                    style: theme.textTheme.titleSmall),
              ],
            ),
            for (final a in inputs[n].allocations)
              Padding(
                padding: const EdgeInsets.only(left: 34, top: 2),
                child: Text(
                  '${Quantity.format(a.qtyMilli)} ${inputs[n].unit} at ${Money.format(a.unitCostPaise)}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ],
      ),
    ];
  }
}

/// Rounded, bordered section.
class _Panel extends StatelessWidget {
  const _Panel({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}