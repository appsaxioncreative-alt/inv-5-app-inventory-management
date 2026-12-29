import 'package:business_manager/features/purchases/data/purchase_repository.dart';
import 'package:business_manager/features/purchases/domain/purchase.dart';
import 'package:business_manager/features/stock/data/stock_repository.dart';
import 'package:flutter_test/flutter_test.dart';

PurchaseLine line({
  int qtyMilli = 10000, // 10 units
  int price = 10000, // Rs 100.00
  int discount = 0,
  int gst = 1800,
}) =>
    PurchaseLine(
      itemId: 'i1',
      itemName: 'Flour',
      unit: 'kg',
      hsnCode: '1101',
      qtyMilli: qtyMilli,
      unitPricePaise: price,
      discountPaise: discount,
      gstRateBp: gst,
    );

Purchase build({
  required List<PurchaseLine> lines,
  bool isGst = true,
  String supplierState = '27',
  String businessState = '27',
  bool registered = true,
  int charges = 0,
  int paid = 0,
}) =>
    PurchaseCalc.build(
      supplierId: 's1',
      supplierName: 'Supplier',
      supplierStateCode: supplierState,
      billNumber: 'B1',
      billDate: DateTime(2026, 4, 5),
      isGst: isGst,
      businessStateCode: businessState,
      businessGstRegistered: registered,
      lines: lines,
      otherChargesPaise: charges,
      paidPaise: paid,
      paymentMode: 'credit',
    );

void main() {
  group('PurchaseCalc', () {
    test('same state: GST splits into CGST and SGST', () {
      final p = build(lines: [line()]); // 10 x 100 = 1000, 18% = 180
      expect(p.subtotalPaise, 100000);
      expect(p.interState, isFalse);
      expect(p.cgstPaise, 9000);
      expect(p.sgstPaise, 9000);
      expect(p.igstPaise, 0);
      expect(p.grandTotalPaise, 118000);
      expect(p.roundOffPaise, 0);
    });

    test('different state: whole GST is IGST', () {
      final p = build(lines: [line()], supplierState: '29');
      expect(p.interState, isTrue);
      expect(p.igstPaise, 18000);
      expect(p.cgstPaise, 0);
      expect(p.sgstPaise, 0);
    });

    test('non-GST bill has no tax', () {
      final p = build(lines: [line()], isGst: false);
      expect(p.taxTotalPaise, 0);
      expect(p.grandTotalPaise, 100000);
      expect(p.itcEligible, isFalse);
    });

    test('discount reduces the taxable value', () {
      final p = build(lines: [line(discount: 10000)]);
      expect(p.subtotalPaise, 90000);
      expect(p.taxTotalPaise, 16200);
    });

    test('odd GST paise: CGST + SGST always equals the line tax', () {
      // taxable 0.07 at 5% = 0.0035 -> 0.00 ; use 5% of 0.30 = 0.015 -> 0.02
      final p = build(lines: [line(qtyMilli: 1000, price: 30, gst: 500)]);
      expect(p.cgstPaise + p.sgstPaise, p.lines.single.taxPaise);
    });

    test('total is rounded to the nearest rupee with a round-off line', () {
      // 1 x Rs 99.60 + 0% GST = 9960 paise -> rounds to 10000
      final p = build(lines: [line(qtyMilli: 1000, price: 9960, gst: 0)]);
      expect(p.grandTotalPaise, 10000);
      expect(p.roundOffPaise, 40);
    });

    test('registered business: GST is claimable, cost excludes it', () {
      final p = build(lines: [line()]);
      expect(p.itcEligible, isTrue);
      expect(p.lines.single.costPaise, 100000);
    });

    test('unregistered business: GST becomes part of stock cost', () {
      final p = build(lines: [line()], registered: false);
      expect(p.itcEligible, isFalse);
      expect(p.lines.single.costPaise, 118000);
    });

    test('other charges are spread by taxable value and add up exactly', () {
      final p = build(
        lines: [line(price: 10000, gst: 0), line(price: 20000, gst: 0)],
        charges: 10000, // Rs 100
      );
      final costs = p.lines.map((l) => l.costPaise).toList();
      // taxable 1000 and 2000 -> charges 33.33 and 66.67
      expect(costs[0], 100000 + 3333);
      expect(costs[1], 200000 + 6667);
      expect(costs[0] + costs[1], p.subtotalPaise + 10000);
    });

    test('due amount is total minus paid', () {
      final p = build(lines: [line()], paid: 18000);
      expect(p.duePaise, 100000);
    });
  });

  group('validateForPosting', () {
    test('accepts a complete purchase', () {
      expect(() => PurchaseRepository.validateForPosting(build(lines: [line()])),
          returnsNormally);
    });

    test('rejects an empty purchase', () {
      expect(() => PurchaseRepository.validateForPosting(build(lines: [])),
          throwsA(anything));
    });

    test('rejects paying more than the bill total', () {
      expect(
        () => PurchaseRepository.validateForPosting(
            build(lines: [line()], paid: 999999999)),
        throwsA(anything),
      );
    });
  });

  group('groupStock', () {
    StockBatch batch(String id, String item, int remaining, int total, int qty,
            DateTime date) =>
        StockBatch(
          id: id,
          itemId: item,
          itemName: item,
          unit: 'kg',
          purchaseNumber: 'PUR-1',
          supplierName: 'S',
          receivedDate: date,
          qtyMilli: qty,
          remainingQtyMilli: remaining,
          unitCostPaise: 0,
          totalCostPaise: total,
        );

    test('groups by item, oldest batch first, values proportionally', () {
      final stock = groupStock([
        batch('b2', 'Sugar', 5000, 50000, 10000, DateTime(2026, 5, 1)),
        batch('b1', 'Sugar', 10000, 80000, 10000, DateTime(2026, 4, 1)),
        batch('b3', 'Flour', 1000, 10000, 1000, DateTime(2026, 4, 1)),
        batch('b4', 'Flour', 0, 10000, 1000, DateTime(2026, 4, 2)),
      ]);
      expect(stock.map((s) => s.itemName), ['Flour', 'Sugar']);
      final sugar = stock.last;
      expect(sugar.batches.map((b) => b.id), ['b1', 'b2']);
      expect(sugar.qtyMilli, 15000);
      // b1 full 80000 + b2 half of 50000
      expect(sugar.valuePaise, 80000 + 25000);
      // empty batch is ignored
      expect(stock.first.batches.length, 1);
    });
  });
}
