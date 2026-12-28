import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/services/receipt.dart';

void main() {
  test(
    'extract total without adding subtotal or cash; edits keep duplicate key',
    () {
      final receipt = Receipt.parse(
        'Ali Mart\n2024/02/29\nRice 1,100.00\nTax 10\nSubtotal 1100\nGrand Total PKR 1,110.00\nCash 2000',
      );
      expect(receipt.fields['Amount'], '1110.00');
      expect(receipt.fields['Items'], 'Rice 1,100.00');
      expect(receipt.fields['Date'], '2024-02-29');
      expect(receipt.fields['Currency'], 'PKR');
      expect(
        Receipt.fingerprint(receipt.fields),
        Receipt.fingerprint({
          ...receipt.fields,
          'Category': 'Food',
          'Merchant': 'ALI  MART',
          'Amount': '1110',
        }),
      );
    },
  );
  test(
    'uncertain currency, date, conflicting totals and poor scans need review',
    () {
      final receipt = Receipt.parse(
        'Shop\n2025-02-29\nTOTAL USD 10\nTotal PKR 99',
      );
      for (final field in ['Date', 'Amount', 'Currency']) {
        expect(receipt.fields[field], isEmpty);
      }
      expect(Receipt.validate(receipt.fields), isNotNull);
      expect(() => Receipt.parse('    '), throwsFormatException);
    },
  );
}
