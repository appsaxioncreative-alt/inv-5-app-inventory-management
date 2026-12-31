import 'package:flutter/material.dart';

import '../../../core/utils/error_message.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/quantity.dart';
import '../../items/domain/item.dart';
import '../../stock/data/stock_ops.dart';
import '../../stock/data/stock_repository.dart';
import '../../stock/presentation/batch_picker_dialog.dart';
import '../domain/sale.dart';

// -----------------------------------------------------------------------------
// SALE LINE DIALOG
// -----------------------------------------------------------------------------

class SaleLineDialog extends StatefulWidget {
  const SaleLineDialog({
    super.key,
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
  State<SaleLineDialog> createState() =>
      _SaleLineDialogState();
}

class _SaleLineDialogState extends State<SaleLineDialog> {
  final _formKey = GlobalKey<FormState>();

  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _discount = TextEditingController();

  String? _itemId;
  int _gst = 0;
  Map<String, int>? _manual;

  Item? get _item =>
      widget.items
          .where((item) => item.id == _itemId)
          .firstOrNull;

  int _available(String itemId) {
    return widget.batches
        .where((batch) => batch.itemId == itemId)
        .fold(
      0,
          (total, batch) =>
      total +
          batch.remainingQtyMilli -
          (widget.reserved[batch.id] ?? 0),
    );
  }

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    _discount.dispose();
    super.dispose();
  }

  Future<void> _chooseBatches() async {
    final item = _item;
    final quantity =
    Quantity.parseToMilli(_qty.text);

    if (item == null ||
        quantity == null ||
        quantity <= 0) {
      _snack(
        'Choose the item and quantity first.',
      );
      return;
    }

    final picked = await showBatchPicker(
      context,
      itemName: item.name,
      unit: item.unit,
      batches: widget.batches
          .where((batch) => batch.itemId == item.id)
          .toList(),
      requiredMilli: quantity,
      reserved: widget.reserved,
      initial: _manual,
    );

    if (picked != null && mounted) {
      setState(() {
        _manual = picked;
      });
    }
  }

  void _add() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final item = _item!;
    final quantity =
    Quantity.parseToMilli(_qty.text)!;
    final price =
    Money.parseToPaise(_price.text)!;
    final discount =
        Money.parseToPaise(_discount.text) ?? 0;

    if (discount >
        Quantity.lineAmount(quantity, price)) {
      _snack(
        'Discount cannot be more than the line amount.',
      );
      return;
    }

    final batches = widget.batches
        .where((batch) => batch.itemId == item.id)
        .toList();

    try {
      final allocations = _manual != null
          ? allocateManual(
        batches,
        _manual!,
        quantity,
        reserved: widget.reserved,
        itemName: item.name,
      )
          : allocateFifo(
        batches,
        quantity,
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
          qtyMilli: quantity,
          unitPricePaise: price,
          discountPaise: discount,
          gstRateBp:
          item.taxType == 'taxable' ? _gst : 0,
          taxType: item.taxType,
          allocations: allocations,
        ),
      );
    } on PostingException catch (e) {
      _snack(e.message);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;

    final inStock = widget.stock
        .where((stock) => stock.qtyMilli > 0)
        .map((stock) => stock.itemId)
        .toSet();

    final sellable = widget.items
        .where((item) => inStock.contains(item.id))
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
                  for (final item in sellable)
                    DropdownMenuItem(
                      value: item.id,
                      child: Text(item.name),
                    ),
                ],
                validator: (value) =>
                value == null
                    ? 'Select an item'
                    : null,
                onChanged: (value) {
                  setState(() {
                    _itemId = value;
                    _manual = null;

                    final selected = _item;
                    _gst = selected?.gstRateBp ?? 0;

                    _price.text =
                    (selected == null ||
                        selected.sellingPricePaise == 0)
                        ? ''
                        : Money.format(
                      selected.sellingPricePaise,
                      symbol: false,
                    );
                  });
                },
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
                      'In stock: '
                          '${Quantity.format(_available(item.id!))} '
                          '${item.unit}',
                      style:
                      Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),

              const SizedBox(height: 12),

              TextFormField(
                controller: _qty,
                onChanged: (_) {
                  setState(() {
                    _manual = null;
                  });
                },
                keyboardType:
                const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Quantity',
                  suffixText: item?.unit,
                ),
                validator: (value) {
                  final quantity =
                  Quantity.parseToMilli(value ?? '');

                  if (quantity == null || quantity <= 0) {
                    return 'Enter a quantity (max 3 decimals)';
                  }

                  if (item != null &&
                      quantity > _available(item.id!)) {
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
                validator: (value) =>
                Money.parseToPaise(value ?? '') == null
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
                  labelText:
                  'Discount on this line (optional)',
                  prefixText: '₹ ',
                ),
                validator: (value) =>
                (value == null ||
                    value.trim().isEmpty ||
                    Money.parseToPaise(value) != null)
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
                    for (final rate in gstSlabsBp)
                      DropdownMenuItem(
                        value: rate,
                        child: Text(gstRateLabel(rate)),
                      ),
                  ],
                  onChanged: (value) {
                    setState(() {
                      _gst = value ?? 0;
                    });
                  },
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