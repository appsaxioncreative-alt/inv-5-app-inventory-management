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
import '../../business/domain/business.dart';
import '../../customers/data/customer_repository.dart';
import '../../customers/domain/customer.dart';
import '../../items/data/item_repository.dart';
import '../../items/domain/item.dart';
import '../../purchases/domain/purchase.dart' show PaymentMode;
import '../../stock/data/stock_ops.dart';
import '../../stock/data/stock_repository.dart';
import '../../stock/presentation/batch_picker_dialog.dart';
import '../data/sale_repository.dart';
import '../domain/sale.dart';
import 'previous_due_box.dart';
import 'sale_line_dialog.dart';
import 'sales_ui.dart';

class SaleFormScreen extends ConsumerStatefulWidget {
  const SaleFormScreen({
    super.key,
    this.channel = SaleChannel.sale,
  });

  final String channel;

  @override
  ConsumerState<SaleFormScreen> createState() =>
      _SaleFormScreenState();
}

class _SaleFormScreenState extends ConsumerState<SaleFormScreen> {
  final _customer = TextEditingController();
  final _phone = TextEditingController();
  final _paid = TextEditingController();
  final _notes = TextEditingController();
  final _gstin = TextEditingController();
  final _state = TextEditingController();
  final _businessName = TextEditingController();
  final _email = TextEditingController();
  final _address = TextEditingController();

  Customer? _selectedCustomer;

  /// Customer whose old due is being collected with this bill.
  String? _payDueFor;

  /// Old due added to this bill (0 when "Pay now" is off).
  int get _collectPaise {
    final id = _selectedCustomer?.id;

    if (_isDelivery || id == null || _payDueFor != id) return 0;

    return ref.read(customerDueProvider(id)).valueOrNull ?? 0;
  }

  String get _gstinText =>
      _gstin.text.trim().toUpperCase();

  String get _homeState =>
      ref.read(activeBusinessProvider).valueOrNull?.stateCode ?? '';

  bool get _autoState =>
      isValidGstinFormat(_gstinText) &&
          _homeState.isNotEmpty;

  bool get _otherState =>
      _autoState
          ? !_gstinText.startsWith(_homeState)
          : _interState;

  DateTime _date = DateTime.now();
  bool _isGst = false;
  bool _interState = false;
  String _mode = PaymentMode.cash;

  final List<SaleLine> _lines = [];

  bool _busy = false;
  String? _error;

  bool get _isDelivery =>
      widget.channel == SaleChannel.delivery;

  @override
  void dispose() {
    _customer.dispose();
    _phone.dispose();
    _paid.dispose();
    _notes.dispose();
    _gstin.dispose();
    _state.dispose();
    _businessName.dispose();
    _email.dispose();
    _address.dispose();

    super.dispose();
  }

  void _selectCustomer(Customer customer) {
    setState(() {
      _selectedCustomer = customer;

      _customer.text = customer.name;
      _businessName.text = customer.businessName;
      _phone.text = customer.phone;
      _gstin.text = customer.gstNo;
      _email.text = customer.email;
      _address.text = customer.address;

      _interState = customer.gstNo.length == 15 &&
          _homeState.isNotEmpty &&
          !customer.gstNo.startsWith(_homeState);
    });
  }

  void _clearCustomer() {
    setState(() {
      _selectedCustomer = null;
      _customer.clear();
      _businessName.clear();
      _phone.clear();
      _gstin.clear();
      _email.clear();
      _address.clear();
      _interState = false;
    });
  }

  Sale _current({String? customerId}) {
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

    final inFull = _isDelivery ||
        (_mode != PaymentMode.credit &&
            _paid.text.trim().isEmpty);

    final collect = _collectPaise;
    final received = inFull
        ? grandPreview + collect
        : (typedPaid ?? 0);
    final forBill =
    received > grandPreview ? grandPreview : received;
    final extra = received - forBill;

    return SaleCalc.build(
      channel: widget.channel,
      customerName: _customer.text.trim(),
      customerPhone: _phone.text.trim(),
      customerGstin:
      _isGst && !_isDelivery ? _gstinText : '',
      placeOfSupply: !_isGst || _isDelivery
          ? ''
          : _autoState
          ? _gstinText.substring(0, 2)
          : _otherState
          ? _state.text.trim()
          : _homeState,
      customerId: customerId,
      customerBusinessName: _businessName.text.trim(),
      customerEmail: _email.text.trim(),
      customerAddress: _address.text.trim(),
      date: _date,
      isGst: _isGst && !_isDelivery,
      interState: _otherState,
      lines: _lines,
      paidPaise: forBill,
      oldDuePaidPaise: extra > collect ? collect : extra,
      paymentMode:
      _isDelivery ? PaymentMode.cash : _mode,
      notes: _notes.text.trim(),
    );
  }

  Future<void> _addLine(
      List<Item> items,
      List<StockBatch> batches,
      ) async {
    final stock = ref.read(itemStockProvider);

    final reserved = reservedOf([
      for (final line in _lines)
        line.allocations,
    ]);

    final line = await showDialog<SaleLine>(
      context: context,
      builder: (_) => SaleLineDialog(
        items: items,
        stock: stock,
        batches: batches,
        reserved: reserved,
        showGst: _isGst && !_isDelivery,
      ),
    );

    if (line != null && mounted) {
      setState(() {
        _lines.add(line);
      });
    }
  }

  Future<void> _post() async {
    final bid = ref.read(businessIdProvider);
    final user =
        ref.read(authRepositoryProvider).currentUser;

    if (bid == null || user == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      requireOnline(ref);

      // Check the payment before anything is saved.
      if (!_isDelivery) {
        final typed = _paid.text.trim();

        if (typed.isNotEmpty &&
            Money.parseToPaise(typed) == null) {
          throw const PostingException(
            'Enter a valid amount received.',
          );
        }

        final bill = _current();

        if ((Money.parseToPaise(typed) ?? 0) >
            bill.grandTotalPaise + _collectPaise) {
          throw const PostingException(
            'Amount received is more than the amount payable.',
          );
        }

        if (bill.duePaise > 0 &&
            _customer.text.trim().isEmpty) {
          throw const PostingException(
            'Enter the customer name for an unpaid amount.',
          );
        }
      }

      if (_isGst && !_isDelivery) {
        if (_gstinText.isNotEmpty &&
            !isValidGstinFormat(_gstinText)) {
          throw const PostingException(
            'Check the customer GSTIN.',
          );
        }

        if (_otherState &&
            !_autoState &&
            !RegExp(r'^[0-9]{2}$')
                .hasMatch(_state.text.trim())) {
          throw const PostingException(
            'Enter the 2-digit state code.',
          );
        }
      }

      // Save or find the customer in the shared collection.
      String? customerId;

      final customerName = _customer.text.trim();

      if (customerName.isNotEmpty) {
        final customer = Customer(
          id: _selectedCustomer?.id,
          name: customerName,
          businessName: _businessName.text.trim(),
          phone: _phone.text.trim(),
          gstNo: _isGst && !_isDelivery
              ? _gstinText
              : '',
          email: _email.text.trim(),
          address: _address.text.trim(),
        );

        customerId = await ref
            .read(customerRepositoryProvider)
            .saveOrFind(customer, user.uid);
      }

      final sale = _current(
        customerId: customerId,
      );

      await ref.read(saleRepositoryProvider).post(
        bid,
        sale,
        user.uid,
      );

      if (mounted) {
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorMessage(e);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Widget _customerSelector(
      List<Customer> customers,
      ) {
    return Autocomplete<Customer>(
      displayStringForOption: (customer) =>
      customer.name,
      optionsBuilder: (value) {
        final query =
        value.text.trim().toLowerCase();

        if (query.isEmpty) {
          return customers;
        }

        return customers.where((customer) {
          return customer.name
              .toLowerCase()
              .contains(query) ||
              customer.businessName
                  .toLowerCase()
                  .contains(query) ||
              customer.phone
                  .toLowerCase()
                  .contains(query) ||
              customer.gstNo
                  .toLowerCase()
                  .contains(query);
        });
      },
      onSelected: _selectCustomer,
      fieldViewBuilder: (
          context,
          controller,
          focusNode,
          onFieldSubmitted,
          ) {
        // Keep the page's sale controller synchronized
        // with the Autocomplete field.
        if (controller.text != _customer.text &&
            _selectedCustomer != null) {
          controller.text = _customer.text;
        }

        return TextField(
          controller: controller,
          focusNode: focusNode,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: 'Search or enter customer name',
            prefixIcon: const Icon(
              Icons.person_search_outlined,
            ),
            suffixIcon: IconButton(
              tooltip: 'Clear customer',
              onPressed: () {
                controller.clear();
                _clearCustomer();
              },
              icon: const Icon(Icons.close),
            ),
          ),
          onChanged: (value) {
            _customer.text = value;

            if (_selectedCustomer != null &&
                value != _selectedCustomer!.name) {
              setState(() {
                _selectedCustomer = null;
              });
            }
          },
        );
      },
      optionsViewBuilder: (
          context,
          onSelected,
          options,
          ) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 5,
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxHeight: 260,
                maxWidth: 450,
              ),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  for (final customer in options)
                    ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.person_outline),
                      ),
                      title: Text(customer.name),
                      subtitle: Text(
                        [
                          if (customer.businessName.isNotEmpty)
                            customer.businessName,
                          if (customer.phone.isNotEmpty)
                            customer.phone,
                          if (customer.gstNo.isNotEmpty)
                            customer.gstNo,
                        ].join(' • '),
                      ),
                      onTap: () => onSelected(customer),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _customerFields() {
    return Column(
      children: [
        TextField(
          controller: _businessName,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Business name (optional)',
            prefixIcon: Icon(Icons.business_outlined),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Phone number',
            prefixIcon: Icon(Icons.phone_outlined),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email (optional)',
            prefixIcon: Icon(Icons.email_outlined),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _address,
          maxLines: 2,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Address (optional)',
            prefixIcon: Icon(Icons.location_on_outlined),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = (ref.watch(itemsProvider).valueOrNull ??
        const <Item>[])
        .where(
          (item) =>
      item.kind == ItemKind.finished &&
          item.active,
    )
        .toList();

    final batches =
        ref.watch(stockBatchesProvider).valueOrNull ??
            const <StockBatch>[];

    final savedCustomers =
        ref.watch(customersProvider).valueOrNull ??
            const <Customer>[];

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final s = _current(
      customerId: _selectedCustomer?.id,
    );

    // Dues of the selected customer.
    final selectedId = _selectedCustomer?.id;
    final previousDue = selectedId == null
        ? 0
        : ref.watch(customerDueProvider(selectedId)).valueOrNull ?? 0;

    final payable = s.grandTotalPaise + _collectPaise;
    final received = s.paidPaise + s.oldDuePaidPaise;

    // The QR asks for the amount being paid now.
    final qrPaise = received > 0 ? received : payable;

    final upiId =
        ref.watch(businessUpiIdProvider).valueOrNull;

    final business =
        ref.watch(activeBusinessProvider).valueOrNull;

    final upiQrData =
    (upiId != null &&
        upiId.trim().isNotEmpty &&
        qrPaise > 0)
        ? Uri(
      scheme: 'upi',
      host: 'pay',
      queryParameters: {
        'pa': upiId.trim(),
        'pn': business?.name ?? 'Business',
        'am': (qrPaise / 100).toStringAsFixed(2),
        'cu': 'INR',
      },
    ).toString()
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isDelivery ? 'New delivery' : 'New bill',
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            16,
            8,
            16,
            16,
          ),
          children: [
            SalePanel(
              title: _isDelivery
                  ? 'Delivery details'
                  : 'Customer',
              icon: _isDelivery
                  ? Icons.local_shipping_outlined
                  : Icons.person_outline,
              children: [
                _customerSelector(savedCustomers),

                if (selectedId != null && !_isDelivery)
                  PreviousDueBox(
                    customerId: selectedId,
                    payNow: _payDueFor == selectedId,
                    onChanged: (value) {
                      setState(() {
                        _payDueFor = value ? selectedId : null;
                      });
                    },
                  ),

                const SizedBox(height: 12),

                _customerFields(),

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
                      lastDate: DateTime.now().add(
                        const Duration(days: 1),
                      ),
                    );

                    if (picked != null) {
                      setState(() {
                        _date = picked;
                      });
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
                    onChanged: (value) {
                      setState(() {
                        _isGst = value;
                      });
                    },
                  ),

                  if (_isGst)
                    TextField(
                      controller: _gstin,
                      textCapitalization:
                      TextCapitalization.characters,
                      onChanged: (_) {
                        setState(() {});
                      },
                      decoration: const InputDecoration(
                        labelText:
                        'Customer GSTIN (blank for B2C)',
                      ),
                    ),

                  if (_isGst &&
                      _otherState &&
                      !_autoState)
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
                          : (value) {
                        setState(() {
                          _interState = value;
                        });
                      },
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
                        onPressed: () {
                          setState(() {
                            _lines.removeAt(i);
                          });
                        },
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
                    onChanged: (value) {
                      setState(() {
                        _mode = value ?? PaymentMode.cash;
                      });
                    },
                  ),

                  const SizedBox(height: 12),

                  TextField(
                    controller: _paid,
                    onChanged: (_) {
                      setState(() {});
                    },
                    keyboardType:
                    const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText:
                      _mode == PaymentMode.credit
                          ? 'Advance received now (optional)'
                          : 'Amount received now',
                      helperText:
                      _mode == PaymentMode.credit
                          ? null
                          : 'Leave empty to receive the full '
                          '${Money.format(payable)}',
                      prefixText: '₹ ',
                    ),
                  ),
                ],
              ),

            SalePanel(
              title: 'Summary',
              icon: Icons.receipt_long_outlined,
              children: [
                AmountRow(
                  'Sales (before GST)',
                  s.subtotalPaise,
                ),

                if (s.cgstPaise != 0)
                  AmountRow('CGST', s.cgstPaise),

                if (s.sgstPaise != 0)
                  AmountRow('SGST', s.sgstPaise),

                if (s.igstPaise != 0)
                  AmountRow('IGST', s.igstPaise),

                if (s.roundOffPaise != 0)
                  AmountRow('Round off', s.roundOffPaise),

                if (_collectPaise > 0) ...[
                  AmountRow('This bill', s.grandTotalPaise),
                  AmountRow('Previous due added', _collectPaise),
                  AmountRow('Total payable', payable),
                ],

                if (previousDue - s.oldDuePaidPaise + s.duePaise > 0)
                  AmountRow(
                    'Balance after this bill',
                    previousDue - s.oldDuePaidPaise + s.duePaise,
                  ),

                const Divider(),

                AmountRow(
                  'Cost of goods',
                  s.costPaise,
                ),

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

      bottomNavigationBar: Material(
        color: scheme.surfaceContainer,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(24),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              20,
              14,
              20,
              12,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment:
              CrossAxisAlignment.stretch,
              children: [
                if (upiQrData != null) ...[
                  Center(
                    child: Column(
                      children: [
                        Text(
                          'Scan to pay',
                          style:
                          theme.textTheme.titleMedium
                              ?.copyWith(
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
                          Money.format(qrPaise),
                          style:
                          theme.textTheme.titleMedium
                              ?.copyWith(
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
                    style: TextStyle(
                      color: scheme.error,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],

                Row(
                  children: [
                    ProfitPill(
                      paise: s.profitPaise,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        Money.format(payable),
                        textAlign: TextAlign.end,
                        style:
                        theme.textTheme.headlineSmall
                            ?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                FilledButton(
                  onPressed:
                  (_busy || _lines.isEmpty)
                      ? null
                      : _post,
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