import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/date_format.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/posting_guard.dart';
import '../../../core/utils/quantity.dart';
import '../../auth/data/auth_repository.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/business.dart';
import '../../items/data/item_repository.dart';
import '../../items/domain/item.dart';
import '../../suppliers/data/supplier_repository.dart';
import '../../suppliers/domain/supplier.dart';
import '../data/purchase_repository.dart';
import '../domain/purchase.dart';
import 'purchases_ui.dart';

/// Name (or email) of the logged-in user, read from members/{uid}.
final _currentMemberNameProvider = StreamProvider.autoDispose<String?>((ref) {
  final user = ref.watch(authRepositoryProvider).currentUser;
  if (user == null) return Stream.value(null);
  return FirebaseFirestore.instance
      .collection('members')
      .doc(user.uid)
      .snapshots()
      .map((s) {
    final d = s.data();
    if (d == null) return null;
    return (d['name'] as String?) ?? (d['email'] as String?);
  });
});

class PurchaseFormScreen extends ConsumerStatefulWidget {
  const PurchaseFormScreen({super.key, this.draft});

  /// An existing draft being edited, or null for a new purchase.
  final Purchase? draft;

  @override
  ConsumerState<PurchaseFormScreen> createState() => _PurchaseFormScreenState();
}

class _PurchaseFormScreenState extends ConsumerState<PurchaseFormScreen> {
  late final _billNo = TextEditingController(text: widget.draft?.billNumber);
  late final _charges = TextEditingController(
    text: widget.draft == null || widget.draft!.otherChargesPaise == 0
        ? ''
        : Money.format(widget.draft!.otherChargesPaise, symbol: false),
  );
  late final _paid = TextEditingController(
    text: widget.draft == null || widget.draft!.paidPaise == 0
        ? ''
        : Money.format(widget.draft!.paidPaise, symbol: false),
  );
  late final _notes = TextEditingController(text: widget.draft?.notes);

  late String? _supplierId = widget.draft?.supplierId.isEmpty == true
      ? null
      : widget.draft?.supplierId;
  late DateTime _date = widget.draft?.billDate ?? DateTime.now();
  late bool _isGst = widget.draft?.isGst ?? true;
  late String _mode = widget.draft?.paymentMode ?? PaymentMode.credit;
  late List<PurchaseLine> _lines = [...?widget.draft?.lines];
  late String? _draftId = widget.draft?.id;
  late String _paidById = widget.draft?.paidById ?? '';
  late String _paidByName = widget.draft?.paidByName ?? '';

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_billNo, _charges, _paid, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Purchase _current(Business business, Supplier? supplier) {
    return PurchaseCalc.build(
      id: _draftId,
      supplierId: supplier?.id ?? '',
      supplierName: supplier?.name ?? '',
      supplierStateCode: supplier?.stateCode ?? '',
      billNumber: _billNo.text.trim(),
      billDate: _date,
      isGst: _isGst,
      businessStateCode: business.stateCode,
      businessGstRegistered: business.isGstRegistered,
      lines: _lines,
      otherChargesPaise: Money.parseToPaise(_charges.text) ?? 0,
      paidPaise: _mode == PaymentMode.credit && _paid.text.trim().isEmpty
          ? 0
          : (Money.parseToPaise(_paid.text) ?? 0),
      paymentMode: _mode,
      paidById: _paidById,
      paidByName: _paidByName,
      notes: _notes.text.trim(),
    );
  }

  Future<void> _addLine(List<Item> items) async {
    final line = await showDialog<PurchaseLine>(
      context: context,
      builder: (_) => _LineDialog(items: items, showGst: _isGst),
    );
    if (line != null) setState(() => _lines = [..._lines, line]);
  }

  Future<void> _run(
      Business business,
      List<Supplier> suppliers,
      Future<void> Function(Purchase p, String bid, String uid) action, {
        bool closeAfter = true,
      }) async {
    final bid = ref.read(businessIdProvider);
    final user = ref.read(authRepositoryProvider).currentUser;
    if (bid == null || user == null) return;
    final supplier = suppliers.where((s) => s.id == _supplierId).firstOrNull;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      requireOnline(ref);
      await action(_current(business, supplier), bid, user.uid);
      if (closeAfter && mounted) context.pop();
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final business = ref.watch(activeBusinessProvider).valueOrNull;
    final suppliers = ref.watch(suppliersProvider).valueOrNull ?? const <Supplier>[];
    final items = ref.watch(itemsProvider).valueOrNull ?? const <Item>[];
    final meAsync = ref.watch(_currentMemberNameProvider);
    final uid = ref.watch(authRepositoryProvider).currentUser?.uid;
    final myName = meAsync.valueOrNull;
    // Only the logged-in user, matched by uid.
    final people = <String, String>{
      if (uid != null && myName != null) uid: myName,
    };
    // Keeps a draft's person selectable while the lists are loading.
    if (_paidById.isNotEmpty) {
      people.putIfAbsent(_paidById, () => _paidByName);
    }
    final loadError = meAsync.error;
    final theme = Theme.of(context);

    if (business == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final activeSuppliers = suppliers
        .where((s) => s.active || s.id == _supplierId)
        .toList();
    final supplier = suppliers.where((s) => s.id == _supplierId).firstOrNull;
    final p = _current(business, supplier);

    return Scaffold(
      appBar: AppBar(
        title: Text(_draftId == null ? 'New purchase' : 'Edit draft'),
        actions: [
          if (_draftId != null)
            IconButton(
              tooltip: 'Delete draft',
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy
                  ? null
                  : () => _run(business, suppliers, (p, bid, uid) =>
                  ref.read(purchaseRepositoryProvider).deleteDraft(bid, _draftId!)),
            ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            PurchasePanel(
              title: 'Supplier and bill',
              icon: Icons.storefront_outlined,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _supplierId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Supplier'),
                  items: [
                    for (final s in activeSuppliers)
                      DropdownMenuItem(value: s.id, child: Text(s.name)),
                  ],
                  onChanged: (v) => setState(() => _supplierId = v),
                ),
                if (activeSuppliers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('Add a supplier first (Profile > Suppliers).'),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: _billNo,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Supplier bill no.'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(formatDate(_date)),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _date,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now().add(const Duration(days: 1)),
                    );
                    if (picked != null) setState(() => _date = picked);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('GST bill'),
                  subtitle: Text(!_isGst
                      ? 'Non-GST bill: no tax is charged'
                      : p.interState
                      ? 'Other state: IGST applies'
                      : 'Same state: CGST + SGST apply'),
                  value: _isGst,
                  onChanged: (v) => setState(() => _isGst = v),
                ),
                if (_isGst && !business.isGstRegistered)
                  Text(
                    'Your business has no GSTIN, so GST on this bill is treated as '
                        'a cost (no input credit).',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
            PurchasePanel(
              title: 'Items',
              icon: Icons.inventory_2_outlined,
              children: [
                if (items.isEmpty)
                  const Text('Add items first (Profile > Items).'),
                for (var i = 0; i < _lines.length; i++) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_lines[i].itemName,
                                style: theme.textTheme.titleSmall),
                            Text(
                              '${Quantity.format(_lines[i].qtyMilli)} ${_lines[i].unit} × '
                                  '${Money.format(_lines[i].unitPricePaise)}'
                                  '${_lines[i].discountPaise > 0 ? ' − ${Money.format(_lines[i].discountPaise)}' : ''}'
                                  '${_isGst ? ', GST ${gstRateLabel(_lines[i].gstRateBp)}' : ''}',
                            ),
                          ],
                        ),
                      ),
                      Text(
                          Money.format(
                              p.lines.length > i ? p.lines[i].taxablePaise : 0),
                          style: theme.textTheme.titleSmall),
                      IconButton(
                        tooltip: 'Remove item',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => _lines.removeAt(i)),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                ],
                FilledButton.tonalIcon(
                  onPressed: items.where((i) => i.active).isEmpty
                      ? null
                      : () => _addLine(items.where((i) => i.active).toList()),
                  icon: const Icon(Icons.add),
                  label: const Text('Add item'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _charges,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Freight / other charges (optional)',
                    prefixText: '₹ ',
                  ),
                ),
              ],
            ),
            PurchasePanel(
              title: 'Payment',
              icon: Icons.payments_outlined,
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey('paidBy-$_paidById'),
                  initialValue: _paidById,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Purchased by'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Company')),
                    for (final e in people.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => setState(() {
                    _paidById = v ?? '';
                    _paidByName = _paidById.isEmpty ? '' : people[_paidById] ?? '';
                  }),
                ),
                if (loadError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(errorMessage(loadError),
                        style: TextStyle(color: theme.colorScheme.error)),
                  ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _mode,
                  decoration: const InputDecoration(labelText: 'Payment'),
                  items: const [
                    DropdownMenuItem(value: PaymentMode.cash, child: Text('Paid in cash')),
                    DropdownMenuItem(value: PaymentMode.bank, child: Text('Paid by bank')),
                    DropdownMenuItem(value: PaymentMode.credit, child: Text('On credit (pay later)')),
                  ],
                  onChanged: (v) => setState(() => _mode = v ?? PaymentMode.credit),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _paid,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: _mode == PaymentMode.credit
                        ? 'Advance paid now (optional)'
                        : 'Amount paid now',
                    helperText: _mode == PaymentMode.credit
                        ? null
                        : 'Leave empty to pay the full ${Money.format(p.grandTotalPaise)}',
                    prefixText: '₹ ',
                  ),
                ),
              ],
            ),
            PurchasePanel(
              title: 'Summary',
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
                const SizedBox(height: 12),
                TextField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Notes (optional)'),
                ),
              ],
            ),
          ],
        ),
      ),
      // Total and actions stay visible while filling the bill.
      bottomNavigationBar: Material(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Text('Total', style: theme.textTheme.titleMedium),
                    const Spacer(),
                    Text(Money.format(p.grandTotalPaise),
                        style: theme.textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _run(business, suppliers, (p, bid, uid) async {
                          if (p.supplierId.isEmpty) {
                            throw const PostingException('Select a supplier.');
                          }
                          await ref
                              .read(purchaseRepositoryProvider)
                              .saveDraft(bid, p, uid);
                        }),
                        child: const Text('Save draft'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy
                            ? null
                            : () => _run(business, suppliers, (p, bid, uid) {
                          // Non-credit payments default to paying in full.
                          final fixed = (_mode != PaymentMode.credit &&
                              _paid.text.trim().isEmpty)
                              ? PurchaseCalc.build(
                            id: p.id,
                            supplierId: p.supplierId,
                            supplierName: p.supplierName,
                            supplierStateCode: p.supplierStateCode,
                            billNumber: p.billNumber,
                            billDate: p.billDate,
                            isGst: p.isGst,
                            businessStateCode: business.stateCode,
                            businessGstRegistered: business.isGstRegistered,
                            lines: _lines,
                            otherChargesPaise: p.otherChargesPaise,
                            paidPaise: p.grandTotalPaise,
                            paymentMode: p.paymentMode,
                            paidById: p.paidById,
                            paidByName: p.paidByName,
                            notes: p.notes,
                          )
                              : p;
                          return ref
                              .read(purchaseRepositoryProvider)
                              .post(bid, fixed, uid);
                        }),
                        child: _busy
                            ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                            : const Text('Post purchase'),
                      ),
                    ),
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

/// Dialog to add one purchase line.
class _LineDialog extends StatefulWidget {
  const _LineDialog({required this.items, required this.showGst});
  final List<Item> items;
  final bool showGst;

  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
  final _formKey = GlobalKey<FormState>();
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _discount = TextEditingController();
  String? _itemId;
  int _gst = 0;

  Item? get _item => widget.items.where((i) => i.id == _itemId).firstOrNull;

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    _discount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return AlertDialog(
      title: const Text('Add item'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _itemId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Item'),
                items: [
                  for (final i in widget.items)
                    DropdownMenuItem(value: i.id, child: Text(i.name)),
                ],
                validator: (v) => v == null ? 'Select an item' : null,
                onChanged: (v) => setState(() {
                  _itemId = v;
                  _gst = _item?.gstRateBp ?? 0;
                }),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _qty,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Quantity',
                  suffixText: item?.unit,
                ),
                validator: (v) {
                  final q = Quantity.parseToMilli(v ?? '');
                  return (q == null || q <= 0) ? 'Enter a quantity (max 3 decimals)' : null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Rate',
                  prefixText: '₹ ',
                  suffixText: item == null ? null : 'per ${item.unit}',
                ),
                validator: (v) =>
                Money.parseToPaise(v ?? '') == null ? 'Enter a valid rate' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _discount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Discount on this line (optional)',
                  prefixText: '₹ ',
                ),
                validator: (v) => (v == null || v.trim().isEmpty || Money.parseToPaise(v) != null)
                    ? null
                    : 'Enter a valid amount',
              ),
              if (widget.showGst) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  key: ValueKey(_gst),
                  initialValue: _gst,
                  decoration: const InputDecoration(labelText: 'GST rate'),
                  items: [
                    for (final bp in gstSlabsBp)
                      DropdownMenuItem(value: bp, child: Text(gstRateLabel(bp))),
                  ],
                  onChanged: (v) => setState(() => _gst = v ?? 0),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            final it = _item!;
            final gross = Quantity.lineAmount(
              Quantity.parseToMilli(_qty.text)!,
              Money.parseToPaise(_price.text)!,
            );
            final discount = Money.parseToPaise(_discount.text) ?? 0;
            if (discount > gross) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Discount cannot be more than the line amount.')),
              );
              return;
            }
            Navigator.pop(
              context,
              PurchaseLine(
                itemId: it.id!,
                itemName: it.name,
                unit: it.unit,
                hsnCode: it.hsnCode,
                qtyMilli: Quantity.parseToMilli(_qty.text)!,
                unitPricePaise: Money.parseToPaise(_price.text)!,
                discountPaise: discount,
                gstRateBp: widget.showGst ? _gst : 0,
              ),
            );
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}