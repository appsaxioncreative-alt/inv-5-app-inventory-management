
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../domain/sale.dart';

class SaleInvoicePdf {
  SaleInvoicePdf._();

  // Change this to the actual logo path in your assets folder.
  static const String logoAsset = 'assets/logo.png';

  static final NumberFormat _numberFormat =
  NumberFormat('#,##,##0.00', 'en_IN');

  static String _money(int paise) {
    return _numberFormat.format(paise / 100);
  }

  static String _date(DateTime date) {
    return DateFormat('dd-MM-yyyy').format(date);
  }

  static String _value(Map<String, dynamic> data, List<String> keys,
      [String fallback = '']) {
    for (final key in keys) {
      final value = data[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString().trim();
      }
    }
    return fallback;
  }

  static Future<Map<String, dynamic>> _businessDetails() async {
    final doc = await FirebaseFirestore.instance
        .collection('business')
        .doc('main')
        .get();

    return doc.data() ?? <String, dynamic>{};
  }

  static Future<pw.MemoryImage?> _loadLogo() async {
    try {
      final data = await rootBundle.load(logoAsset);
      return pw.MemoryImage(data.buffer.asUint8List());
    } catch (_) {
      return null;
    }
  }

  static String _amountInWords(int paise) {
    final rupees = paise ~/ 100;
    final cents = paise % 100;

    if (rupees == 0 && cents == 0) return 'Zero Rupees Only';

    final words = _integerToWords(rupees);
    if (cents == 0) return '$words Rupees Only';

    return '$words Rupees and ${_integerToWords(cents)} Paise Only';
  }

  static String _integerToWords(int number) {
    const ones = [
      '',
      'One',
      'Two',
      'Three',
      'Four',
      'Five',
      'Six',
      'Seven',
      'Eight',
      'Nine',
      'Ten',
      'Eleven',
      'Twelve',
      'Thirteen',
      'Fourteen',
      'Fifteen',
      'Sixteen',
      'Seventeen',
      'Eighteen',
      'Nineteen',
    ];

    const tens = [
      '',
      '',
      'Twenty',
      'Thirty',
      'Forty',
      'Fifty',
      'Sixty',
      'Seventy',
      'Eighty',
      'Ninety',
    ];

    if (number == 0) return 'Zero';

    String underThousand(int n) {
      var result = '';

      if (n >= 100) {
        result += '${ones[n ~/ 100]} Hundred ';
        n %= 100;
      }

      if (n >= 20) {
        result += '${tens[n ~/ 10]} ';
        n %= 10;
      }

      if (n > 0) {
        result += '${ones[n]} ';
      }

      return result.trim();
    }

    var n = number;
    final parts = <String>[];

    final crore = n ~/ 10000000;
    if (crore > 0) {
      parts.add('${underThousand(crore)} Crore');
      n %= 10000000;
    }

    final lakh = n ~/ 100000;
    if (lakh > 0) {
      parts.add('${underThousand(lakh)} Lakh');
      n %= 100000;
    }

    final thousand = n ~/ 1000;
    if (thousand > 0) {
      parts.add('${underThousand(thousand)} Thousand');
      n %= 1000;
    }

    if (n > 0) {
      parts.add(underThousand(n));
    }

    return parts.join(' ').trim();
  }

  static String _upiLink({
    required String upiId,
    required String name,
    required int amountPaise,
    required String invoiceNumber,
  }) {
    final amount = (amountPaise / 100).toStringAsFixed(2);

    return 'upi://pay'
        '?pa=${Uri.encodeComponent(upiId)}'
        '&pn=${Uri.encodeComponent(name)}'
        '&am=$amount'
        '&cu=INR'
        '&tn=${Uri.encodeComponent('Invoice $invoiceNumber')}';
  }

  static pw.Widget _cell(
      String value, {
        bool bold = false,
        double fontSize = 7,
        pw.Alignment alignment = pw.Alignment.centerLeft,
      }) {
    return pw.Container(
      alignment: alignment,
      padding: const pw.EdgeInsets.symmetric(
        horizontal: 3,
        vertical: 5,
      ),
      child: pw.Text(
        value,
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  static pw.Widget _bordered({
    required pw.Widget child,
    double padding = 7,
  }) {
    return pw.Container(
      padding: pw.EdgeInsets.all(padding),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(
          color: PdfColors.black,
          width: 0.5,
        ),
      ),
      child: child,
    );
  }

  static Future<Uint8List> generate(Sale sale) async {
    final business = await _businessDetails();
    final logo = await _loadLogo();

    final businessName = _value(
      business,
      ['name', 'businessName', 'firmName'],
      'Business Name',
    );

    final businessAddress = _value(
      business,
      ['address', 'fullAddress'],
    );

    final businessPhone = _value(
      business,
      ['phone', 'mobile', 'phoneNumber'],
    );

    final businessEmail = _value(
      business,
      ['email', 'businessEmail'],
    );

    final businessGstin = _value(
      business,
      ['gstin', 'gstNo', 'gstNumber'],
    );

    final businessState = _value(
      business,
      ['state', 'placeOfBusiness'],
    );

    final businessUpi = _value(
      business,
      ['upiId'],
    );

    final bankName = _value(business, ['bankName']);
    final bankBranch = _value(business, ['bankBranch', 'branch']);
    final accountName = _value(business, ['accountName']);
    final accountNumber = _value(business, ['accountNumber']);
    final ifsc = _value(business, ['ifsc', 'ifscCode']);

    final customerName =
    sale.customerName.isEmpty ? 'Walk-in Customer' : sale.customerName;

    final isInterState = sale.interState;

    final headers = <String>[
      'Sl.',
      'Name of Product / Service',
      'HSN / SAC',
      'Qty',
      'Rate',
      'Taxable Value',
      if (isInterState) ...['IGST %', 'IGST Amount']
      else ...[
        'CGST %',
        'CGST Amount',
        'SGST %',
        'SGST Amount',
      ],
      'Total',
    ];

    final rows = <pw.TableRow>[];

    rows.add(
      pw.TableRow(
        decoration: const pw.BoxDecoration(
          color: PdfColors.grey200,
        ),
        children: [
          for (final header in headers)
            _cell(
              header,
              bold: true,
              fontSize: 6,
              alignment: pw.Alignment.center,
            ),
        ],
      ),
    );

    for (var i = 0; i < sale.lines.length; i++) {
      final line = sale.lines[i];

      final cgst = isInterState ? 0 : line.taxPaise ~/ 2;
      final sgst = isInterState ? 0 : line.taxPaise - cgst;
      final total = line.taxablePaise + line.taxPaise;

      final cells = <String>[
        '${i + 1}',
        line.itemName,
        line.hsnCode,
        '${line.qtyMilli / 1000}',
        _money(line.unitPricePaise),
        _money(line.taxablePaise),
        if (isInterState) ...[
          '${line.gstRateBp / 100}%',
          _money(line.taxPaise),
        ] else ...[
          '${line.gstRateBp / 200}%',
          _money(cgst),
          '${line.gstRateBp / 200}%',
          _money(sgst),
        ],
        _money(total),
      ];

      rows.add(
        pw.TableRow(
          children: [
            for (var j = 0; j < cells.length; j++)
              _cell(
                cells[j],
                fontSize: 6.5,
                alignment: j == 1
                    ? pw.Alignment.centerLeft
                    : pw.Alignment.center,
              ),
          ],
        ),
      );
    }

    final columnWidths = <int, pw.TableColumnWidth>{
      0: const pw.FixedColumnWidth(19),
      1: const pw.FlexColumnWidth(3.2),
      2: const pw.FixedColumnWidth(40),
      3: const pw.FixedColumnWidth(29),
      4: const pw.FixedColumnWidth(43),
      5: const pw.FixedColumnWidth(48),
    };

    var index = 6;

    if (isInterState) {
      columnWidths[index++] = const pw.FixedColumnWidth(34);
      columnWidths[index++] = const pw.FixedColumnWidth(48);
    } else {
      columnWidths[index++] = const pw.FixedColumnWidth(29);
      columnWidths[index++] = const pw.FixedColumnWidth(40);
      columnWidths[index++] = const pw.FixedColumnWidth(29);
      columnWidths[index++] = const pw.FixedColumnWidth(40);
    }

    columnWidths[index] = const pw.FixedColumnWidth(50);

    final table = pw.Table(
      border: pw.TableBorder.all(
        color: PdfColors.black,
        width: 0.4,
      ),
      columnWidths: columnWidths,
      children: rows,
    );

    final upiData = businessUpi.isEmpty
        ? ''
        : _upiLink(
      upiId: businessUpi,
      name: businessName,
      amountPaise: sale.grandTotalPaise,
      invoiceNumber: sale.number,
    );

    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(22, 24, 22, 24),
        footer: (context) => pw.Container(
          alignment: pw.Alignment.center,
          padding: const pw.EdgeInsets.only(top: 8),
          child: pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(
              fontSize: 7,
              color: PdfColors.grey700,
            ),
          ),
        ),
        build: (context) => [
          // Seller header.
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (logo != null)
                pw.Container(
                  width: 65,
                  height: 65,
                  margin: const pw.EdgeInsets.only(right: 10),
                  child: pw.Image(
                    logo,
                    fit: pw.BoxFit.contain,
                  ),
                ),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      businessName,
                      style: pw.TextStyle(
                        fontSize: 17,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (businessAddress.isNotEmpty)
                      pw.Text(
                        businessAddress,
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    if (businessState.isNotEmpty)
                      pw.Text(
                        businessState,
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    if (businessPhone.isNotEmpty)
                      pw.Text(
                        'Phone: $businessPhone',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    if (businessEmail.isNotEmpty)
                      pw.Text(
                        'Email: $businessEmail',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  if (businessGstin.isNotEmpty)
                    pw.Text(
                      'GSTIN: $businessGstin',
                      style: pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  pw.Text(
                    'TAX INVOICE',
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'ORIGINAL FOR RECIPIENT',
                    style: const pw.TextStyle(fontSize: 7),
                  ),
                ],
              ),
            ],
          ),

          pw.SizedBox(height: 12),
          pw.Divider(thickness: 1),

          // Customer and invoice information.
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Expanded(
                child: _bordered(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'CUSTOMER DETAILS',
                        style: pw.TextStyle(
                          fontSize: 8,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 5),
                      pw.Text('Name: $customerName',
                          style: const pw.TextStyle(fontSize: 8)),
                      if (sale.customerBusinessName.isNotEmpty)
                        pw.Text(
                          'Business: ${sale.customerBusinessName}',
                          style: const pw.TextStyle(fontSize: 8),
                        ),
                      if (sale.customerAddress.isNotEmpty)
                        pw.Text(
                          'Address: ${sale.customerAddress}',
                          style: const pw.TextStyle(fontSize: 8),
                        ),
                      if (sale.customerPhone.isNotEmpty)
                        pw.Text(
                          'Phone: ${sale.customerPhone}',
                          style: const pw.TextStyle(fontSize: 8),
                        ),
                      if (sale.customerEmail.isNotEmpty)
                        pw.Text(
                          'Email: ${sale.customerEmail}',
                          style: const pw.TextStyle(fontSize: 8),
                        ),
                      pw.Text(
                        'GSTIN: ${sale.customerGstin.isEmpty ? '-' : sale.customerGstin}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                      pw.Text(
                        'Place of Supply: ${sale.placeOfSupply.isEmpty ? '-' : sale.placeOfSupply}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 6),
              pw.Expanded(
                child: _bordered(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'INVOICE DETAILS',
                        style: pw.TextStyle(
                          fontSize: 8,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 5),
                      pw.Text(
                        'Invoice No: ${sale.number}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                      pw.Text(
                        'Invoice Date: ${_date(sale.date)}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                      pw.Text(
                        'Invoice Type: ${sale.isGst ? 'GST' : 'Non-GST'}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                      pw.Text(
                        'Payment Mode: ${sale.paymentMode}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                      pw.Text(
                        'Status: ${sale.isReversed ? 'CANCELLED' : 'POSTED'}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          pw.SizedBox(height: 12),

          // Items.
          table,

          // Summary.
          pw.SizedBox(height: 8),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                flex: 5,
                child: _bordered(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Total in words',
                        style: pw.TextStyle(
                          fontSize: 8,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 5),
                      pw.Text(
                        _amountInWords(sale.grandTotalPaise),
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                flex: 4,
                child: _bordered(
                  child: pw.Column(
                    children: [
                      _summaryRow('Taxable Amount', sale.subtotalPaise),
                      if (sale.cgstPaise != 0)
                        _summaryRow('Add: CGST', sale.cgstPaise),
                      if (sale.sgstPaise != 0)
                        _summaryRow('Add: SGST', sale.sgstPaise),
                      if (sale.igstPaise != 0)
                        _summaryRow('Add: IGST', sale.igstPaise),
                      _summaryRow('Total Tax', sale.taxTotalPaise),
                      _summaryRow('Round Off', sale.roundOffPaise),
                      pw.Divider(),
                      _summaryRow(
                        'TOTAL AMOUNT',
                        sale.grandTotalPaise,
                        bold: true,
                      ),
                      if (sale.paidPaise > 0)
                        _summaryRow('Received', sale.paidPaise),
                      if (sale.duePaise > 0)
                        _summaryRow('Balance Due', sale.duePaise),
                    ],
                  ),
                ),
              ),
            ],
          ),

          pw.SizedBox(height: 10),

          // Bank details and UPI QR.
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Expanded(
                flex: 5,
                child: _bordered(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'BANK DETAILS',
                        style: pw.TextStyle(
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 5),
                      if (bankName.isNotEmpty)
                        pw.Text('Bank: $bankName',
                            style: const pw.TextStyle(fontSize: 8)),
                      if (bankBranch.isNotEmpty)
                        pw.Text('Branch: $bankBranch',
                            style: const pw.TextStyle(fontSize: 8)),
                      if (accountName.isNotEmpty)
                        pw.Text('Account Name: $accountName',
                            style: const pw.TextStyle(fontSize: 8)),
                      if (accountNumber.isNotEmpty)
                        pw.Text('Account Number: $accountNumber',
                            style: const pw.TextStyle(fontSize: 8)),
                      if (ifsc.isNotEmpty)
                        pw.Text('IFSC: $ifsc',
                            style: const pw.TextStyle(fontSize: 8)),
                      if (businessUpi.isNotEmpty)
                        pw.Text('UPI ID: $businessUpi',
                            style: const pw.TextStyle(fontSize: 8)),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                flex: 3,
                child: _bordered(
                  child: pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.center,
                    children: [
                      if (upiData.isNotEmpty) ...[
                        pw.BarcodeWidget(
                          barcode: pw.Barcode.qrCode(),
                          data: upiData,
                          width: 95,
                          height: 95,
                        ),
                        pw.SizedBox(height: 5),
                        pw.Text(
                          'SCAN & PAY',
                          style: pw.TextStyle(
                            fontSize: 9,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.Text(
                          'INR ${_money(sale.grandTotalPaise)}',
                          style: const pw.TextStyle(fontSize: 8),
                        ),
                      ] else
                        pw.Text(
                          'UPI ID not configured',
                          style: const pw.TextStyle(fontSize: 8),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          pw.SizedBox(height: 10),

          // Terms and signature.
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Expanded(
                flex: 6,
                child: _bordered(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'TERMS AND CONDITIONS',
                        style: pw.TextStyle(
                          fontSize: 8,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.SizedBox(height: 5),
                      pw.Text(
                        _value(
                          business,
                          ['terms', 'termsAndConditions'],
                          'Subject to our home jurisdiction. '
                              'Goods once sold will not be taken back. '
                              'Please check goods at the time of delivery.',
                        ),
                        style: const pw.TextStyle(fontSize: 7),
                      ),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                flex: 4,
                child: _bordered(
                  child: pw.SizedBox(
                    height: 65,
                    child: pw.Column(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          'For $businessName',
                          style: pw.TextStyle(
                            fontSize: 8,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.Text(
                          'Authorised Signature',
                          style: const pw.TextStyle(fontSize: 7),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return pdf.save();
  }

  static pw.Widget _summaryRow(
      String title,
      int paise, {
        bool bold = false,
      }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Text(
              title,
              style: pw.TextStyle(
                fontSize: 8,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
          ),
          pw.Text(
            _money(paise),
            style: pw.TextStyle(
              fontSize: 8,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> share(Sale sale) async {
    final bytes = await generate(sale);

    final safeNumber = sale.number.isEmpty
        ? 'invoice'
        : sale.number.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Invoice_$safeNumber.pdf',
    );
  }
}
