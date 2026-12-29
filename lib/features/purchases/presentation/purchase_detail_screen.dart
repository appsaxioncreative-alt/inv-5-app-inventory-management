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
import '../../items/domain/item.dart';
import '../data/purchase_repository.dart';
import '../domain/purchase.dart';
import 'purchase_bill_pdf.dart';
import 'purchases_ui.dart';

class PurchaseDetailScreen extends ConsumerWidget {
  const PurchaseDetailScreen({super.key, required this.purchaseId});
  final String purchaseId;

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this purchase?'),
        content: const Text(
          'The stock it added will be removed and the supplier balance '
              'adjusted. Any capital added for the person is removed too. The '
              'bill stays on record, marked as cancelled.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cancel purchase')),
        ],
      ),
    );
    if (confirmed != true) return;

    final bid = ref.read(businessIdProvider);
    final user = ref.read(authRepositoryProvider).currentUser;
    if (bid == null || user == null) return;
    try {
      requireOnline(ref);
      await ref.read(purchaseRepositoryProvider).cancel(bid, purchaseId, user.uid);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(e))));
      }
    }
  }

  Future<void> _markPaid(
      BuildContext context, WidgetRef ref, int duePaise) async {
    final mode = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Pay ${Money.format(duePaise)}?'),
        content: const Text('Choose how the company paid the supplier.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Back')),
          FilledButton.tonal(
              onPressed: () => Navigator.pop(ctx, PaymentMode.cash),
              child: const Text('Cash')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, PaymentMode.bank),
              child: const Text('Bank')),
        ],
      ),
    );
    if (mode == null || !context.mounted) return;

    final bid = ref.read(businessIdProvider);
    final user = ref.read(authRepositoryProvider).currentUser;
    if (bid == null || user == null) return;
    try {
      requireOnline(ref);
      await ref
          .read(purchaseRepositoryProvider)
          .markPaid(bid, purchaseId, mode, user.uid);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(e))));
      }
    }
  }

  Future<void> _printBill(
      BuildContext context, WidgetRef ref, Purchase p) async {
    try {
      final business = ref.read(activeBusinessProvider).valueOrNull;
      final bid = ref.read(businessIdProvider);
      if (business == null || bid == null) return;
      await printPurchaseBill(p, business, bid);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(purchaseProvider(purchaseId)).valueOrNull;
    final role = ref.watch(currentRoleProvider).valueOrNull;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (p == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Purchase')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final onHero = scheme.onPrimaryContainer;

    return Scaffold(
      appBar: AppBar(title: Text(p.number.isEmpty ? 'Purchase' : p.number)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (p.isReversed)
            Card(
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'This purchase was cancelled. Its stock and supplier balance were reversed.',
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            ),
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
                Text(p.supplierName,
                    style: theme.textTheme.titleLarge
                        ?.copyWith(color: onHero, fontWeight: FontWeight.w700)),
                Text('Bill ${p.billNumber}, ${formatDate(p.billDate)}',
                    style: TextStyle(color: onHero)),
                Text(p.isGst ? 'GST bill' : 'Non-GST bill',
                    style: TextStyle(color: onHero)),
                const SizedBox(height: 16),
                FittedBox(
                  child: Text(
                    Money.format(p.grandTotalPaise),
                    style: theme.textTheme.displaySmall?.copyWith(
                        color: onHero, fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  'Purchased by ${p.paidById.isEmpty ? 'Company' : p.paidByName}',
                  style: theme.textTheme.titleMedium?.copyWith(color: onHero),
                ),
              ],
            ),
          ),
          PurchasePanel(
            title: 'Items',
            icon: Icons.inventory_2_outlined,
            children: [
              for (var i = 0; i < p.lines.length; i++) ...[
                if (i > 0) const Divider(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.lines[i].itemName,
                              style: theme.textTheme.titleSmall),
                          Text(
                            '${Quantity.format(p.lines[i].qtyMilli)} ${p.lines[i].unit} × '
                                '${Money.format(p.lines[i].unitPricePaise)}',
                          ),
                          if (p.isGst)
                            Text('GST ${gstRateLabel(p.lines[i].gstRateBp)}',
                                style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    Text(Money.format(p.lines[i].taxablePaise),
                        style: theme.textTheme.titleSmall),
                  ],
                ),
              ],
            ],
          ),
          PurchasePanel(
            title: 'Bill summary',
            icon: Icons.receipt_long_outlined,
            children: [
              PurchaseAmountRow('Taxable value', p.subtotalPaise),
              if (p.cgstPaise != 0) PurchaseAmountRow('CGST', p.cgstPaise),
              if (p.sgstPaise != 0) PurchaseAmountRow('SGST', p.sgstPaise),
              if (p.igstPaise != 0) PurchaseAmountRow('IGST', p.igstPaise),
              if (p.otherChargesPaise != 0)
                PurchaseAmountRow('Other charges', p.otherChargesPaise),
              if (p.roundOffPaise != 0)
                PurchaseAmountRow('Round off', p.roundOffPaise),
              const Divider(),
              PurchaseAmountRow('Total', p.grandTotalPaise, bold: true),
              PurchaseAmountRow('Paid (${p.paymentMode})', p.paidPaise),
              PurchaseAmountRow('Due to supplier', p.duePaise),
            ],
          ),
          if (p.notes.isNotEmpty)
            PurchasePanel(title: 'Notes', children: [Text(p.notes)]),
          const SizedBox(height: 8),
          if (p.isPosted && p.duePaise <= 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle, color: scheme.primary),
                  const SizedBox(width: 8),
                  Text('Paid in full',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(color: scheme.primary)),
                ],
              ),
            ),
          if (p.isPosted && p.duePaise <= 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FilledButton.tonalIcon(
                onPressed: () => _printBill(context, ref, p),
                icon: const Icon(Icons.print_outlined),
                label: const Text('Print / save bill'),
              ),
            ),
          if (p.isPosted && p.duePaise > 0 && role.isAccountant)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FilledButton.icon(
                onPressed: () => _markPaid(context, ref, p.duePaise),
                icon: const Icon(Icons.payments_outlined),
                label: Text('Mark as paid (${Money.format(p.duePaise)})'),
              ),
            ),
          if (p.isPosted && role.isAccountant)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
              onPressed: () => _cancel(context, ref),
              icon: const Icon(Icons.undo),
              label: const Text('Cancel purchase'),
            ),
        ],
      ),
    );
  }
}