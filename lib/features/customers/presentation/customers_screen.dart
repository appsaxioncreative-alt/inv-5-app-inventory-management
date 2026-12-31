import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/error_message.dart';
import '../data/customer_repository.dart';
import '../domain/customer.dart';
import 'customer_form_screen.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  String _query = '';

  void _open([Customer? customer]) => Navigator.push(
    context,
    MaterialPageRoute(
        builder: (_) => CustomerFormScreen(customer: customer)),
  );

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(customersProvider);
    final scheme = Theme.of(context).colorScheme;
    final q = _query.toLowerCase();
    final list = (async.valueOrNull ?? const <Customer>[])
        .where((c) => '${c.name} ${c.businessName} ${c.phone} ${c.gstNo}'
        .toLowerCase()
        .contains(q))
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Customers')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _open,
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Add customer'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          TextField(
            onChanged: (v) => setState(() => _query = v.trim()),
            decoration: const InputDecoration(
              labelText: 'Search name, business, phone or GST',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 12),
          if (async.hasError)
            Text(errorMessage(async.error!),
                style: TextStyle(color: scheme.error))
          else if (async.isLoading)
            const Center(child: CircularProgressIndicator())
          else if (list.isEmpty)
              Text(q.isEmpty
                  ? 'No customers yet. Tap Add customer to create one.'
                  : 'No customer matches your search.'),
          for (final c in list)
            Card(
              elevation: 0,
              color: scheme.surfaceContainerLow,
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              child: ListTile(
                onTap: () => _open(c),
                leading: CircleAvatar(
                  backgroundColor: scheme.primary.withValues(alpha: 0.15),
                  foregroundColor: scheme.primary,
                  child: Text(c.name.isEmpty
                      ? '?'
                      : c.name.characters.first.toUpperCase()),
                ),
                title: Text(c.name),
                subtitle: Text([
                  if (c.businessName.isNotEmpty) c.businessName,
                  if (c.phone.isNotEmpty) c.phone,
                  if (c.gstNo.isNotEmpty) 'GST: ${c.gstNo}',
                  if (!c.active) 'Inactive',
                ].join('\n')),
                trailing: const Icon(Icons.chevron_right),
              ),
            ),
        ],
      ),
    );
  }
}