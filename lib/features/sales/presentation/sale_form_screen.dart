
import '../../business/domain/business.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/utils/date_format.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/posting_guard.dart';
import '../../../core/utils/quantity.dart';
import '../../auth/data/auth_repository.dart';
import '../../business/data/business_repository.dart';
import '../../items/data/item_repository.dart';
import '../../items/domain/item.dart';
import '../../purchases/domain/purchase.dart' show PaymentMode;
import '../../stock/data/stock_ops.dart';
import '../../stock/data/stock_repository.dart';
import '../../stock/presentation/batch_picker_dialog.dart';
import '../data/sale_repository.dart';
import '../domain/sale.dart';
import 'sales_ui.dart';

// New bill (channel "sale") or quick delivery sheet (channel "delivery").
class SaleFormScreen extends ConsumerStatefulWidget {
  const SaleFormScreen({super.key, this.channel = SaleChannel.sale});

  final String channel;

  @override
  ConsumerState<SaleFormScreen> createState() => _SaleFormScreenState();
}

class _SaleFormScreenState extends ConsumerState<SaleFormScreen> {
  final _customer = TextEditingController();
  final _phone = TextEditingController();
  final _paid = TextEditingController();
  final _notes = TextEditingController();
  final _gstin = TextEditingController();
  final _state = TextEditingController();

  String get _gstinText => _gstin.text.trim().toUpperCase();

  String get _homeState =>
      ref.read(activeBusinessProvider).valueOrNull?.stateCode ?? '';

  bool get _autoState =>
      isValidGstinFormat(_gstinText) && _homeState.isNotEmpty;

  bool get _otherState =>
      _autoState ? !_gstinText.startsWith(_homeState) : _interState;

  DateTime _date = DateTime.now();
  bool _isGst = false;
  bool _interState = false;
  String _mode = PaymentMode.cash;
  final List<SaleLine> _lines = [];
  bool _busy = false;
  String? _error;

  bool get _isDelivery => widget.channel == SaleChannel.delivery;

  @override
  void dispose() {
    for (final c in [
      _customer,
      _phone,
      _paid,
      _notes,
      _gstin,
      _state,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Sale _current() {
    final grandPreview = SaleCalc.build(
      channel: widget.channel,
      customerName: '',
      date: _date,
      isGst: _isGst && !_isDelivery,
      interState: _interState,
      lines: _lines,
      paidPaise: 0,
      paymentMode: _mode,
    ).grandTotalPaise;

    final typedPaid = Money.parseToPaise(_paid.text);

    // Delivery and cash/bank bills default to "received in full".
    final inFull = _isDelivery ||
        (_mode != PaymentMode.credit && _paid.text.trim().isEmpty);

    return SaleCalc.build(
      channel: widget.channel,
      customerName: _customer.text.trim(),
      customerPhone: _phone.text.trim(),
      date: _date,
      isGst: _isGst && !_isDelivery,
      interState: _otherState,
      customerGstin: _isGst && !_isDelivery ? _gstinText : '',
      placeOfSupply: !_isGst || _isDelivery
          ? ''
          : _autoState
          ? _gstinText.substring(0, 2)
          : _otherState
          ? _state.text.trim()
          : _homeState,
      lines: _lines,
      paidPaise: inFull ? grandPreview : (typedPaid ?? 0),
      paymentMode: _isDelivery ? PaymentMode.cash : _mode,
      notes: _notes.text.trim(),
    );
  }

  Future<void> _addLine(
      List<Item> items,
      List<StockBatch> batches,
      ) async {
    final stock = ref.read(itemStockProvider);
    final reserved = reservedOf([
      for (final l in _lines) l.allocations,
    ]);

    final line = await showDialog<SaleLine>(
      context: context,
      builder: (_) => _SaleLineDialog(
        items: items,
        stock: stock,
        batches: batches,
        reserved: reserved,
        showGst: _isGst && !_isDelivery,
      ),
    );

    if (line != null && mounted) {
      setState(() => _lines.add(line));
    }
  }

  Future<void> _post() async {
    final bid = ref.read(businessIdProvider);
    final user = ref.read(authRepositoryProvider).currentUser;

    if (bid == null || user == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      requireOnline(ref);

      if (_isGst && !_isDelivery) {
        if (_gstinText.isNotEmpty &&
            !isValidGstinFormat(_gstinText)) {
          throw const PostingException('Check the customer GSTIN.');
        }

        if (_otherState &&
            !_autoState &&
            !RegExp(r'^[0-9]{2}$').hasMatch(_state.text.trim())) {
          throw const PostingException(
            'Enter the 2-digit state code.',
          );
        }
      }

      await ref.read(saleRepositoryProvider).post(
        bid,
        _current(),
        user.uid,
      );

      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorMessage(e));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = (ref.watch(itemsProvider).valueOrNull ??
        const <Item>[])
        .where((i) => i.kind == ItemKind.finished && i.active)
        .toList();

    final batches =
        ref.watch(stockBatchesProvider).valueOrNull ??
            const <StockBatch>[];

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = _current();

    // Read the saved UPI ID from the existing business provider.
    final upiId = ref.watch(businessUpiIdProvider).valueOrNull;
    final business =
        ref.watch(activeBusinessProvider).valueOrNull;

    // Generate a dynamic UPI payment QR using the final bill amount.
    final upiQrData =
    (upiId != null && upiId.trim().isNotEmpty &&
        s.grandTotalPaise > 0)
        ? Uri(
      scheme: 'upi',
      host: 'pay',
      queryParameters: {
        'pa': upiId.trim(),
        'pn': business?.name ?? 'Business',
        'am': (s.grandTotalPaise / 100)
            .toStringAsFixed(2),
        'cu': 'INR',
      },
    ).toString()
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isDelivery ? 'New delivery' : 'New bill'),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            SalePanel(
              title: _isDelivery ? 'Delivery details' : 'Customer',
              icon: _isDelivery
                  ? Icons.local_shipping_outlined
                  : Icons.person_outline,
              children: [
                TextField(
                  controller: _customer,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: _isDelivery
                        ? 'Delivered to / route (optional)'
                        : 'Customer name (optional)',
                  ),
                ),
                if (!_isDelivery) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Phone (optional)',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(
                    Icons.calendar_today,
                    size: 18,
                  ),
                  label: Text(formatDate(_date)),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _date,
                      firstDate: DateTime(2000),
                      lastDate:
                      DateTime.now().add(const Duration(days: 1)),
                    );

                    if (picked != null) {
                      setState(() => _date = picked);
                    }
                  },
                ),
                if (!_isDelivery) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('GST bill'),
                    subtitle: const Text(
                      'Adds GST at each item\'s rate',
                    ),
                    value: _isGst,
                    onChanged: (v) =>
                        setState(() => _isGst = v),
                  ),
                  if (_isGst)
                    TextField(
                      controller: _gstin,
                      textCapitalization:
                      TextCapitalization.characters,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Customer GSTIN (blank for B2C)',
                      ),
                    ),
                  if (_isGst && _otherState && !_autoState)
                    TextField(
                      controller: _state,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText:
                        'Customer state code (2 digits)',
                      ),
                    ),
                  if (_isGst)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Customer is in another state',
                      ),
                      subtitle: Text(
                        _otherState
                            ? 'IGST applies'
                            : 'CGST + SGST apply',
                      ),
                      value: _otherState,
                      onChanged: _autoState
                          ? null
                          : (v) =>
                          setState(() => _interState = v),
                    ),
                ],
              ],
            ),
            SalePanel(
              title: 'Items',
              icon: Icons.shopping_bag_outlined,
              children: [
                if (items.isEmpty)
                  const Text(
                    'Add a finished product first (More > Items).',
                  ),
                for (var i = 0; i < _lines.length; i++) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment:
                          CrossAxisAlignment.start,
                          children: [
                            Text(
                              _lines[i].itemName,
                              style: theme.textTheme.titleSmall,
                            ),
                            Text(
                              '${Quantity.format(_lines[i].qtyMilli)} '
                                  '${_lines[i].unit} × '
                                  '${Money.format(_lines[i].unitPricePaise)}'
                                  '${_lines[i].discountPaise > 0 ? ' − ${Money.format(_lines[i].discountPaise)}' : ''}',
                            ),
                            const SizedBox(height: 4),
                            ProfitPill(
                              paise: _lines[i].profitPaise,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        Money.format(_lines[i].taxablePaise),
                        style: theme.textTheme.titleSmall,
                      ),
                      IconButton(
                        tooltip: 'Remove item',
                        icon: const Icon(Icons.close),
                        onPressed: () =>
                            setState(() => _lines.removeAt(i)),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                ],
                FilledButton.tonalIcon(
                  onPressed: items.isEmpty
                      ? null
                      : () => _addLine(items, batches),
                  icon: const Icon(Icons.add),
                  label: const Text('Add item'),
                ),
              ],
            ),
            if (!_isDelivery)
              SalePanel(
                title: 'Payment',
                icon: Icons.payments_outlined,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _mode,
                    decoration: const InputDecoration(
                      labelText: 'Payment',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: PaymentMode.cash,
                        child: Text('Received in cash'),
                      ),
                      DropdownMenuItem(
                        value: PaymentMode.bank,
                        child: Text('Received by bank'),
                      ),
                      DropdownMenuItem(
                        value: PaymentMode.credit,
                        child: Text(
                          'On credit (receive later)',
                        ),
                      ),
                    ],
                    onChanged: (v) => setState(
                          () => _mode = v ?? PaymentMode.cash,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _paid,
                    onChanged: (_) => setState(() {}),
                    keyboardType:
                    const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: _mode == PaymentMode.credit
                          ? 'Advance received now (optional)'
                          : 'Amount received now',
                      helperText: _mode == PaymentMode.credit
                          ? null
                          : 'Leave empty to receive the full ${Money.format(s.grandTotalPaise)}',
                      prefixText: '₹ ',
                    ),
                  ),
                ],
              ),
            SalePanel(
              title: 'Summary',
              icon: Icons.receipt_long_outlined,
              children: [
                AmountRow('Sales (before GST)', s.subtotalPaise),
                if (s.cgstPaise != 0)
                  AmountRow('CGST', s.cgstPaise),
                if (s.sgstPaise != 0)
                  AmountRow('SGST', s.sgstPaise),
                if (s.igstPaise != 0)
                  AmountRow('IGST', s.igstPaise),
                if (s.roundOffPaise != 0)
                  AmountRow('Round off', s.roundOffPaise),
                const Divider(),
                AmountRow('Cost of goods', s.costPaise),
                const SizedBox(height: 12),
                TextField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),

      // QR code and total remain visible at the bottom.
      bottomNavigationBar: Material(
        color: scheme.surfaceContainer,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(24),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (upiQrData != null) ...[
                  Center(
                    child: Column(
                      children: [
                        Text(
                          'Scan to pay',
                          style:
                          theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius:
                            BorderRadius.circular(16),
                          ),
                          child: QrImageView(
                            data: upiQrData,
                            size: 145,
                            backgroundColor: Colors.white,
                            errorCorrectionLevel:
                            QrErrorCorrectLevel.M,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          Money.format(s.grandTotalPaise),
                          style:
                          theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ] else ...[
                  Text(
                    upiId == null || upiId.trim().isEmpty
                        ? 'Set up your UPI ID in More → Payment settings to display a payment QR.'
                        : 'Add items to generate the payment QR.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                ],
                if (_error != null) ...[
                  Text(
                    _error!,
                    style: TextStyle(color: scheme.error),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    ProfitPill(paise: s.profitPaise),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        Money.format(s.grandTotalPaise),
                        textAlign: TextAlign.end,
                        style:
                        theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed:
                  (_busy || _lines.isEmpty) ? null : _post,
                  child: _busy
                      ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                    ),
                  )
                      : Text(
                    _isDelivery
                        ? 'Save delivery'
                        : 'Post bill',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Dialog to add one sale line: item, quantity, price and (optionally) batches.
class _SaleLineDialog extends StatefulWidget {
  const _SaleLineDialog({
    required this.items,
    required this.stock,
    required this.batches,
    required this.reserved,
    required this.showGst,
  });

  final List<Item> items;
  final List<ItemStock> stock;
  final List<StockBatch> batches;
  final Map<String, int> reserved;
  final bool showGst;

  @override
  State<_SaleLineDialog> createState() => _SaleLineDialogState();
}

class _SaleLineDialogState extends State<_SaleLineDialog> {
  final _formKey = GlobalKey<FormState>();
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _discount = TextEditingController();

  String? _itemId;
  int _gst = 0;
  Map<String, int>? _manual;

  Item? get _item =>
      widget.items.where((i) => i.id == _itemId).firstOrNull;

  int _available(String itemId) => widget.batches
      .where((b) => b.itemId == itemId)
      .fold(
    0,
        (s, b) =>
    s +
        b.remainingQtyMilli -
        (widget.reserved[b.id] ?? 0),
  );

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    _discount.dispose();
    super.dispose();
  }

  Future<void> _chooseBatches() async {
    final item = _item;
    final q = Quantity.parseToMilli(_qty.text);

    if (item == null || q == null || q <= 0) {
      _snack('Choose the item and quantity first.');
      return;
    }

    final picked = await showBatchPicker(
      context,
      itemName: item.name,
      unit: item.unit,
      batches: widget.batches
          .where((b) => b.itemId == item.id)
          .toList(),
      requiredMilli: q,
      reserved: widget.reserved,
      initial: _manual,
    );

    if (picked != null && mounted) {
      setState(() => _manual = picked);
    }
  }

  void _add() {
    if (!_formKey.currentState!.validate()) return;

    final item = _item!;
    final qty = Quantity.parseToMilli(_qty.text)!;
    final price = Money.parseToPaise(_price.text)!;
    final discount = Money.parseToPaise(_discount.text) ?? 0;

    if (discount > Quantity.lineAmount(qty, price)) {
      _snack('Discount cannot be more than the line amount.');
      return;
    }

    final batches =
    widget.batches.where((b) => b.itemId == item.id).toList();

    try {
      final allocations = _manual != null
          ? allocateManual(
        batches,
        _manual!,
        qty,
        reserved: widget.reserved,
        itemName: item.name,
      )
          : allocateFifo(
        batches,
        qty,
        reserved: widget.reserved,
        itemName: item.name,
      );

      Navigator.pop(
        context,
        SaleLine(
          itemId: item.id!,
          itemName: item.name,
          unit: item.unit,
          hsnCode: item.hsnCode,
          qtyMilli: qty,
          unitPricePaise: price,
          discountPaise: discount,
          gstRateBp: item.taxType == 'taxable' ? _gst : 0,
          taxType: item.taxType,
          allocations: allocations,
        ),
      );
    } on PostingException catch (e) {
      _snack(e.message);
    }
  }

  void _snack(String m) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(m)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;

    final inStock = widget.stock
        .where((s) => s.qtyMilli > 0)
        .map((s) => s.itemId)
        .toSet();

    final sellable = widget.items
        .where((i) => inStock.contains(i.id))
        .toList();

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
      ),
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
                decoration: const InputDecoration(
                  labelText: 'Finished product',
                ),
                items: [
                  for (final i in sellable)
                    DropdownMenuItem(
                      value: i.id,
                      child: Text(i.name),
                    ),
                ],
                validator: (v) =>
                v == null ? 'Select an item' : null,
                onChanged: (v) => setState(() {
                  _itemId = v;
                  _manual = null;

                  final it = _item;
                  _gst = it?.gstRateBp ?? 0;

                  _price.text =
                  (it == null || it.sellingPricePaise == 0)
                      ? ''
                      : Money.format(
                    it.sellingPricePaise,
                    symbol: false,
                  );
                }),
              ),
              if (sellable.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'No finished goods in stock. Produce something first.',
                  ),
                ),
              if (item != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'In stock: ${Quantity.format(_available(item.id!))} ${item.unit}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _qty,
                onChanged: (_) => setState(() => _manual = null),
                keyboardType:
                const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Quantity',
                  suffixText: item?.unit,
                ),
                validator: (v) {
                  final q = Quantity.parseToMilli(v ?? '');

                  if (q == null || q <= 0) {
                    return 'Enter a quantity (max 3 decimals)';
                  }

                  if (item != null && q > _available(item.id!)) {
                    return 'Not enough stock';
                  }

                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _price,
                keyboardType:
                const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Selling price',
                  prefixText: '₹ ',
                  suffixText:
                  item == null ? null : 'per ${item.unit}',
                ),
                validator: (v) =>
                Money.parseToPaise(v ?? '') == null
                    ? 'Enter a valid price'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _discount,
                keyboardType:
                const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Discount on this line (optional)',
                  prefixText: '₹ ',
                ),
                validator: (v) =>
                (v == null ||
                    v.trim().isEmpty ||
                    Money.parseToPaise(v) != null)
                    ? null
                    : 'Enter a valid amount',
              ),
              if (widget.showGst) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  key: ValueKey(_gst),
                  initialValue: _gst,
                  decoration: const InputDecoration(
                    labelText: 'GST rate',
                  ),
                  items: [
                    for (final bp in gstSlabsBp)
                      DropdownMenuItem(
                        value: bp,
                        child: Text(gstRateLabel(bp)),
                      ),
                  ],
                  onChanged: (v) =>
                      setState(() => _gst = v ?? 0),
                ),
              ],
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: _chooseBatches,
                  child: Text(
                    _manual == null
                        ? 'Batches: oldest first'
                        : 'Batches: custom (${_manual!.length})',
                  ),
                ),
              ),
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
          onPressed: _add,
          child: const Text('Add'),
        ),
      ],
    );
  }
}
