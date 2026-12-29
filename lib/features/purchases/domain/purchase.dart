import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/utils/money.dart';
import '../../../core/utils/quantity.dart';

class PurchaseStatus {
  PurchaseStatus._();
  static const draft = 'draft';
  static const posted = 'posted';
  static const reversed = 'reversed';
}

class PaymentMode {
  PaymentMode._();
  static const cash = 'cash';
  static const bank = 'bank';
  static const credit = 'credit';
  static const all = [cash, bank, credit];
}

class PurchaseLine {
  const PurchaseLine({
    required this.itemId,
    required this.itemName,
    required this.unit,
    required this.hsnCode,
    required this.qtyMilli,
    required this.unitPricePaise,
    this.discountPaise = 0,
    this.gstRateBp = 0,
    this.taxPaise = 0,
    this.costPaise = 0,
  });

  final String itemId;
  final String itemName;
  final String unit;
  final String hsnCode;
  final int qtyMilli;
  final int unitPricePaise;
  final int discountPaise;
  final int gstRateBp;

  /// Filled in by [PurchaseCalc.build]: GST on this line.
  final int taxPaise;

  /// Filled in by [PurchaseCalc.build]: landed cost of this line, which
  /// becomes the stock batch's original cost.
  final int costPaise;

  int get grossPaise => Quantity.lineAmount(qtyMilli, unitPricePaise);
  int get taxablePaise => grossPaise - discountPaise;

  PurchaseLine withCalc({required int taxPaise, required int costPaise}) =>
      PurchaseLine(
        itemId: itemId,
        itemName: itemName,
        unit: unit,
        hsnCode: hsnCode,
        qtyMilli: qtyMilli,
        unitPricePaise: unitPricePaise,
        discountPaise: discountPaise,
        gstRateBp: gstRateBp,
        taxPaise: taxPaise,
        costPaise: costPaise,
      );

  Map<String, dynamic> toMap() => {
    'itemId': itemId,
    'itemName': itemName,
    'unit': unit,
    'hsnCode': hsnCode,
    'qtyMilli': qtyMilli,
    'unitPricePaise': unitPricePaise,
    'discountPaise': discountPaise,
    'gstRateBp': gstRateBp,
    'taxablePaise': taxablePaise,
    'taxPaise': taxPaise,
    'costPaise': costPaise,
  };

  factory PurchaseLine.fromMap(Map<String, dynamic> m) => PurchaseLine(
    itemId: m['itemId'] as String? ?? '',
    itemName: m['itemName'] as String? ?? '',
    unit: m['unit'] as String? ?? '',
    hsnCode: m['hsnCode'] as String? ?? '',
    qtyMilli: (m['qtyMilli'] as num?)?.toInt() ?? 0,
    unitPricePaise: (m['unitPricePaise'] as num?)?.toInt() ?? 0,
    discountPaise: (m['discountPaise'] as num?)?.toInt() ?? 0,
    gstRateBp: (m['gstRateBp'] as num?)?.toInt() ?? 0,
    taxPaise: (m['taxPaise'] as num?)?.toInt() ?? 0,
    costPaise: (m['costPaise'] as num?)?.toInt() ?? 0,
  );
}

class Purchase {
  const Purchase({
    this.id,
    this.number = '',
    this.status = PurchaseStatus.draft,
    required this.supplierId,
    required this.supplierName,
    this.supplierStateCode = '',
    required this.billNumber,
    required this.billDate,
    required this.isGst,
    required this.interState,
    required this.itcEligible,
    required this.lines,
    this.otherChargesPaise = 0,
    required this.subtotalPaise,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
    required this.roundOffPaise,
    required this.grandTotalPaise,
    this.paidPaise = 0,
    this.paymentMode = PaymentMode.cash,
    this.paidById = '',
    this.paidByName = '',
    this.notes = '',
    this.batchIds = const [],
    this.createdAt,
  });

  final String? id;
  final String number;
  final String status;
  final String supplierId;
  final String supplierName;
  final String supplierStateCode;
  final String billNumber;
  final DateTime billDate;

  /// GST bill (true) or non-GST bill (false).
  final bool isGst;

  /// Supplier is in another state, so IGST applies instead of CGST+SGST.
  final bool interState;

  /// Input tax credit can be claimed: GST bill AND our business is registered.
  /// When false, GST is a cost and is added to the stock cost.
  final bool itcEligible;

  final List<PurchaseLine> lines;
  final int otherChargesPaise;
  final int subtotalPaise;
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;
  final int roundOffPaise;
  final int grandTotalPaise;
  final int paidPaise;
  final String paymentMode;

  /// Person who paid. Empty means the company paid.
  final String paidById;
  final String paidByName;

  final String notes;
  final List<String> batchIds;
  final DateTime? createdAt;

  int get taxTotalPaise => cgstPaise + sgstPaise + igstPaise;

  /// Amount still owed to the supplier.
  int get duePaise => grandTotalPaise - paidPaise;

  bool get isDraft => status == PurchaseStatus.draft;
  bool get isPosted => status == PurchaseStatus.posted;
  bool get isReversed => status == PurchaseStatus.reversed;

  Map<String, dynamic> toMap() => {
    'number': number,
    'supplierId': supplierId,
    'supplierName': supplierName,
    'supplierStateCode': supplierStateCode,
    'billNumber': billNumber,
    'billDate': Timestamp.fromDate(billDate),
    'isGst': isGst,
    'interState': interState,
    'itcEligible': itcEligible,
    'lines': [for (final l in lines) l.toMap()],
    'otherChargesPaise': otherChargesPaise,
    'subtotalPaise': subtotalPaise,
    'cgstPaise': cgstPaise,
    'sgstPaise': sgstPaise,
    'igstPaise': igstPaise,
    'roundOffPaise': roundOffPaise,
    'grandTotalPaise': grandTotalPaise,
    'paidPaise': paidPaise,
    'paymentMode': paymentMode,
    'paidById': paidById,
    'paidByName': paidByName,
    'notes': notes,
  };

  factory Purchase.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    int n(String k) => (d[k] as num?)?.toInt() ?? 0;
    return Purchase(
      id: doc.id,
      number: d['number'] as String? ?? '',
      status: d['status'] as String? ?? PurchaseStatus.draft,
      supplierId: d['supplierId'] as String? ?? '',
      supplierName: d['supplierName'] as String? ?? '',
      supplierStateCode: d['supplierStateCode'] as String? ?? '',
      billNumber: d['billNumber'] as String? ?? '',
      billDate: (d['billDate'] as Timestamp?)?.toDate() ?? DateTime.now(),
      isGst: d['isGst'] as bool? ?? false,
      interState: d['interState'] as bool? ?? false,
      itcEligible: d['itcEligible'] as bool? ?? false,
      lines: [
        for (final l in (d['lines'] as List? ?? const []))
          PurchaseLine.fromMap(Map<String, dynamic>.from(l as Map)),
      ],
      otherChargesPaise: n('otherChargesPaise'),
      subtotalPaise: n('subtotalPaise'),
      cgstPaise: n('cgstPaise'),
      sgstPaise: n('sgstPaise'),
      igstPaise: n('igstPaise'),
      roundOffPaise: n('roundOffPaise'),
      grandTotalPaise: n('grandTotalPaise'),
      paidPaise: n('paidPaise'),
      paymentMode: d['paymentMode'] as String? ?? PaymentMode.cash,
      paidById: d['paidById'] as String? ?? '',
      paidByName: d['paidByName'] as String? ?? '',
      notes: d['notes'] as String? ?? '',
      batchIds: List<String>.from(d['batchIds'] as List? ?? const []),
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// Pure purchase maths (no Firebase), so it can be unit tested.
class PurchaseCalc {
  PurchaseCalc._();

  static Purchase build({
    String? id,
    required String supplierId,
    required String supplierName,
    required String supplierStateCode,
    required String billNumber,
    required DateTime billDate,
    required bool isGst,
    required String businessStateCode,
    required bool businessGstRegistered,
    required List<PurchaseLine> lines,
    required int otherChargesPaise,
    required int paidPaise,
    required String paymentMode,
    String paidById = '',
    String paidByName = '',
    String notes = '',
  }) {
    // If either state is unknown we assume the same state (CGST + SGST).
    final interState = isGst &&
        supplierStateCode.isNotEmpty &&
        businessStateCode.isNotEmpty &&
        supplierStateCode != businessStateCode;
    final itcEligible = isGst && businessGstRegistered;

    var taxable = 0, cgst = 0, sgst = 0, igst = 0;
    final tax = <int>[];
    for (final l in lines) {
      final t = isGst ? Money.percent(l.taxablePaise, l.gstRateBp) : 0;
      tax.add(t);
      taxable += l.taxablePaise;
      if (interState) {
        igst += t;
      } else {
        final half = t ~/ 2;
        cgst += half;
        sgst += t - half; // keeps cgst + sgst exactly equal to the line tax
      }
    }

    // Spread freight and other charges over the lines in proportion to their
    // taxable value; the last line takes the rounding remainder.
    final alloc = List<int>.filled(lines.length, 0);
    if (lines.isNotEmpty && otherChargesPaise != 0) {
      var used = 0;
      for (var i = 0; i < lines.length - 1; i++) {
        alloc[i] = taxable == 0
            ? 0
            : otherChargesPaise * lines[i].taxablePaise ~/ taxable;
        used += alloc[i];
      }
      alloc[lines.length - 1] = otherChargesPaise - used;
    }

    final calculated = [
      for (var i = 0; i < lines.length; i++)
        lines[i].withCalc(
          taxPaise: tax[i],
          costPaise: lines[i].taxablePaise +
              alloc[i] +
              (itcEligible ? 0 : tax[i]), // unclaimable GST becomes cost
        ),
    ];

    final beforeRound = taxable + cgst + sgst + igst + otherChargesPaise;
    final grand = ((beforeRound + 50) ~/ 100) * 100; // nearest rupee

    return Purchase(
      id: id,
      supplierId: supplierId,
      supplierName: supplierName,
      supplierStateCode: supplierStateCode,
      billNumber: billNumber,
      billDate: billDate,
      isGst: isGst,
      interState: interState,
      itcEligible: itcEligible,
      lines: calculated,
      otherChargesPaise: otherChargesPaise,
      subtotalPaise: taxable,
      cgstPaise: cgst,
      sgstPaise: sgst,
      igstPaise: igst,
      roundOffPaise: grand - beforeRound,
      grandTotalPaise: grand,
      paidPaise: paidPaise,
      paymentMode: paymentMode,
      paidById: paidById,
      paidByName: paidByName,
      notes: notes,
    );
  }
}