import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/firebase/firestore_paths.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/quantity.dart';
import '../../business/domain/business.dart';
import '../domain/purchase.dart';

/// Opens the print dialog for a fully paid purchase. "Save as PDF" is one of
/// the options there.
Future<void> printPurchaseBill(
    Purchase p, Business business, String bid) async {
  if (!p.isPosted || p.duePaise > 0) {
    throw StateError('The bill is available only after full payment.');
  }
  final db = FirebaseFirestore.instance;
  final supplier =
      (await db.collection(FirestorePaths.suppliers).doc(p.supplierId).get())
          .data() ??
          const <String, dynamic>{};
  // Assumes the business document is business/{bid}.
  final own = (await db.collection('business').doc(bid).get()).data() ??
      const <String, dynamic>{};

  await Printing.layoutPdf(
    name: 'Bill ${p.number}',
    format: PdfPageFormat.a4,
    onLayout: (format) => _build(p, business, supplier, own, format),
  );
}

String _m(int paise) => Money.format(paise, symbol: false);

pw.Widget _text(String t, {bool bold = false, double size = 8.5}) => pw.Text(
  t,
  style: pw.TextStyle(
    fontSize: size,
    fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
  ),
);

/// Address and tax lines of a party. Missing fields are left out.
List<pw.Widget> _details(Map<String, dynamic> d) => [
  for (final (label, key) in const [
    ('', 'address'),
    ('Phone: ', 'phone'),
    ('GSTIN: ', 'gstin'),
    ('State code: ', 'stateCode'),
  ])
    if ('${d[key] ?? ''}'.trim().isNotEmpty) _text('$label${d[key]}'),
];

pw.Widget _table(
    List<String> headers,
    List<List<String>> rows, {
      required Set<int> numeric,
      Map<int, pw.TableColumnWidth>? widths,
    }) {
  return pw.TableHelper.fromTextArray(
    headers: headers,
    data: rows,
    columnWidths: widths,
    border: const pw.TableBorder(
      top: pw.BorderSide(width: 0.8),
      bottom: pw.BorderSide(width: 0.8),
    ),
    headerDecoration: const pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(width: 0.5)),
    ),
    headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
    cellStyle: const pw.TextStyle(fontSize: 8),
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
    cellAlignments: {for (final i in numeric) i: pw.Alignment.centerRight},
    headerAlignments: {for (final i in numeric) i: pw.Alignment.centerRight},
  );
}

Future<Uint8List> _build(
    Purchase p,
    Business business,
    Map<String, dynamic> supplier,
    Map<String, dynamic> own,
    PdfPageFormat format,
    ) async {
  final doc = pw.Document();
  final totalQty = p.lines.fold<int>(0, (s, l) => s + l.qtyMilli);

  // Tax summary, one row per HSN code and rate.
  final groups = <(String, int), int>{};
  for (final l in p.lines) {
    final key = ('${l.hsnCode}', l.gstRateBp);
    groups[key] = (groups[key] ?? 0) + l.taxablePaise;
  }
  String rate(int bp) =>
      '${(bp / 100).toStringAsFixed(bp % 100 == 0 ? 0 : 1)}%';
  int tax(int base, int bp) => (base * bp / 10000).round();

  doc.addPage(
    pw.MultiPage(
      pageFormat: format,
      margin: const pw.EdgeInsets.all(28),
      footer: (c) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          _text('Buyer\'s record of a purchase. Not the supplier\'s tax invoice.',
              size: 7),
          _text('${c.pageNumber} of ${c.pagesCount}', size: 7),
        ],
      ),
      build: (context) => [
        // Supplier, top right.
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              _text(p.supplierName, bold: true, size: 12),
              ..._details(supplier),
            ],
          ),
        ),
        pw.SizedBox(height: 8),
        pw.Center(child: _text('PURCHASE BILL', bold: true, size: 14)),
        pw.SizedBox(height: 10),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _text('Supplier bill no: ${p.billNumber}', bold: true),
                _text('Bill date: ${formatDate(p.billDate)}'),
              ],
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _text('Purchase no: ${p.number}', bold: true),
                _text('Payment: PAID (${p.paymentMode})'),
              ],
            ),
          ],
        ),
        pw.Divider(thickness: 0.8),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _text('Name & address of customer', bold: true),
                  _text(business.name),
                  ..._details(own),
                ],
              ),
            ),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _text('Purchased by', bold: true),
                  _text(p.paidById.isEmpty ? 'Company' : p.paidByName),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        _table(
          [
            'S.No', 'HSN/SAC', 'Description', 'Qty', 'UOM',
            'Unit price', 'Disc.', 'GST %', 'Amount',
          ],
          [
            for (final (i, l) in p.lines.indexed)
              [
                '${i + 1}',
                '${l.hsnCode}',
                l.itemName,
                Quantity.format(l.qtyMilli),
                l.unit,
                _m(l.unitPricePaise),
                _m(l.discountPaise),
                p.isGst ? rate(l.gstRateBp) : '-',
                _m(l.taxablePaise),
              ],
          ],
          numeric: const {3, 5, 6, 7, 8},
          widths: const {2: pw.FlexColumnWidth(3)},
        ),
        pw.SizedBox(height: 6),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.SizedBox(
            width: 210,
            child: pw.Column(
              children: [
                for (final (label, value) in [
                  ('Taxable value', p.subtotalPaise),
                  ('CGST', p.cgstPaise),
                  ('SGST', p.sgstPaise),
                  ('IGST', p.igstPaise),
                  ('Other charges', p.otherChargesPaise),
                  ('Round off', p.roundOffPaise),
                ])
                  if (value != 0)
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [_text(label), _text(_m(value))],
                    ),
              ],
            ),
          ),
        ),
        pw.Divider(thickness: 0.8),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            _text('Total quantity: ${Quantity.format(totalQty)}', bold: true),
            _text('Grand total: INR ${_m(p.grandTotalPaise)}',
                bold: true, size: 10),
          ],
        ),
        pw.Divider(thickness: 0.8),
        _text('Amount in words:', bold: true),
        _text(_inWords(p.grandTotalPaise), bold: true),
        if (p.isGst) ...[
          pw.SizedBox(height: 10),
          if (p.interState)
            _table(
              ['HSN/SAC', 'Base amount', 'IGST rate', 'IGST amount'],
              [
                for (final g in groups.entries)
                  [
                    g.key.$1,
                    _m(g.value),
                    rate(g.key.$2),
                    _m(tax(g.value, g.key.$2)),
                  ],
              ],
              numeric: const {1, 2, 3},
            )
          else
            _table(
              [
                'HSN/SAC', 'Base amount', 'CGST rate', 'CGST amount',
                'SGST rate', 'SGST amount',
              ],
              [
                for (final g in groups.entries)
                  [
                    g.key.$1,
                    _m(g.value),
                    rate(g.key.$2 ~/ 2),
                    _m(tax(g.value, g.key.$2 ~/ 2)),
                    rate(g.key.$2 ~/ 2),
                    _m(tax(g.value, g.key.$2 ~/ 2)),
                  ],
              ],
              numeric: const {1, 2, 3, 4, 5},
            ),
        ],
        if (p.notes.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          _text('Comments: ${p.notes}'),
        ],
        pw.SizedBox(height: 36),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [_text('Prepared by'), _text('Checked by')],
        ),
      ],
    ),
  );
  return doc.save();
}

/// Rupees and paise in Indian words (thousand, lakh, crore).
String _inWords(int paise) {
  const ones = [
    '', 'ONE', 'TWO', 'THREE', 'FOUR', 'FIVE', 'SIX', 'SEVEN', 'EIGHT',
    'NINE', 'TEN', 'ELEVEN', 'TWELVE', 'THIRTEEN', 'FOURTEEN', 'FIFTEEN',
    'SIXTEEN', 'SEVENTEEN', 'EIGHTEEN', 'NINETEEN',
  ];
  const tens = [
    '', '', 'TWENTY', 'THIRTY', 'FORTY', 'FIFTY', 'SIXTY', 'SEVENTY',
    'EIGHTY', 'NINETY',
  ];
  String words(int n) {
    String join(String head, int rest) =>
        rest == 0 ? head : '$head ${words(rest)}';
    if (n < 20) return ones[n];
    if (n < 100) return join(tens[n ~/ 10], n % 10);
    if (n < 1000) return join('${words(n ~/ 100)} HUNDRED', n % 100);
    if (n < 100000) return join('${words(n ~/ 1000)} THOUSAND', n % 1000);
    if (n < 10000000) return join('${words(n ~/ 100000)} LAKH', n % 100000);
    return join('${words(n ~/ 10000000)} CRORE', n % 10000000);
  }

  final rupees = paise ~/ 100;
  final rest = paise % 100;
  return 'INR ${rupees == 0 ? 'ZERO' : words(rupees)} RUPEES AND '
      '${rest == 0 ? 'ZERO' : words(rest)} PAISE ONLY';
}