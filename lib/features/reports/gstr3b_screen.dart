import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/firebase/firestore_paths.dart';
import '../sales/domain/sale.dart';

/// GSTR-3B check sheet for one month. Not a portal filing.
/// All amounts are paise, in the order [taxable, IGST, CGST, SGST].
class Gstr3bScreen extends StatefulWidget {
  const Gstr3bScreen({super.key, required this.month});
  final DateTime month;

  @override
  State<Gstr3bScreen> createState() => _Gstr3bScreenState();
}

class _Gstr3bScreenState extends State<Gstr3bScreen> {
  /// ITC reversal typed by the user: IGST, CGST, SGST. Not saved.
  final _reversal = [0, 0, 0];
  late final Future<List<List<int>>> _data = _load();

  Future<List<List<int>>> _load() async {
    final from = Timestamp.fromDate(widget.month);
    final to = Timestamp.fromDate(
        DateTime(widget.month.year, widget.month.month + 1));
    Future<QuerySnapshot<Map<String, dynamic>>> get(String col, String date) =>
        FirebaseFirestore.instance
            .collection(col)
            .where(date, isGreaterThanOrEqualTo: from)
            .where(date, isLessThan: to)
            .get();

    // taxable, nil/exempt, non-GST, inter-state B2C, ITC
    final t = List.generate(5, (_) => [0, 0, 0, 0]);

    final sales = await get(FirestorePaths.sales, 'date');
    for (final s in sales.docs.map(Sale.fromDoc).where((s) => s.isPosted)) {
      for (final l in s.lines) {
        if (l.taxType == 'nongst') {
          t[2][0] += l.taxablePaise;
        } else if (l.taxType != 'taxable' || (s.isGst && l.gstRateBp == 0)) {
          t[1][0] += l.taxablePaise;
        } else if (s.isGst) {
          final half = l.taxPaise ~/ 2;
          final v = s.interState
              ? [l.taxablePaise, l.taxPaise, 0, 0]
              : [l.taxablePaise, 0, half, l.taxPaise - half];
          for (var i = 0; i < 4; i++) {
            t[0][i] += v[i];
            if (s.interState && !s.isB2b) t[3][i] += v[i];
          }
        }
      }
    }

    final purchases = await get(FirestorePaths.purchases, 'billDate');
    for (final d in purchases.docs.map((d) => d.data())) {
      if (d['status'] != 'posted' || d['itcEligible'] != true) continue;
      const keys = ['subtotalPaise', 'igstPaise', 'cgstPaise', 'sgstPaise'];
      for (var i = 0; i < 4; i++) {
        t[4][i] += (d[keys[i]] as num?)?.toInt() ?? 0;
      }
    }
    return t;
  }

  static String _rs(int p) => (p / 100).toStringAsFixed(2);

  List<List<String>> _rows(List<List<int>> t) {
    final due = [t[0][1], t[0][2], t[0][3]]; // IGST, CGST, SGST
    final credit = [
      for (var i = 0; i < 3; i++) max(0, t[4][i + 1] - _reversal[i])
    ];
    // Set-off order: IGST credit first, then CGST, then SGST.
    // CGST credit is never used for SGST, or SGST credit for CGST.
    void use(int from, int to) {
      final n = min(credit[from], due[to]);
      credit[from] -= n;
      due[to] -= n;
    }

    for (final p in const [[0, 0], [0, 1], [0, 2], [1, 1], [1, 0], [2, 2], [2, 0]]) {
      use(p[0], p[1]);
    }

    List<String> row(String name, List<int> v) => [name, ...v.map(_rs)];
    return [
      row('3.1(a) Taxable sales', t[0]),
      row('3.1(c) Nil-rated and exempt', t[1]),
      row('3.1(e) Non-GST', t[2]),
      row('3.2 Inter-state B2C', t[3]),
      row('4(A) Eligible ITC', t[4]),
      row('4(B) ITC reversed', [0, ..._reversal]),
      row('Tax to pay in cash', [0, ...due]),
      row('ITC left over', [0, ...credit]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    const head = ['Section', 'Taxable', 'IGST', 'CGST', 'SGST'];
    const note = 'Reverse charge, credit/debit notes and opening ITC balance '
        'are not included. Check ITC against GSTR-2B.';
    return Scaffold(
      appBar: AppBar(
          title: Text('GSTR-3B ${widget.month.month}/${widget.month.year}')),
      body: FutureBuilder<List<List<int>>>(
        future: _data,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text('Could not load: ${snap.error}'));
          }
          final rows = _rows(snap.data!);
          return ListView(padding: const EdgeInsets.all(16), children: [
            const Text(note),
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
            for (var i = 0; i < 3; i++)
              TextField(
                decoration: InputDecoration(
                    labelText: '${['IGST', 'CGST', 'SGST'][i]} ITC reversal (₹)'),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (v) => setState(() => _reversal[i] =
                    max(0, ((double.tryParse(v) ?? 0) * 100).round())),
              ),
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(
                  text: [head, ...rows]
                      .map((r) => r.map((v) => '"$v"').join(','))
                      .join('\n'))),
              child: const Text('Copy CSV (Excel)'),
            ),
            TextButton(
              onPressed: () => Printing.layoutPdf(onLayout: (format) {
                final doc = pw.Document()
                  ..addPage(pw.MultiPage(
                      pageFormat: format,
                      build: (_) => [
                            pw.Text(
                                'GSTR-3B summary ${widget.month.month}/${widget.month.year}'),
                            pw.TableHelper.fromTextArray(
                                headers: head, data: rows),
                            pw.Text(note),
                          ]));
                return doc.save();
              }),
              child: const Text('Print / PDF'),
            ),
          ]);
        },
      ),
    );
  }
}
