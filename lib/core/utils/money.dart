/// Money is always stored as integer paise (1 rupee = 100 paise).
/// Never use double for amounts.
class Money {
  Money._();

  /// Parses user input such as "1250", "1,250.5" or "99.99" into paise.
  /// Returns null if the text is not a valid amount (max 2 decimals).
  static int? parseToPaise(String input) {
    final cleaned = input.replaceAll(',', '').replaceAll('₹', '').trim();
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(cleaned);
    if (match == null) return null;
    final rupees = int.parse(match.group(1)!);
    final fraction = (match.group(2) ?? '').padRight(2, '0');
    return rupees * 100 + int.parse(fraction);
  }

  /// Formats paise with Indian digit grouping, e.g. 12500000 -> "₹1,25,000".
  /// Shows decimals only when the amount has paise.
  static String format(int paise, {bool symbol = true}) {
    final negative = paise < 0;
    final abs = paise.abs();
    final rupees = abs ~/ 100;
    final fraction = abs % 100;

    final grouped = _groupIndian(rupees.toString());
    final decimals = fraction == 0 ? '' : '.${fraction.toString().padLeft(2, '0')}';
    return '${negative ? '-' : ''}${symbol ? '₹' : ''}$grouped$decimals';
  }

  static String _groupIndian(String digits) {
    if (digits.length <= 3) return digits;
    final lastThree = digits.substring(digits.length - 3);
    var rest = digits.substring(0, digits.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    return '${parts.join(',')},$lastThree';
  }

  /// Percentage of an amount using basis points (1% = 100 bp), rounded half
  /// up to the nearest paisa. GST at 18% is `percent(paise, 1800)`.
  /// This is the single GST rounding rule for the whole app.
  static int percent(int paise, int basisPoints) {
    final product = paise * basisPoints;
    if (product >= 0) return (product + 5000) ~/ 10000;
    return -((-product + 5000) ~/ 10000);
  }
}
