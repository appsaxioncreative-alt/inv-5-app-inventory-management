import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/quantity.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/permissions.dart';
import '../data/production_repository.dart';
import '../domain/production.dart';
import 'production_ui.dart';

/// The Production tab: history of production runs, and a button to start one.
class ProductionsScreen extends ConsumerWidget {
  const ProductionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final productions = ref.watch(productionsProvider);
    final canWrite = ref.watch(currentRoleProvider).valueOrNull.canWrite;

    return Scaffold(
      appBar: AppBar(title: const Text('Production')),
      floatingActionButton: canWrite
          ? FloatingActionButton.extended(
        onPressed: () => context.push(Routes.productionNew),
        icon: const Icon(Icons.precision_manufacturing_outlined),
        label: const Text('Produce'),
      )
          : null,
      body: productions.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load production.\n$e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No production yet.\nCreate a recipe (More > Recipes), then tap Produce.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            itemCount: list.length,
            itemBuilder: (_, i) => _RunCard(run: list[i]),
          );
        },
      ),
    );
  }
}

class _RunCard extends StatelessWidget {
  const _RunCard({required this.run});
  final Production run;

  @override
  Widget build(BuildContext context) {
    final p = run;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted =
    theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final parts = costParts(context, p);
    final strike = p.isReversed ? TextDecoration.lineThrough : null;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        onTap: () => context.push(Routes.productionRun(p.id!)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      p.outputItemName,
                      style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700, decoration: strike),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    Money.format(p.totalCostPaise),
                    style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700, decoration: strike),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${Quantity.format(p.outputQtyMilli)} ${p.outputUnit} made',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Text('${Money.format(p.unitCostPaise)} per ${p.outputUnit}',
                      style: muted),
                ],
              ),
              const SizedBox(height: 4),
              Text('${p.number}, ${p.recipeName}, ${formatDate(p.date)}',
                  style: muted),
              const SizedBox(height: 12),
              CostBar(parts: parts),
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  for (final c in parts)
                    if (c.paise > 0) CostTag(part: c),
                ],
              ),
              if (p.staff.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Staff: ${p.staff.map((s) => s.name).join(', ')}',
                    style: muted),
              ],
              if (p.isReversed) ...[
                const SizedBox(height: 8),
                Text('Cancelled',
                    style: theme.textTheme.labelLarge
                        ?.copyWith(color: scheme.error)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}