import 'package:business_manager/core/utils/financial_year.dart';
import 'package:business_manager/core/utils/quantity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FinancialYear (April start)', () {
    test('March belongs to the previous year, April starts a new one', () {
      expect(FinancialYear.forDate(DateTime(2027, 3, 31), 4).label, '2026-27');
      expect(FinancialYear.forDate(DateTime(2027, 4, 1), 4).label, '2027-28');
      expect(FinancialYear.forDate(DateTime(2026, 12, 22), 4).label, '2026-27');
    });

    test('start, end and contains', () {
      final fy = FinancialYear.forDate(DateTime(2026, 12, 22), 4);
      expect(fy.start, DateTime(2026, 4, 1));
      expect(fy.end, DateTime(2027, 3, 31));
      expect(fy.contains(DateTime(2027, 3, 31)), isTrue);
      expect(fy.contains(DateTime(2027, 4, 1)), isFalse);
      expect(fy.contains(DateTime(2026, 3, 31)), isFalse);
    });

    test('next and previous', () {
      final fy = FinancialYear(2026, 4);
      expect(fy.next.label, '2027-28');
      expect(fy.previous.label, '2025-26');
    });

    test('century rollover label', () {
      expect(FinancialYear(2099, 4).label, '2099-00');
    });
  });

  group('FinancialYear (calendar year)', () {
    test('January start uses a single-year label', () {
      final fy = FinancialYear.forDate(DateTime(2026, 6, 1), 1);
      expect(fy.label, '2026');
      expect(fy.end, DateTime(2026, 12, 31));
    });
  });

  group('Quantity', () {
    test('parses up to 3 decimals', () {
      expect(Quantity.parseToMilli('12'), 12000);
      expect(Quantity.parseToMilli('2.5'), 2500);
      expect(Quantity.parseToMilli('0.125'), 125);
      expect(Quantity.parseToMilli('1,200.5'), 1200500);
    });

    test('rejects invalid input', () {
      expect(Quantity.parseToMilli('1.2345'), isNull);
      expect(Quantity.parseToMilli('-1'), isNull);
      expect(Quantity.parseToMilli('abc'), isNull);
      expect(Quantity.parseToMilli(''), isNull);
    });

    test('formats without trailing zeros', () {
      expect(Quantity.format(12500), '12.5');
      expect(Quantity.format(3000), '3');
      expect(Quantity.format(125), '0.125');
      expect(Quantity.format(-250), '-0.25');
    });

    test('line amount rounds half up', () {
      expect(Quantity.lineAmount(2500, 10000), 25000); // 2.5 x 100.00
      expect(Quantity.lineAmount(1, 500), 1); // 0.001 x 5.00 = 0.005 -> 0.01
      expect(Quantity.lineAmount(1, 499), 0);
    });
  });
}
