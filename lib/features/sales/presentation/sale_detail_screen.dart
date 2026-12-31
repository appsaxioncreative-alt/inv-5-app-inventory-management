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
import '../data/sale_invoice_pdf.dart';
import '../data/sale_repository.dart';
import '../domain/sale.dart';
import 'sales_ui.dart';

class SaleDetailScreen extends ConsumerWidget {
  const SaleDetailScreen({super.key, required this.saleId});
  final String saleId;
  Future<void> _shareInvoice(BuildContext context, Sale sale) async {
    try {
      await SaleInvoicePdf.share(sale);
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to generate invoice: ${errorMessage(e)}'),
        ),
      );
    }
  }
  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this bill?'),
        content: const Text(
          'The goods go back into stock, into the batches they came from. '
              'The bill stays on record, marked as cancelled.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cancel bill')),
        ],
      ),
    );
    if (ok != true) return;

    final bid = ref.read(businessIdProvider);
    final user = ref.read(authRepositoryProvider).currentUser;
    if (bid == null || user == null) return;
    try {
      requireOnline(ref);
      await ref.read(saleRepositoryProvider).cancel(bid, saleId, user.uid);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorMessage(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(saleProvider(saleId)).valueOrNull;
    final role = ref.watch(currentRoleProvider).valueOrNull;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (s == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Bill')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final onHero = scheme.onPrimaryContainer;

    return Scaffold(
      appBar: AppBar(title: Text(s.number.isEmpty ? 'Bill' : s.number)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (s.isReversed)
            Card(
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'This bill was cancelled. The goods were returned to stock.',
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
                Text(
                  s.customerName.isEmpty
                      ? (s.isDelivery ? 'Delivery' : 'Walk-in customer')
                      : s.customerName,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(color: onHero, fontWeight: FontWeight.w700),
                ),
                Text(formatDate(s.date), style: TextStyle(color: onHero)),
                if (s.customerPhone.isNotEmpty)
                  Text(s.customerPhone, style: TextStyle(color: onHero)),
                if (s.isGst) Text('GST bill', style: TextStyle(color: onHero)),
                const SizedBox(height: 16),
                FittedBox(
                  child: Text(
                    Money.format(s.grandTotalPaise),
                    style: theme.textTheme.displaySmall?.copyWith(
                        color: onHero, fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 8),
                ProfitPill(paise: s.profitPaise),
              ],
            ),
          ),
          SalePanel(
            title: 'Items',
            icon: Icons.shopping_bag_outlined,
            children: [
              for (var i = 0; i < s.lines.length; i++) ...[
                if (i > 0) const Divider(height: 24),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.lines[i].itemName,
                              style: theme.textTheme.titleSmall),
                          Text(
                            '${Quantity.format(s.lines[i].qtyMilli)} ${s.lines[i].unit} × '
                                '${Money.format(s.lines[i].unitPricePaise)}',
                          ),
                          if (s.isGst)
                            Text('GST ${gstRateLabel(s.lines[i].gstRateBp)}',
                                style: theme.textTheme.bodySmall),
                          Text('Cost ${Money.format(s.lines[i].costPaise)}',
                              style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(Money.format(s.lines[i].taxablePaise),
                            style: theme.textTheme.titleSmall),
                        const SizedBox(height: 4),
                        ProfitPill(paise: s.lines[i].profitPaise),
                      ],
                    ),
                  ],
                ),
              ],
            ],
          ),
          SalePanel(
            title: 'Bill summary',
            icon: Icons.receipt_long_outlined,
            children: [
              AmountRow('Sales (before GST)', s.subtotalPaise),
              if (s.cgstPaise != 0) AmountRow('CGST', s.cgstPaise),
              if (s.sgstPaise != 0) AmountRow('SGST', s.sgstPaise),
              if (s.igstPaise != 0) AmountRow('IGST', s.igstPaise),
              if (s.roundOffPaise != 0) AmountRow('Round off', s.roundOffPaise),
              const Divider(),
              AmountRow('Total', s.grandTotalPaise, bold: true),
              if (!s.isDelivery) ...[
                AmountRow('Received (${s.paymentMode})', s.paidPaise),
                AmountRow('Still to receive', s.duePaise),
              ],
              const Divider(),
              AmountRow('Cost of goods', s.costPaise),
              AmountRow('Profit', s.profitPaise, bold: true),
            ],
          ),
          if (s.notes.isNotEmpty)
            SalePanel(title: 'Notes', children: [Text(s.notes)]),
          const SizedBox(height: 8),FilledButton.icon(
            onPressed: () => _shareInvoice(context, s),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Share Tax Invoice PDF'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, 50),
            ),
          ),
          const SizedBox(height: 10),
          if (s.isPosted && role.isAccountant)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
              onPressed: () => _cancel(context, ref),
              icon: const Icon(Icons.undo),
              label: const Text('Cancel bill'),
            ),
        ],
      ),
    );
  }
}