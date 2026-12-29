import 'money.dart';

enum Period { day, week, month }

DateTime localDay(DateTime value) {
  final d = value.toLocal();
  return DateTime(d.year, d.month, d.day);
}

String dayLabel(DateTime d) => localDay(d).toIso8601String().split('T').first;
String decimal(int minor) =>
    '${minor < 0 ? '-' : ''}${minor.abs() ~/ 100}.${(minor.abs() % 100).toString().padLeft(2, '0')}';
int? parseMinor(String value) {
  if (!RegExp(r'^\d{1,11}(?:\.\d{1,2})?$').hasMatch(value.trim())) return null;
  final parts = value.trim().split('.');
  final amount =
      int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  return amount > 0 && amount <= maxMoneyMinor ? amount : null;
}

class Window {
  Window(this.start, this.end);
  final DateTime start, end;
  factory Window.at(DateTime date, Period period) {
    final d = localDay(date);
    final offset = d.day - d.weekday + 1;
    return switch (period) {
      Period.day => Window(d, DateTime(d.year, d.month, d.day + 1)),
      Period.week => Window(
        DateTime(d.year, d.month, offset),
        DateTime(d.year, d.month, offset + 7),
      ),
      Period.month => Window(
        DateTime(d.year, d.month),
        DateTime(d.year, d.month + 1),
      ),
    };
  }
  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);
  String get label =>
      '${dayLabel(start)} – ${dayLabel(DateTime(end.year, end.month, end.day - 1))}';
}

class Spending {
  Spending(
    this.id,
    this.category,
    this.currency,
    this.minor,
    this.date, {
    this.pending = false,
    this.revision = 0,
    this.merchant = '',
  }) {
    if (category.trim().isEmpty ||
        minor <= 0 ||
        minor > maxMoneyMinor ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw const FormatException('Check expense fields.');
    }
  }
  final String id, category, currency, merchant;
  final int minor, revision;
  final DateTime date;
  final bool pending;
  String get label => '$currency ${decimal(minor)}';
}

class LedgerBatch {
  LedgerBatch(this.rows, {this.partial = false, this.more = false});
  final List<Spending> rows;
  final bool partial, more;
}

class Ledger {
  final _indexed = <String, Spending>{};
  bool partial = false, more = true;
  List<Spending>? _ordered;
  List<Spending> get ordered =>
      _ordered ??= (_indexed.values.toList()
        ..sort((a, b) {
          final date = b.date.compareTo(a.date);
          return date != 0 ? date : b.id.compareTo(a.id);
        }));
  void append(LedgerBatch batch, Window window) {
    _ordered = null;
    for (final row in batch.rows) {
      if (window.contains(row.date) && _indexed[row.id]?.pending != true) {
        _indexed[row.id] = row;
      }
    }
    partial |= batch.partial;
    more = batch.more;
  }

  List<Spending> filter([String query = '', String currency = '']) {
    final q = query.toLowerCase().trim();
    return ordered
        .where(
          (r) =>
              (currency.isEmpty || r.currency == currency) &&
              (q.isEmpty ||
                  '${r.category} ${r.merchant}'.toLowerCase().contains(q)),
        )
        .toList();
  }

  static Map<String, int> totals(Iterable<Spending> rows) {
    final result = <String, int>{};
    for (final r in rows) {
      result[r.currency] = (result[r.currency] ?? 0) + r.minor;
    }
    return result;
  }
}

DateTime? strictDay(String text) {
  final d = DateTime.tryParse(text);
  return d != null && dayLabel(d) == text ? d : null;
}

String? validateExpense(Map<String, String> values, {bool future = false}) {
  if (values['Category']!.isEmpty || parseMinor(values['Amount']!) == null) {
    return 'Enter a category and a positive amount with up to two decimals.';
  }
  if (!RegExp(r'^[A-Z]{3}$').hasMatch(values['Currency']!.toUpperCase())) {
    return 'Use a three-letter currency.';
  }
  if (values.containsKey('Date')) {
    final date = strictDay(values['Date']!);
    if (date == null || !future && date.isAfter(DateTime.now())) {
      return 'Check the date (YYYY-MM-DD).';
    }
  }
  return null;
}
