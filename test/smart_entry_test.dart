import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/models/smart_transaction_draft.dart';
import 'package:hisabmateapp/services/smart_entry/smart_entry_engine.dart';
import 'package:hisabmateapp/services/smart_entry/lexicon.dart';

void main() {
  final engine = SmartEntryEngine(clock: () => DateTime(2026, 12, 26, 10));
  SmartDraft read(String s) => engine.parse(s).single;
  for (final e in {
    'I repaid Ali 250': Intent.repaid,
    'I paid back Ali 100': Intent.repaid,
    'Ali paid me back 100': Intent.received,
    'Ali repaid 20': Intent.received,
    'I borrowed 50 from Ali': Intent.borrowed,
    'Ali lent me 100': Intent.borrowed,
    'Ali borrowed 500 from me': Intent.lent,
    'I returned 500 to Ali': Intent.repaid,
    'Ali ko 200 wapas diye': Intent.repaid,
    'Ali ne mujhe 200 diye': Intent.unknown,
    'Ali lent 50 to Ahmed': Intent.unknown,
  }.entries) {
    test('direction ${e.key}', () => expect(read(e.key).intent, e.value));
  }
  for (final phrase in [
    'five hundered',
    'minus 500',
    'negative 3',
    '3 hzar',
    '2 thousan',
  ]) {
    test(
      'unclear speech $phrase',
      () => expect(read('I lent Ali $phrase').minor, isNull),
    );
  }
  for (final e in {
    '5k': 5000,
    '2 hazar': 2000,
    '1 lakh': 100000,
    '1.5 lakh': 150000,
    'dhai hazar': 2500,
    'sawa lakh': 125000,
    'dedh lakh': 150000,
    '2 crore': 20000000,
    'Rs. 5,000': 5000,
    'PKR 4500': 4500,
    '۵۰۰۰': 5000,
    '٤٥٠٠': 4500,
    'دو ہزار': 2000,
    'ڈھائی ہزار': 2500,
    'five thousand': 5000,
    'three hundred': 300,
    '1 lac': 100000,
    '500 rupees': 500,
    '2 hazaar': 2000,
    '7k': 7000,
    '۸ ہزار': 8000,
    '1,000,000': 1000000,
    '10 paisay': 10,
    'سوا لاکھ': 125000,
    'ڈیڑھ لاکھ': 150000,
    'دو کروڑ': 20000000,
    '5.25k': 5250,
    'Rs. 50,000': 50000,
    '5 lakh': 500000,
    '2.5 crore': 25000000,
  }.entries) {
    for (final phrase in [
      'Ali se ${e.key} udhaar liye hain',
      'I lent Ahmed ${e.key}',
      'احمد سے ${e.key} ادھار لیے',
    ]) {
      test(phrase, () {
        final d = read(phrase);
        expect(d.minor, e.value * 100);
        expect(
          d.intent,
          phrase.startsWith('I ') ? Intent.lent : Intent.borrowed,
        );
        expect(
          d.person,
          phrase.startsWith('I ')
              ? 'Ahmed'
              : phrase.startsWith('Ali')
              ? 'Ali'
              : 'احمد',
        );
        expect(d.question, isNull);
      });
    }
  }
  for (final e in {
    'next Friday': 101,
    'Monday': 1228,
    'aglay hafte': 102,
    'next month': 126,
    'mahine ke akhir mein': 1231,
    '3 din baad': 1229,
    '2 haftay baad': 109,
    '15 January': 115,
    'kal': 1227,
    'parson': 1228,
    'tomorrow': 1227,
    'next Saturday': 102,
    'in 2 days': 1228,
    'end of month': 1231,
    'اگلے جمعہ': 101,
  }.entries) {
    test('due ${e.key}', () {
      final d = read('Ahmed ko 5000 rupay diye hain ${e.key} wapis lene hain');
      expect(d.intent, Intent.lent);
      expect(
        d.due,
        DateTime(e.value < 200 ? 2027 : 2026, e.value ~/ 100, e.value % 100),
      );
      expect(d.minor, 500000);
    });
  }
  for (final e in {
    'yesterday': 25,
    'kal': 25,
    'parson': 24,
    'today': 26,
    'aaj': 26,
    'کل': 25,
    'آج': 26,
    'پرسوں': 24,
    '3 days ago': 23,
  }.entries) {
    test(
      'past ${e.key}',
      () => expect(read('${e.key} I lent Ali 50').date.day, e.value),
    );
  }
  for (final s in [
    'Ali ne abhi tak paise nahi diye',
    'Kal Ahmed ko paise dene hain',
    'Ahmed ko 5000 dene thay lekin nahi diye',
    'I did not lend Ali 50',
    'I never lent Ali 200',
    'I will pay Ali 10',
    'Ali ne 500 nhi diye',
    'Ali ne paise nai diye',
    'احمد نے پیسے نہیں دیے',
    'علی کو کل پیسے دینے ہیں',
    'I might lend 50',
    'Did Ali pay 500?',
    'I plan to lend 500',
    'Ali has not repaid 10',
    'I didn\'t pay 5',
    'maybe I lent 100',
    'Ahmed ko kal 50 dena hai',
  ]) {
    test('blocked $s', () {
      expect(read(s).blocked, isTrue);
      expect(read(s).intent, Intent.unknown);
    });
  }
  for (final s in [
    '0',
    '-50',
    '1.234',
    '0.00',
    '0k',
    '1.5.6',
    '1,00',
    '500 600',
    '2k 5k',
    '999999999999999',
    '-1 lakh',
    'NaN',
    'Infinity',
    'two five',
    '2/3',
    'five hundered six',
    '0.00001',
    '50-60',
    '1,2',
    'fiftyish',
  ]) {
    test('invalid $s', () => expect(read('I lent Ali $s').minor, isNull));
  }
  for (final word in [
    'diya',
    'dia',
    'diye',
    'diye hain',
    'diay',
    'dye',
    'دیے',
  ]) {
    test(
      'ambiguous $word',
      () => expect(read('Ahmed ko 5000 $word').intent, Intent.unknown),
    );
  }
  for (final word in ['udhar', 'udhaar', 'qarz', 'karz', 'قرض']) {
    test(
      'loan $word',
      () => expect(read('Ahmed ko 5000 $word diye').intent, Intent.lent),
    );
  }
  for (final word in ['liye', 'lia', 'liya', 'liay', 'لیے']) {
    test(
      'borrow $word',
      () => expect(read('Ali se 2 hazar $word').intent, Intent.borrowed),
    );
  }
  for (final word in ['wapas', 'wapis', 'wps', 'واپس']) {
    test('partial $word', () {
      final d = read('Ahmed ne 1500 $word kar diye');
      expect(d.intent, Intent.received);
      expect(d.person, 'Ahmed');
    });
  }
  for (final s in [
    'Ahmed ko paise diye',
    'Ahmed ne mujhe paise diye',
    'Ali gave me 500',
    'Ali 500',
    '500',
    'Ahmed ko 500 nahi 5000 diye',
    'I lent Ali',
    'I borrowed 50',
    'Ali ko 10 udhar diye Eid ke baad',
    'I lent 100 to Ali by 31 February',
  ]) {
    test('clarify $s', () => expect(read(s).question, isNotNull));
  }
  test(
    'correction',
    () => expect(read('Ahmed ko 500 nahi 5000 diye').minor, 500000),
  );
  test('item', () {
    final d = read('Ali ko laptop diya hai Monday ko wapis lena hai');
    expect(d.intent, Intent.itemLent);
    expect(d.person, 'Ali');
    expect(d.item, 'Laptop');
    expect(d.due, DateTime(2026, 12, 28));
  });
  test('split', () {
    final d = read(
      'Kal dinner par 4500 kharch hue Ahmed aur Bilal ke sath equally split krdo',
    );
    expect(d.intent, Intent.shared);
    expect(d.people, ['Ahmed', 'Bilal']);
    expect(d.category, 'Food');
    expect(d.date.day, 25);
    expect(d.minor! ~/ (d.people.length + 1), 150000);
  });
  test('two transactions', () {
    final drafts = engine.parse('Ahmed se 2 hazar liye aur Bilal ko 500 diye');
    expect(drafts.map((d) => d.person), ['Ahmed', 'Bilal']);
    expect(drafts.map((d) => d.minor), [200000, 50000]);
    expect(drafts.last.intent, Intent.unknown);
  });
  test(
    'duplicate',
    () => expect(
      engine.parse('I lent Ali 500 and I lent Ali 500').last.duplicate,
      isTrue,
    ),
  );
  test('paise', () => expect(amountOf('10.09'), 1009));
  test('clock', () => expect(read('I lent Ali 50 at 2:30 pm').date.hour, 14));
}
