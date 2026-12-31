import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/money.dart';
import '../data/sale_repository.dart';

/// Shows the customer's old due with a "Pay now" switch.
class PreviousDueBox extends ConsumerWidget {
  const PreviousDueBox({
    super.key,
    required this.customerId,
    required this.payNow,
    required this.onChanged,
  });

  final String customerId;
  final bool payNow;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;

    return ref.watch(customerDueProvider(customerId)).when(
      loading: () => const LinearProgressIndicator(),
      error: (_, __) => const Text('Could not load the previous due.'),
      data: (due) {
        if (due <= 0) return const SizedBox.shrink();

        return Card(
          margin: const EdgeInsets.only(top: 8),
          color: scheme.errorContainer,
          child: SwitchListTile(
            title: Text(
              'Previous due: ${Money.format(due)}',
              style: TextStyle(
                color: scheme.onErrorContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              'Pay now: add to this bill',
              style: TextStyle(color: scheme.onErrorContainer),
            ),
            value: payNow,
            onChanged: onChanged,
          ),
        );
      },
    );
  }
}