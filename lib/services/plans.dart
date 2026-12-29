import 'ledger.dart';

class Plan {
  Plan(
    this.id,
    this.category,
    this.currency,
    this.minor,
    this.period, {
    this.anchor,
    this.index = 0,
    this.threshold = 80,
    this.version = 0,
  }) {
    if (category.isEmpty ||
        minor <= 0 ||
        threshold < 1 ||
        threshold > 100 ||
        index < 0 ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw ArgumentError('Check plan fields.');
    }
  }
  final String id, category, currency;
  final int minor, index, threshold, version;
  final Period period;
  final DateTime? anchor;
  bool get bill => anchor != null;
  DateTime occurrence(int n) {
    final d = anchor!;
    if (period != Period.month) {
      return DateTime(
        d.year,
        d.month,
        d.day + n * (period == Period.day ? 1 : 7),
      );
    }
    final last = DateTime(d.year, d.month + n + 1, 0);
    return DateTime(last.year, last.month, d.day.clamp(1, last.day));
  }

  DateTime get due => occurrence(index);
  String get occurrenceId => 'bill_${id}_${dayLabel(due)}';
  bool dueBy(DateTime now) => bill && !due.isAfter(localDay(now));
  int spent(Iterable<Spending> rows, DateTime now) {
    final window = Window.at(now, period);
    return rows
        .where(
          (r) =>
              window.contains(r.date) &&
              r.currency == currency &&
              r.category.toLowerCase() == category.toLowerCase(),
        )
        .fold(0, (a, b) => a + b.minor);
  }

  bool alert(int spent) => spent * 100 >= threshold * minor;
  Map<String, dynamic> toMap() => {
    'category': category,
    'currency': currency,
    'minor': minor,
    'period': period.name,
    'threshold': threshold,
    'anchor': bill ? dayLabel(anchor!) : null,
    'index': index,
    'version': version,
  };
  factory Plan.read(String id, Map<String, dynamic> m) => Plan(
    id,
    m['category'],
    m['currency'],
    m['minor'],
    Period.values.byName(m['period']),
    anchor: m['anchor'] == null ? null : DateTime.parse(m['anchor']),
    index: m['index'],
    threshold: m['threshold'],
    version: m['version'],
  );
  Map<String, String> fields({bool single = false}) => {
    'Category': category,
    'Amount': decimal(minor),
    'Currency': currency,
    if (!single) 'Period': period.name,
    if (bill) 'Date': dayLabel(due) else 'Alert %': '$threshold',
  };
  static String? validate(Map<String, String> fields, {bool single = false}) {
    final message = validateExpense(fields, future: !single);
    if (message != null) return message;
    if (!single && !Period.values.any((p) => p.name == fields['Period'])) {
      return 'Use day, week or month.';
    }
    if (fields.containsKey('Alert %')) {
      final n = int.tryParse(fields['Alert %']!);
      if (n == null || n < 1 || n > 100) {
        return 'Choose a percentage from 1 to 100.';
      }
    }
    return null;
  }
}
