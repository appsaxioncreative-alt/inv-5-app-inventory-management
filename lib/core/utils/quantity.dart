/// Quantities are stored as integer thousandths ("milli-units") of the item's
/// unit, so 2.5 kg is 2500. This avoids floating point errors in stock.
class Quantity {
  Quantity._();

  /// Parses "12", "12.5" or "0.125" (max 3 decimals) into milli-units.
  /// Returns null for invalid input. Zero is valid here; callers check > 0.
  static int? parseToMilli(String input) {
    final cleaned = input.replaceAll(',', '').trim();
    final m = RegExp(r'^(\d+)(?:\.(\d{1,3}))?$').firstMatch(cleaned);
    if (m == null) return null;
    final whole = int.parse(m.group(1)!);
    final frac = (m.group(2) ?? '').padRight(3, '0');
    return whole * 1000 + int.parse(frac);
  }

  /// 12500 -> "12.5", 3000 -> "3", -250 -> "-0.25".
  static String format(int milli) {
    final negative = milli < 0;
    final abs = milli.abs();
    final whole = abs ~/ 1000;
    final frac = abs % 1000;
    var text = '$whole';
    if (frac != 0) {
      text += '.${frac.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '')}';
    }
    return negative ? '-$text' : text;
  }

  /// Amount in paise for [qtyMilli] units at [unitPricePaise] per unit,
  /// rounded half up to the nearest paisa.
  static int lineAmount(int qtyMilli, int unitPricePaise) =>
      (qtyMilli * unitPricePaise + 500) ~/ 1000;
}
