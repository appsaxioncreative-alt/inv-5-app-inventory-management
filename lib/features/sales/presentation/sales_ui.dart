import 'package:flutter/material.dart';

import '../../../core/utils/money.dart';

/// Green for profit, the theme error colour for loss.
Color profitColor(BuildContext context, int paise) {
  final theme = Theme.of(context);
  if (paise < 0) return theme.colorScheme.error;
  return theme.brightness == Brightness.dark
      ? const Color(0xFF7FD6A0)
      : const Color(0xFF1B7F4B);
}

class ProfitPill extends StatelessWidget {
  const ProfitPill({super.key, required this.paise});
  final int paise;

  @override
  Widget build(BuildContext context) {
    final color = profitColor(context, paise);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '${paise < 0 ? 'Loss' : 'Profit'} ${Money.format(paise.abs())}',
        style: Theme.of(context)
            .textTheme
            .labelMedium
            ?.copyWith(color: color, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Rounded, bordered section with an optional title.
class SalePanel extends StatelessWidget {
  const SalePanel({super.key, this.title, this.icon, required this.children});
  final String? title;
  final IconData? icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null) ...[
                Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, color: theme.colorScheme.primary),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Text(title!,
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Label on the left, amount on the right.
class AmountRow extends StatelessWidget {
  const AmountRow(this.label, this.paise, {super.key, this.bold = false});
  final String label;
  final int paise;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = bold ? const TextStyle(fontWeight: FontWeight.w800) : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(Money.format(paise), style: style),
        ],
      ),
    );
  }
}