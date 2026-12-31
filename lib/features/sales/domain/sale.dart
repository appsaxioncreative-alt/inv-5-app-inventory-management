import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/utils/money.dart';
import '../../../core/utils/quantity.dart';
import '../../purchases/domain/purchase.dart' show PaymentMode;
import '../../stock/data/stock_ops.dart';

/// "sale" = a normal bill; "delivery" = the quick delivery sheet.
/// Both are stored in the same collection and reduce finished-goods stock.
class SaleChannel {
  SaleChannel._();

  static const sale = 'sale';
  static const delivery = 'delivery';

  /// Counter / bill-number prefix per channel.
  static String prefix(String channel) => channel == delivery ? 'DEL' : 'SAL';
}

class SaleLine {
  const SaleLine({
    required this.itemId,
    required this.itemName,
    required this.unit,
    required this.hsnCode,
    required this.qtyMilli,
    required this.unitPricePaise,
    this.discountPaise = 0,
    this.gstRateBp = 0,
    this.taxType = 'taxable',
    this.taxPaise = 0,
    required this.allocations,
  });

  final String itemId;
  final String itemName;
  final String unit;
  final String hsnCode;
  final int qtyMilli;
  final int unitPricePaise;
  final int discountPaise;
  final int gstRateBp;
  final String taxType;

  /// Filled in by [SaleCalc.build].
  final int taxPaise;

  /// The exact batches this line takes stock from.
  final List<Allocation> allocations;

  int get grossPaise => Quantity.lineAmount(qtyMilli, unitPricePaise);
  int get taxablePaise => grossPaise - discountPaise;

  /// Cost of the goods sold on this line, from the batches' original costs.
  int get costPaise => allocationsCost(allocations);

  /// Profit before GST.
  int get profitPaise => taxablePaise - costPaise;

  SaleLine withTax(int tax) => SaleLine(
    itemId: itemId,
    itemName: itemName,
    unit: unit,
    hsnCode: hsnCode,
    qtyMilli: qtyMilli,
    unitPricePaise: unitPricePaise,
    discountPaise: discountPaise,
    gstRateBp: gstRateBp,
    taxType: taxType,
    taxPaise: tax,
    allocations: allocations,
  );

  StockUse toUse() => StockUse(itemId, itemName, allocations);

  Map<String, dynamic> toMap() => {
    'itemId': itemId,
    'itemName': itemName,
    'unit': unit,
    'hsnCode': hsnCode,
    'qtyMilli': qtyMilli,
    'unitPricePaise': unitPricePaise,
    'discountPaise': discountPaise,
    'gstRateBp': gstRateBp,
    'taxType': taxType,
    'taxablePaise': taxablePaise,
    'taxPaise': taxPaise,
    'costPaise': costPaise,
    'allocations': [for (final a in allocations) a.toMap()],
  };

  factory SaleLine.fromMap(Map<String, dynamic> m) => SaleLine(
    itemId: m['itemId'] as String? ?? '',
    itemName: m['itemName'] as String? ?? '',
    unit: m['unit'] as String? ?? '',
    hsnCode: m['hsnCode'] as String? ?? '',
    qtyMilli: (m['qtyMilli'] as num?)?.toInt() ?? 0,
    unitPricePaise: (m['unitPricePaise'] as num?)?.toInt() ?? 0,
    discountPaise: (m['discountPaise'] as num?)?.toInt() ?? 0,
    gstRateBp: (m['gstRateBp'] as num?)?.toInt() ?? 0,
    taxType: m['taxType'] as String? ?? 'taxable',
    taxPaise: (m['taxPaise'] as num?)?.toInt() ?? 0,
    allocations: [
      for (final a in (m['allocations'] as List? ?? const []))
        Allocation.fromMap(Map<String, dynamic>.from(a as Map)),
    ],
  );
}

class Sale {
  const Sale({
    this.id,
    this.number = '',
    this.status = 'posted',
    this.channel = SaleChannel.sale,

    // Customer reference and invoice-time snapshot.
    this.customerId,
    this.customerName = '',
    this.customerBusinessName = '',
    this.customerPhone = '',
    this.customerGstin = '',
    this.customerEmail = '',
    this.customerAddress = '',

    this.placeOfSupply = '',
    required this.date,
    required this.isGst,
    required this.interState,
    required this.lines,
    required this.subtotalPaise,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
    required this.roundOffPaise,
    required this.grandTotalPaise,
    this.paidPaise = 0,
    this.oldDuePaidPaise = 0,
    this.paymentMode = PaymentMode.cash,
    this.notes = '',
    this.createdAt,
  });

  final String? id;
  final String number;
  final String status;
  final String channel;

  /// Reference to customers/{customerId}.
  ///
  /// Nullable so older sales and walk-in customers remain supported.
  final String? customerId;

  /// Customer details saved as a snapshot at the time of the sale.
  /// These values remain unchanged if the customer profile is edited later.
  final String customerName;
  final String customerBusinessName;
  final String customerPhone;
  final String customerGstin;
  final String customerEmail;
  final String customerAddress;

  /// Two-digit GST state code of the place of supply.
  final String placeOfSupply;

  bool get isB2b => customerGstin.trim().isNotEmpty;

  final DateTime date;
  final bool isGst;

  /// Customer is in another state, so IGST applies instead of CGST+SGST.
  final bool interState;

  final List<SaleLine> lines;

  /// Taxable value (sales before GST).
  final int subtotalPaise;
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;
  final int roundOffPaise;
  final int grandTotalPaise;

  /// Money received against this bill only.
  final int paidPaise;

  /// Money received with this bill for the customer's earlier dues.
  final int oldDuePaidPaise;

  final String paymentMode;
  final String notes;
  final DateTime? createdAt;

  bool get isPosted => status == 'posted';
  bool get isReversed => status == 'reversed';
  bool get isDelivery => channel == SaleChannel.delivery;

  int get taxTotalPaise => cgstPaise + sgstPaise + igstPaise;
  int get duePaise => grandTotalPaise - paidPaise;

  /// Cost of goods sold (from the batches' original costs).
  int get costPaise => lines.fold(0, (s, l) => s + l.costPaise);

  /// Profit before GST: taxable sales minus cost of goods sold.
  int get profitPaise => subtotalPaise - costPaise;

  Map<String, dynamic> toMap() => {
    'channel': channel,

    // Customer reference.
    'customerId': customerId,

    // Customer snapshot.
    'customerName': customerName,
    'customerBusinessName': customerBusinessName,
    'customerPhone': customerPhone,
    'customerGstin': customerGstin,
    'customerEmail': customerEmail,
    'customerAddress': customerAddress,

    'placeOfSupply': placeOfSupply,
    'date': Timestamp.fromDate(date),
    'isGst': isGst,
    'interState': interState,
    'lines': [for (final l in lines) l.toMap()],
    'subtotalPaise': subtotalPaise,
    'cgstPaise': cgstPaise,
    'sgstPaise': sgstPaise,
    'igstPaise': igstPaise,
    'roundOffPaise': roundOffPaise,
    'grandTotalPaise': grandTotalPaise,
    'paidPaise': paidPaise,
    'oldDuePaidPaise': oldDuePaidPaise,
    'paymentMode': paymentMode,
    'costPaise': costPaise,
    'profitPaise': profitPaise,
    'notes': notes,
  };

  factory Sale.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;

    int n(String k) => (d[k] as num?)?.toInt() ?? 0;

    return Sale(
      id: doc.id,
      number: d['number'] as String? ?? '',
      status: d['status'] as String? ?? 'posted',
      channel: d['channel'] as String? ?? SaleChannel.sale,

      // Customer reference.
      customerId: d['customerId'] as String?,

      // Customer snapshot.
      customerName: d['customerName'] as String? ?? '',
      customerBusinessName:
      d['customerBusinessName'] as String? ?? '',
      customerPhone: d['customerPhone'] as String? ?? '',
      customerGstin: d['customerGstin'] as String? ?? '',
      customerEmail: d['customerEmail'] as String? ?? '',
      customerAddress: d['customerAddress'] as String? ?? '',

      placeOfSupply: d['placeOfSupply'] as String? ?? '',
      date: (d['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
      isGst: d['isGst'] as bool? ?? false,
      interState: d['interState'] as bool? ?? false,
      lines: [
        for (final l in (d['lines'] as List? ?? const []))
          SaleLine.fromMap(Map<String, dynamic>.from(l as Map)),
      ],
      subtotalPaise: n('subtotalPaise'),
      cgstPaise: n('cgstPaise'),
      sgstPaise: n('sgstPaise'),
      igstPaise: n('igstPaise'),
      roundOffPaise: n('roundOffPaise'),
      grandTotalPaise: n('grandTotalPaise'),
      paidPaise: n('paidPaise'),
      oldDuePaidPaise: n('oldDuePaidPaise'),
      paymentMode: d['paymentMode'] as String? ?? PaymentMode.cash,
      notes: d['notes'] as String? ?? '',
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// Pure sale maths (no Firebase), so it can be unit tested.
class SaleCalc {
  SaleCalc._();

  static Sale build({
    required String channel,

    // Customer reference and snapshot.
    String? customerId,
    required String customerName,
    String customerBusinessName = '',
    String customerPhone = '',
    String customerGstin = '',
    String customerEmail = '',
    String customerAddress = '',

    String placeOfSupply = '',
    required DateTime date,
    required bool isGst,
    required bool interState,
    required List<SaleLine> lines,
    required int paidPaise,
    int oldDuePaidPaise = 0,
    bool paidInFull = false,
    required String paymentMode,
    String notes = '',
  }) {
    var taxable = 0;
    var cgst = 0;
    var sgst = 0;
    var igst = 0;

    final withTax = <SaleLine>[];

    for (final l in lines) {
      final t = isGst ? Money.percent(l.taxablePaise, l.gstRateBp) : 0;

      withTax.add(l.withTax(t));
      taxable += l.taxablePaise;

      if (isGst && interState) {
        igst += t;
      } else {
        final half = t ~/ 2;
        cgst += half;
        sgst += t - half;
      }
    }

    final beforeRound = taxable + cgst + sgst + igst;
    final grand = ((beforeRound + 50) ~/ 100) * 100;

    return Sale(
      channel: channel,

      // Customer reference and invoice-time snapshot.
      customerId: customerId,
      customerName: customerName,
      customerBusinessName: customerBusinessName,
      customerPhone: customerPhone,
      customerGstin: customerGstin,
      customerEmail: customerEmail,
      customerAddress: customerAddress,

      placeOfSupply: placeOfSupply,
      date: date,
      isGst: isGst,
      interState: isGst && interState,
      lines: withTax,
      subtotalPaise: taxable,
      cgstPaise: cgst,
      sgstPaise: sgst,
      igstPaise: igst,
      roundOffPaise: grand - beforeRound,
      grandTotalPaise: grand,
      paidPaise: paidInFull ? grand : paidPaise,
      oldDuePaidPaise: oldDuePaidPaise,
      paymentMode: paymentMode,
      notes: notes,
    );
  }
}

/// Totals for a period, counting only posted (not cancelled) bills.
class SalesSummary {
  const SalesSummary({
    this.salesPaise = 0,
    this.profitPaise = 0,
    this.count = 0,
  });

  final int salesPaise;
  final int profitPaise;
  final int count;

  /// [salesPaise] is the taxable value (GST is not the business's income).
  static SalesSummary compute(
      Iterable<Sale> sales,
      DateTime from,
      DateTime toExclusive, {
        String? channel,
      }) {
    var s = 0;
    var p = 0;
    var c = 0;

    for (final x in sales) {
      if (!x.isPosted) continue;
      if (channel != null && x.channel != channel) continue;
      if (x.date.isBefore(from) || !x.date.isBefore(toExclusive)) {
        continue;
      }

      s += x.subtotalPaise;
      p += x.profitPaise;
      c++;
    }

    return SalesSummary(
      salesPaise: s,
      profitPaise: p,
      count: c,
    );
  }
}