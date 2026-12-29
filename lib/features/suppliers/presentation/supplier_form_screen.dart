import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/error_message.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/posting_guard.dart';
import '../../auth/data/auth_repository.dart';
import '../../business/data/business_repository.dart';
import '../../business/domain/business.dart';
import '../data/supplier_repository.dart';
import '../domain/supplier.dart';

class SupplierFormScreen extends ConsumerStatefulWidget {
  const SupplierFormScreen({super.key, this.supplier});
  final Supplier? supplier;

  @override
  ConsumerState<SupplierFormScreen> createState() => _SupplierFormScreenState();
}

class _SupplierFormScreenState extends ConsumerState<SupplierFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.supplier?.name);
  late final _gstin = TextEditingController(text: widget.supplier?.gstin);
  late final _state = TextEditingController(text: widget.supplier?.stateCode);
  late final _phone = TextEditingController(text: widget.supplier?.phone);
  late final _address = TextEditingController(text: widget.supplier?.address);
  final _opening = TextEditingController(text: '0');
  late bool _active = widget.supplier?.active ?? true;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.supplier != null;

  @override
  void dispose() {
    for (final c in [_name, _gstin, _state, _phone, _address, _opening]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final bid = ref.read(businessIdProvider);
    final user = ref.read(authRepositoryProvider).currentUser;
    if (bid == null || user == null) return;

    final gstin = _gstin.text.trim().toUpperCase();
    final stateCode = gstin.length >= 2 ? gstin.substring(0, 2) : _state.text.trim();

    final supplier = Supplier(
      id: widget.supplier?.id,
      name: _name.text.trim(),
      gstin: gstin,
      stateCode: stateCode,
      phone: _phone.text.trim(),
      address: _address.text.trim(),
      active: _active,
    );

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      requireOnline(ref);
      final repo = ref.read(supplierRepositoryProvider);
      if (_isEdit) {
        await repo.update(bid, supplier);
      } else {
        await repo.create(
          bid,
          supplier,
          uid: user.uid,
          openingBalancePaise: Money.parseToPaise(_opening.text) ?? 0,
        );
      }
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit supplier' : 'New supplier')),
      body: SafeArea(
        bottom: false,
        child: Form(
          key: _formKey,
          // Not a ListView: every field must stay built to be validated.
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _panel(
                  icon: Icons.storefront_outlined,
                  title: 'Supplier',
                  children: [
                    TextFormField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Supplier name'),
                      validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Phone'),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _address,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Address'),
                    ),
                  ],
                ),
                _panel(
                  icon: Icons.receipt_long_outlined,
                  title: 'GST details',
                  children: [
                    TextFormField(
                      controller: _gstin,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 15,
                      decoration: const InputDecoration(labelText: 'GSTIN (optional)'),
                      validator: (v) {
                        final value = (v ?? '').trim().toUpperCase();
                        if (value.isEmpty) return null;
                        return isValidGstinFormat(value)
                            ? null
                            : 'Invalid GSTIN format';
                      },
                    ),
                    TextFormField(
                      controller: _state,
                      keyboardType: TextInputType.number,
                      maxLength: 2,
                      decoration: const InputDecoration(
                        labelText: 'State code (taken from GSTIN if given)',
                      ),
                    ),
                  ],
                ),
                if (!_isEdit)
                  _panel(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'Opening balance',
                    children: [
                      TextFormField(
                        controller: _opening,
                        keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Amount we already owe them',
                          prefixText: '₹ ',
                        ),
                        validator: (v) => Money.parseToPaise(v ?? '') == null
                            ? 'Enter a valid amount'
                            : null,
                      ),
                    ],
                  ),
                if (_isEdit)
                  _panel(
                    icon: Icons.toggle_on_outlined,
                    title: 'Status',
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Active'),
                        subtitle: const Text(
                            'Inactive suppliers cannot be used on new purchases'),
                        value: _active,
                        onChanged: (v) => setState(() => _active = v),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Material(
        color: scheme.surfaceContainer,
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
                  Text(_error!, style: TextStyle(color: scheme.error)),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(_isEdit ? 'Save changes' : 'Add supplier'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Rounded, bordered section with a title.
  Widget _panel({
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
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
              Row(
                children: [
                  Icon(icon, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(title,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}