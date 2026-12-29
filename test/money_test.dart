import 'package:business_manager/core/utils/money.dart';
import 'package:business_manager/features/business/domain/business.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Money.parseToPaise', () {
    test('parses whole and decimal amounts', () {
      expect(Money.parseToPaise('1250'), 125000);
      expect(Money.parseToPaise('1,250.5'), 125050);
      expect(Money.parseToPaise('99.99'), 9999);
      expect(Money.parseToPaise('₹ 0'), 0);
    });

    test('rejects invalid input', () {
      expect(Money.parseToPaise(''), isNull);
      expect(Money.parseToPaise('abc'), isNull);
      expect(Money.parseToPaise('1.234'), isNull);
      expect(Money.parseToPaise('-5'), isNull);
    });
  });

  group('Money.format', () {
    test('uses Indian digit grouping', () {
      expect(Money.format(12500000), '₹1,25,000');
      expect(Money.format(8500000), '₹85,000');
      expect(Money.format(0), '₹0');
      expect(Money.format(10000000000), '₹10,00,00,000');
    });

    test('shows paise only when present and handles negatives', () {
      expect(Money.format(12345), '₹123.45');
      expect(Money.format(-500000), '-₹5,000');
      expect(Money.format(12500000, symbol: false), '1,25,000');
    });
  });

  group('Money.percent (GST rounding)', () {
    test('18% of 1000.00 is 180.00', () {
      expect(Money.percent(100000, 1800), 18000);
    });

    test('rounds half up to the nearest paisa', () {
      // 5% of 0.10 = 0.005 -> rounds up to 0.01
      expect(Money.percent(10, 500), 1);
      // 18% of 0.03 = 0.0054 -> 0.01
      expect(Money.percent(3, 1800), 1);
      // 5% of 0.09 = 0.0045 -> 0.00
      expect(Money.percent(9, 500), 0);
    });

    test('is symmetric for negative amounts (reversals)', () {
      expect(Money.percent(-10, 500), -1);
    });
  });

  group('isValidGstinFormat', () {
    test('accepts a well-formed GSTIN', () {
      expect(isValidGstinFormat('27AAPFU0939F1ZV'), isTrue);
    });

    test('rejects malformed values', () {
      expect(isValidGstinFormat('27AAPFU0939F1Z'), isFalse);
      expect(isValidGstinFormat('27aapfu0939f1zv'), isFalse);
      expect(isValidGstinFormat(''), isFalse);
    });
  });
}
