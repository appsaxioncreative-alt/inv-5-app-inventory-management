import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/error_message.dart';
import '../../../core/utils/posting_guard.dart';
import '../../auth/data/auth_repository.dart';
import '../data/customer_repository.dart';
import '../domain/customer.dart';

class CustomerFormScreen extends ConsumerStatefulWidget {
  const CustomerFormScreen({super.key, this.customer});

  /// null = add a new customer.
  final Customer? customer;

  @override
  ConsumerState<CustomerFormScreen> createState() => _CustomerFormScreenState();
}

class _CustomerFormScreenState extends ConsumerState<CustomerFormScreen> {
  late final _name = TextEditingController(text: widget.customer?.name);
  late final _business =
  TextEditingController(text: widget.customer?.businessName);
  late final _phone = TextEditingController(text: widget.customer?.phone);
  late final _gst = TextEditingController(text: widget.customer?.gstNo);
  late final _email = TextEditingController(text: widget.customer?.email);
  late final _address = TextEditingController(text: widget.customer?.address);
  late final _notes = TextEditingController(text: widget.customer?.notes);
  late bool _active = widget.customer?.active ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _business, _phone, _gst, _email, _address, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      requireOnline(ref);
      await ref.read(customerRepositoryProvider).saveOrFind(
        Customer(
          id: widget.customer?.id,
          name: _name.text.trim(),
          businessName: _business.text.trim(),
          phone: _phone.text.trim(),
          gstNo: _gst.text.trim().toUpperCase(),
          email: _email.text.trim(),
          address: _address.text.trim(),
          notes: _notes.text.trim(),
          active: _active,
        ),
        user.uid,
      );
      if (mounted) Navigator.pop(context);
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
      appBar: AppBar(
          title: Text(
              widget.customer == null ? 'New customer' : 'Edit customer')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _section(Icons.person_outline, 'Customer', [
            _field(_name, 'Customer name'),
            _field(_business, 'Business name'),
            _field(_phone, 'Phone number', type: TextInputType.phone),
            _field(_email, 'Email (optional)',
                type: TextInputType.emailAddress),
          ]),
          _section(Icons.receipt_long_outlined, 'Billing', [
            _field(_gst, 'GST number (optional)', caps: true),
            _field(_address, 'Address', lines: 3),
          ]),
          _section(Icons.notes, 'Other details', [
            _field(_notes, 'Notes (optional)', lines: 2),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Active customer'),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
          ]),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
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
                child: _busy
                    ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                    : const Text('Save customer'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(TextEditingController controller, String label,
      {TextInputType? type, int lines = 1, bool caps = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          keyboardType: type,
          maxLines: lines,
          textCapitalization: caps
              ? TextCapitalization.characters
              : TextCapitalization.sentences,
          decoration: InputDecoration(labelText: label),
        ),
      );

  Widget _section(IconData icon, String title, List<Widget> children) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color.withValues(alpha: 0.15),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(width: 12),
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
    );
  }
}