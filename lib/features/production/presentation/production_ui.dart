import 'package:flutter/material.dart';

import '../../../core/utils/money.dart';
import '../domain/production.dart';

typedef CostPart = ({String label, IconData icon, Color color, int paise});

/// The four parts of a production's cost, each with a fixed colour.
List<CostPart> costPartsOf(
    BuildContext context, {
      required int materials,
      required int oil,
      required int gas,
      required int wages,
    }) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  Color pick(int light, int onDark) => Color(dark ? onDark : light);
  return [
    (
    label: 'Materials',
    icon: Icons.inventory_2_outlined,
    color: Theme.of(context).colorScheme.primary,
    paise: materials,
    ),
    (
    label: 'Oil',
    icon: Icons.water_drop_outlined,
    color: pick(0xFFB7791F, 0xFFF2C063),
    paise: oil,
    ),
    (
    label: 'Gas',
    icon: Icons.local_fire_department_outlined,
    color: pick(0xFF2563A8, 0xFF86BBF0),
    paise: gas,
    ),
    (
    label: 'Wages',
    icon: Icons.groups_outlined,
    color: pick(0xFF8A4B7D, 0xFFDDA0D0),
    paise: wages,
    ),
  ];
}

/// Cost split of a saved production.
List<CostPart> costParts(BuildContext context, Production p) => costPartsOf(
  context,
  materials: p.materialCostPaise - p.oilCostPaise - p.gasCostPaise,
  oil: p.oilCostPaise,
  gas: p.gasCostPaise,
  wages: p.labourCostPaise,
);

/// One bar showing how the total cost is split.
class CostBar extends StatelessWidget {
  const CostBar({super.key, required this.parts, this.height = 8});
  final List<CostPart> parts;
  final double height;

  @override
  Widget build(BuildContext context) {
    final used = parts.where((c) => c.paise > 0).toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: used.isEmpty
            ? ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest)
            : Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < used.length; i++) ...[
              if (i > 0) const SizedBox(width: 2),
              Expanded(
                flex: used[i].paise,
                child: ColoredBox(color: used[i].color),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Coloured icon with its amount.
class CostTag extends StatelessWidget {
  const CostTag({super.key, required this.part});
  final CostPart part;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(part.icon, size: 16, color: part.color),
      const SizedBox(width: 4),
      Text('${part.label} ${Money.format(part.paise)}',
          style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}