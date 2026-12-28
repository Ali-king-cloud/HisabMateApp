import 'dart:convert';

import 'ledger.dart';

class Receipt {
  Receipt(this.fields, this.confidence);
  final Map<String, String> fields, confidence;
  static Receipt parse(String raw) {
    final lines = raw
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(160)
        .toList();
    if (lines.length < 2) {
      throw const FormatException(
        'Try a sharper image showing the full receipt.',
      );
    }
    final dates = <String>{},
        codes = <String>{},
        totals = <int>{},
        items = <String>[];
    final datePattern = RegExp(r'\b(\d{4})[-/](\d{2})[-/](\d{2})\b');
    final price = RegExp(
      r'(?:^|\s|[$€£])(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{1,2}))?\s*(?:USD|PKR|GBP|EUR|RS\.?)?$',
      caseSensitive: false,
    );
    final currency = RegExp(
      r'\b(PKR|USD|GBP|EUR|RS|RUPEES)\b|€|£|روپے',
      caseSensitive: false,
    );
    final total = RegExp(
      r'^(?:grand\s+total|total(?:\s+(?:amount|due))?|amount\s+due|net\s+total)\b',
      caseSensitive: false,
    );
    final exclude = RegExp(
      r'^(?:sub\s*total|cash|change|tax|discount|vat|balance|round|card|invoice|order|phone|tel)\b',
      caseSensitive: false,
    );
    for (final line in lines) {
      for (final match in currency.allMatches(line)) {
        final token = match[0]!.toUpperCase();
        codes.add(switch (token) {
          'RS' || 'RUPEES' || 'روپے' => 'PKR',
          '€' => 'EUR',
          '£' => 'GBP',
          _ => token,
        });
      }
      final date = datePattern.firstMatch(line);
      if (date != null) {
        final day = date[0]!.replaceAll('/', '-');
        if (strictDay(day) != null) dates.add(day);
        continue;
      }
      final value = price.firstMatch(line);
      if (value == null) continue;
      final minor = parseMinor(
        value[1]!.replaceAll(',', '') + '.' + (value[2] ?? '00'),
      );
      if (minor == null) continue;
      if (total.hasMatch(line)) {
        totals.add(minor);
      } else if (!exclude.hasMatch(line) &&
          value.start > 0 &&
          RegExp('[a-zA-Z]').hasMatch(line.substring(0, value.start))) {
        items.add(line);
      }
    }
    if (totals.isEmpty && items.isEmpty) {
      throw const FormatException('No prices found. Try better lighting.');
    }
    final fields = {
      'Merchant':
          RegExp('[a-zA-Z]').hasMatch(lines.first) &&
              !total.hasMatch(lines.first) &&
              !lines.first.contains(datePattern)
          ? lines.first
          : '',
      'Items': items.join('\n'),
      'Category': '',
      'Date': dates.length == 1 ? dates.single : '',
      'Currency': codes.length == 1 ? codes.single : '',
      'Amount': totals.length == 1 ? decimal(totals.single) : '',
    };
    return Receipt(fields, {
      for (final e in fields.entries)
        e.key: e.value.isEmpty
            ? 'Enter manually'
            : ['Items', 'Merchant'].contains(e.key)
            ? 'Low confidence'
            : 'Matched format · verify',
    });
  }

  static String? validate(Map<String, String> fields) {
    if (fields['Merchant']!.trim().isEmpty) return 'Enter the merchant.';
    return validateExpense(fields);
  }

  static String fingerprint(Map<String, String> values) => jsonEncode([
    'receipt',
    values['Merchant']!.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' '),
    values['Date'],
    values['Currency']!.toUpperCase(),
    parseMinor(values['Amount']!),
  ]);
}
