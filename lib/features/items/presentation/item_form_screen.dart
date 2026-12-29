import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/error_message.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/posting_guard.dart';
import '../../auth/data/auth_repository.dart';
import '../../business/data/business_repository.dart';
import '../data/item_repository.dart';
import '../domain/item.dart';

class ItemFormScreen extends ConsumerStatefulWidget {
  const ItemFormScreen({super.key, this.item});
  final Item? item;

  @override
  ConsumerState<ItemFormScreen> createState() => _ItemFormScreenState();
}

class _ItemFormScreenState extends ConsumerState<ItemFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name);
  late final _hsn = TextEditingController(text: widget.item?.hsnCode);
  late final _price = TextEditingController(
    text: (widget.item?.sellingPricePaise ?? 0) == 0
        ? ''
        : Money.format(widget.item!.sellingPricePaise, symbol: false),
  );
  late String _kind = widget.item?.kind ?? ItemKind.raw;
  late String _unit = widget.item?.unit ?? 'kg';
  late int _gst = widget.item?.gstRateBp ?? 0;
  late String _taxType = widget.item?.taxType ?? 'taxable';
  late bool _active = widget.item?.active ?? true;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.item != null;

  @override
  void dispose() {
    _name.dispose();
    _hsn.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final bid = ref.read(businessIdProvider);
    final user = ref.read(authRepositoryProvider).currentUser;
    if (bid == null || user == null) return;

    final item = Item(
      id: widget.item?.id,
      name: _name.text.trim(),
      kind: _kind,
      unit: _unit,
      hsnCode: _hsn.text.trim(),
      gstRateBp: _taxType == 'taxable' ? _gst : 0,
      taxType: _taxType,
      sellingPricePaise:
          _kind == ItemKind.finished ? (Money.parseToPaise(_price.text) ?? 0) : 0,
      active: _active,
    );

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      requireOnline(ref);
      final repo = ref.read(itemRepositoryProvider);
      if (_isEdit) {
        await repo.update(bid, item);
      } else {
        await repo.create(bid, item, user.uid);
      }
      if (mounted) context.pop();
    } catch (e) {
      setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit item' : 'New item')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Item name'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _kind,
                decoration: const InputDecoration(labelText: 'Type'),
                items: [
                  for (final k in [ItemKind.raw, ItemKind.finished])
                    DropdownMenuItem(value: k, child: Text(ItemKind.label(k))),
                ],
                onChanged: (v) => setState(() => _kind = v ?? ItemKind.raw),
              ),
              if (_kind == ItemKind.finished) ...[
                const SizedBox(height: 14),
                TextFormField(
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Selling price per unit',
                    prefixText: '₹ ',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty || Money.parseToPaise(v) != null)
                      ? null
                      : 'Enter a valid amount',
                ),
              ],
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _unit,
                decoration: const InputDecoration(labelText: 'Unit'),
                items: [
                  for (final u in itemUnits) DropdownMenuItem(value: u, child: Text(u)),
                ],
                onChanged: _isEdit ? null : (v) => setState(() => _unit = v ?? 'kg'),
              ),
              if (_isEdit)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('The unit cannot be changed after the item is created.',
                      style: TextStyle(fontSize: 12)),
                ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _hsn,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'HSN code (optional)'),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _taxType,
                decoration: const InputDecoration(labelText: 'Tax type'),
                items: const [
                  DropdownMenuItem(value: 'taxable', child: Text('Taxable')),
                  DropdownMenuItem(value: 'exempt', child: Text('Exempt')),
                  DropdownMenuItem(value: 'nil', child: Text('Nil-rated')),
                  DropdownMenuItem(value: 'nongst', child: Text('Non-GST')),
                ],
                onChanged: (v) => setState(() => _taxType = v ?? 'taxable'),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                initialValue: _gst,
                decoration: const InputDecoration(labelText: 'Default GST rate'),
                items: [
                  for (final bp in gstSlabsBp)
                    DropdownMenuItem(value: bp, child: Text(gstRateLabel(bp))),
                ],
                onChanged: (v) => setState(() => _gst = v ?? 0),
              ),
              if (_isEdit)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active'),
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: Text(_isEdit ? 'Save changes' : 'Add item'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
