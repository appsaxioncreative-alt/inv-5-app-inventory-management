import 'package:flutter/material.dart';

import '../../../core/utils/date_format.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/quantity.dart';
import '../data/stock_ops.dart';
import '../data/stock_repository.dart';

/// Lets the user pick exactly how much to take from each batch.
/// Returns {batchId: qtyMilli} (only positive entries), or null if cancelled.
Future<Map<String, int>?> showBatchPicker(
  BuildContext context, {
  required String itemName,
  required String unit,
  required List<StockBatch> batches,
  required int requiredMilli,
  Map<String, int> reserved = const {},
  Map<String, int>? initial,
}) {
  return showDialog<Map<String, int>>(
    context: context,
    builder: (_) => _BatchPicker(
      itemName: itemName,
      unit: unit,
      batches: batches,
      requiredMilli: requiredMilli,
      reserved: reserved,
      initial: initial,
    ),
  );
}

class _BatchPicker extends StatefulWidget {
  const _BatchPicker({
    required this.itemName,
    required this.unit,
    required this.batches,
    required this.requiredMilli,
    required this.reserved,
    required this.initial,
  });

  final String itemName;
  final String unit;
  final List<StockBatch> batches;
  final int requiredMilli;
  final Map<String, int> reserved;
  final Map<String, int>? initial;

  @override
  State<_BatchPicker> createState() => _BatchPickerState();
}

class _BatchPickerState extends State<_BatchPicker> {
  late final List<StockBatch> _sorted = [...widget.batches]..sort(compareBatchAge);
  late final Map<String, TextEditingController> _ctrl = {
    for (final b in _sorted)
      b.id: TextEditingController(
        text: (widget.initial?[b.id] ?? 0) > 0
            ? Quantity.format(widget.initial![b.id]!)
            : '',
      ),
  };
  String? _error;

  int _free(StockBatch b) => b.remainingQtyMilli - (widget.reserved[b.id] ?? 0);

  int _picked() => _ctrl.values
      .fold(0, (sum, c) => sum + (Quantity.parseToMilli(c.text) ?? 0));

  void _fillOldest() {
    var need = widget.requiredMilli;
    for (final b in _sorted) {
      final take = need <= 0 ? 0 : (_free(b) < need ? _free(b) : need);
      _ctrl[b.id]!.text = take > 0 ? Quantity.format(take) : '';
      need -= take;
    }
    setState(() => _error = null);
  }

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _confirm() {
    final result = <String, int>{};
    for (final b in _sorted) {
      final text = _ctrl[b.id]!.text.trim();
      if (text.isEmpty) continue;
      final q = Quantity.parseToMilli(text);
      if (q == null) {
        setState(() => _error = 'Check the quantity typed for one of the batches.');
        return;
      }
      if (q > _free(b)) {
        setState(() => _error = 'A batch has less stock than you typed.');
        return;
      }
      if (q > 0) result[b.id] = q;
    }
    if (_picked() != widget.requiredMilli) {
      setState(() => _error =
          'The batches must add up to exactly ${Quantity.format(widget.requiredMilli)} ${widget.unit}.');
      return;
    }
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final picked = _picked();
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text('Choose batches: ${widget.itemName}'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Need ${Quantity.format(widget.requiredMilli)} ${widget.unit} · '
              'selected ${Quantity.format(picked)}',
              style: TextStyle(
                color: picked == widget.requiredMilli
                    ? theme.colorScheme.primary
                    : theme.colorScheme.error,
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _fillOldest,
                child: const Text('Fill oldest first'),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final b in _sorted)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${b.purchaseNumber}'
                                  '${b.receivedDate == null ? '' : ' · ${formatDate(b.receivedDate!)}'}',
                                ),
                                Text(
                                  '${Quantity.format(_free(b))} ${b.unit} free · '
                                  '${Money.format(b.unitCostPaise)} each',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: 84,
                            child: TextField(
                              controller: _ctrl[b.id],
                              onChanged: (_) => setState(() => _error = null),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                isDense: true,
                                hintText: '0',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _confirm, child: const Text('Use these batches')),
      ],
    );
  }
}
