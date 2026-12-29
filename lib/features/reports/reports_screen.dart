import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/firebase/firestore_paths.dart';
import '../sales/domain/sale.dart';
import 'gstr3b_screen.dart';

/// Monthly GST reports from posted GST sale bills.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  late Future<List<Sale>> _sales = _load();

  Future<List<Sale>> _load() async {
    final snap = await FirebaseFirestore.instance
        .collection(FirestorePaths.sales)
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(_month))
        .where('date',
            isLessThan: Timestamp.fromDate(
                DateTime(_month.year, _month.month + 1)))
        .get();
    return snap.docs
        .map(Sale.fromDoc)
        .where((s) => s.isPosted && s.isGst)
        .toList();
  }

  void _move(int by) => setState(() {
        _month = DateTime(_month.year, _month.month + by);
        _sales = _load();
      });

  static String _rs(int paise) => (paise / 100).toStringAsFixed(2);

  /// Sums [taxable, CGST, SGST, IGST] in paise for each key.
  static List<List<String>> _group(
      List<Sale> sales, String Function(Sale, SaleLine) key) {
    final sums = <String, List<int>>{};
    for (final s in sales) {
      for (final l in s.lines) {
        final v = sums.putIfAbsent(key(s, l), () => [0, 0, 0, 0]);
        v[0] += l.taxablePaise;
        if (s.interState) {
          v[3] += l.taxPaise;
        } else {
          v[1] += l.taxPaise ~/ 2;
          v[2] += l.taxPaise - l.taxPaise ~/ 2;
        }
      }
    }
    return [
      for (final e in sums.entries) [e.key, ...e.value.map(_rs)]
    ];
  }

  static List<List<String>> _bills(Iterable<Sale> sales) => [
        for (final s in sales)
          [
            s.number,
            '${s.date.day}-${s.date.month}-${s.date.year}',
            s.customerName,
            s.customerGstin,
            s.placeOfSupply,
            _rs(s.subtotalPaise),
            _rs(s.cgstPaise),
            _rs(s.sgstPaise),
            _rs(s.igstPaise),
            _rs(s.grandTotalPaise),
          ]
      ];

  Widget _section(String title, List<String> head, List<List<String>> rows) {
    String cell(String v) {
      // Stops a spreadsheet from running typed text as a formula.
      final safe = v.startsWith(RegExp(r'[=+@]')) ? "'$v" : v;
      return '"${safe.replaceAll('"', '""')}"';
    }

    return ExpansionTile(
      title: Text(title),
      subtitle: Text('${rows.length} rows'),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: [for (final h in head) DataColumn(label: Text(h))],
            rows: [
              for (final r in rows)
                DataRow(cells: [for (final v in r) DataCell(Text(v))])
            ],
          ),
        ),
        TextButton.icon(
          icon: const Icon(Icons.copy),
          label: const Text('Copy CSV'),
          onPressed: () => Clipboard.setData(ClipboardData(
              text: [head, ...rows]
                  .map((r) => r.map(cell).join(','))
                  .join('\n'))),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    const bill = [
      'Bill', 'Date', 'Customer', 'GSTIN', 'State', 'Taxable',
      'CGST', 'SGST', 'IGST', 'Total'
    ];
    const tax = ['Taxable', 'CGST', 'SGST', 'IGST'];
    bool large(Sale s) => s.interState && s.grandTotalPaise > 10000000;

    return Scaffold(
      appBar: AppBar(title: const Text('GST reports'), actions: [
        TextButton(
          onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => Gstr3bScreen(month: _month))),
          child: const Text('GSTR-3B'),
        ),
      ]),
      body: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              onPressed: () => _move(-1), icon: const Icon(Icons.chevron_left)),
          Text('${_month.month}/${_month.year}'),
          IconButton(
              onPressed: () => _move(1), icon: const Icon(Icons.chevron_right)),
        ]),
        Expanded(
          child: FutureBuilder<List<Sale>>(
            future: _sales,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return Center(child: Text('Could not load: ${snap.error}'));
              }
              final all = snap.data!;
              final b2c = all.where((s) => !s.isB2b).toList();
              return ListView(key: ValueKey(_month), children: [
                _section('B2B invoices', bill,
                    _bills(all.where((s) => s.isB2b))),
                _section('B2C large', bill, _bills(b2c.where(large))),
                _section('B2C small', bill,
                    _bills(b2c.where((s) => !large(s)))),
                _section('Rate-wise', ['Rate %', ...tax],
                    _group(all, (s, l) => '${l.gstRateBp / 100}')),
                _section(
                    'HSN-wise',
                    ['Type / HSN / Unit / Rate %', ...tax],
                    _group(
                        all,
                        (s, l) =>
                            '${s.isB2b ? 'B2B' : 'B2C'} / ${l.hsnCode} / ${l.unit} / ${l.gstRateBp / 100}')),
                _section('Tax summary', ['Supply', ...tax],
                    _group(all, (s, l) => 'Total')),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}
