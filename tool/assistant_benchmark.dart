import 'package:hisabmateapp/models/smart_transaction_draft.dart';
import 'package:hisabmateapp/services/smart_entry/financial_context.dart';
import 'package:hisabmateapp/services/smart_entry/smart_entry_engine.dart';

void main() {
  final samples = {
    'Ahmed ko 500 rupay diye thay.': [Intent.unknown],
    'Ahmed ne kal baqi 1000 bhi wapis kar diye.': [Intent.received],
    'Ali se 2 hazar liye': [Intent.borrowed],
    'احمد سے ۲۰۰۰ ادھار لیے': [Intent.borrowed],
    'علی کو ۵۰۰ قرض دیے': [Intent.lent],
    'I lent Ali 500': [Intent.lent],
    'I borrowed 50 from Ahmed': [Intent.borrowed],
    'I repaid Ali 30': [Intent.repaid],
    'Ali lent me 500': [Intent.borrowed],
    'I spent 40 on lunch': [Intent.expense],
    'Kal 300 petrol pe aur 500 khanay pe kharch kiye.': [
      Intent.expense,
      Intent.expense,
    ],
    'Ali ko laptop diya hai Monday ko wapis lena hai': [Intent.itemLent],
    'Kal dinner par 4500 kharch hue Ahmed aur Bilal ke sath equally split krdo':
        [Intent.shared],
    'Ahmed se 2 hazar liye aur Bilal ko 500 diye': [
      Intent.borrowed,
      Intent.unknown,
    ],
    'Ahmed ne 5000 diye, us mein se 2000 wapis kar diye.': [
      Intent.unknown,
      Intent.unknown,
    ],
    'I fronted Sara 45 for her trip': [Intent.lent],
    'I covered 100 for groceries': [Intent.expense],
  };
  final engine = SmartEntryEngine(clock: () => DateTime(2026, 12, 26, 12));
  final memory = FinancialContext();
  int correct = 0, requests = 0;
  final times = <int>[];
  for (var pass = 0; pass < 21; pass++) {
    for (final e in samples.entries) {
      final timer = Stopwatch()..start();
      final events = memory.parse(engine, e.key, 'PKR');
      timer.stop();
      if (pass == 0) {
        if (events.map((d) => d.intent).join(',') == e.value.join(',')) {
          correct++;
        }
        if (memory.needsHelp(events)) {
          requests++;
        }
      } else {
        times.add(timer.elapsedMicroseconds);
      }
    }
  }
  times.sort();
  // ignore: avoid_print
  print(
    'Exact intent sequences $correct/${samples.length}. Gemini requests if enabled $requests/${samples.length}. Warm local latency median ${times[times.length ~/ 2]} us, p95 ${times[(times.length * .95).floor()]} us.',
  );
}
