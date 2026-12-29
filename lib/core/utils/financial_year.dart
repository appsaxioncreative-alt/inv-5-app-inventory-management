/// A business financial year, e.g. April 2026 to March 2027 ("2026-27").
class FinancialYear {
  const FinancialYear(this.startYear, this.startMonth);

  final int startYear;

  /// 1-12. India usually uses 4 (April).
  final int startMonth;

  /// The financial year that contains [date].
  factory FinancialYear.forDate(DateTime date, int startMonth) =>
      FinancialYear(date.month >= startMonth ? date.year : date.year - 1, startMonth);

  DateTime get start => DateTime(startYear, startMonth, 1);

  /// First day of the NEXT financial year.
  DateTime get endExclusive => DateTime(startYear + 1, startMonth, 1);

  /// Last day of this financial year.
  DateTime get end =>
      DateTime(endExclusive.year, endExclusive.month, endExclusive.day - 1);

  bool contains(DateTime date) =>
      !date.isBefore(start) && date.isBefore(endExclusive);

  FinancialYear get next => FinancialYear(startYear + 1, startMonth);
  FinancialYear get previous => FinancialYear(startYear - 1, startMonth);

  /// "2026-27", or just "2026" for a January-December year.
  String get label => startMonth == 1
      ? '$startYear'
      : '$startYear-${((startYear + 1) % 100).toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is FinancialYear &&
      other.startYear == startYear &&
      other.startMonth == startMonth;

  @override
  int get hashCode => Object.hash(startYear, startMonth);
}
