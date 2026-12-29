import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/controllers/smart_entry_controller.dart';
import 'package:hisabmateapp/models/debt_model.dart';
import 'package:hisabmateapp/services/smart_entry/finance_query.dart';

void main() {
  test('assistant routing and repeated answer access', () async {
    final c = SmartEntryController('PKR')
      ..pendingLoaded = true
      ..debtsLoaded = true
      ..debts = [
        for (var i = 0; i < 12000; i++)
          DebtModel(
            debtId: '$i',
            direction: 'lent',
            personName: 'Person $i',
            title: 'Loan',
            totalAmount: 1,
          ),
      ];
    const inputs = [
      'Who owes me?',
      'My groups',
      'Pending sync',
      'How much do I owe Ali?',
      'I lent Ahmed 500',
      'Ali ne kitne paise dene hain?',
      'Due next 7 days',
      'Show borrowed items',
      'How much did I spend last month?',
      'مجھے کتنے پیسے لینے ہیں؟',
    ];
    final parseTimes = <int>[], readTimes = <int>[];
    for (var pass = 0; pass < 7; pass++) {
      final sw = Stopwatch()..start();
      var routed = 0;
      for (var j = 0; j < 50; j++) {
        for (final text in inputs) {
          if (FinanceQuery.parse(text) != null) routed++;
        }
      }
      if (pass > 0) parseTimes.add(sw.elapsedMicroseconds);
      expect(routed, 450);
      await c.reviewInput(inputs.first, online: false);
      sw.reset();
      for (var i = 0; i < 10; i++) {
        expect(c.answer!.lines.first, 'Receivable • PKR 12000.00');
      }
      if (pass > 0) readTimes.add(sw.elapsedMicroseconds);
    }
    parseTimes.sort();
    readTimes.sort();
    // ignore: avoid_print
    print(
      'Warm host microseconds for 500 classifications $parseTimes, 10 reads over 12k records $readTimes',
    );
    c.onClose();
  });
}
