import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/controllers/smart_entry_controller.dart';
import 'package:hisabmateapp/models/smart_transaction_draft.dart';
import 'package:hisabmateapp/models/debt_model.dart';
import 'package:hisabmateapp/services/smart_entry/assistant_api.dart';
import 'package:hisabmateapp/services/smart_entry/financial_context.dart';
import 'package:hisabmateapp/services/smart_entry/smart_entry_engine.dart';

Map<String, dynamic> event(String source) => {
  'source': source,
  'intent': 'lent',
  'status': 'completed',
  'amount': '500',
  'person': 'Ahmed',
  'date': '',
  'category': 'Other',
  'relatedTo': -1,
  'ambiguity': '',
  'explanation': 'A transfer to Ahmed.',
};
Map<String, dynamic> reply(String source) => {
  'transactions': [event(source)],
  'requires_confirmation': true,
};

class FakeApi implements AssistantApi {
  int calls = 0;
  bool offline = false;
  bool invalid = false;
  bool voiceReady = true;
  int availabilityChecks = 0;
  Completer<Map<String, dynamic>>? delayed;
  String transcript = '';
  @override
  Future<bool> voiceAvailable() async {
    availabilityChecks++;
    return voiceReady;
  }

  @override
  Future<Map<String, dynamic>> understand(String text) async {
    calls++;
    if (offline) {
      throw TimeoutException('offline');
    }
    if (invalid) {
      return {'action': 'save'};
    }
    return delayed?.future ?? Future.value(reply(text));
  }

  @override
  Future<String> transcribe(Uint8List pcm, String language) async {
    if (offline) {
      throw TimeoutException('offline');
    }
    return transcript;
  }

  @override
  void cancel() {}
}

class CountingEngine extends SmartEntryEngine {
  int calls = 0;
  @override
  List<SmartDraft> parse(String raw, {String currency = 'PKR'}) {
    calls++;
    return super.parse(raw, currency: currency);
  }
}

void main() {
  final engine = SmartEntryEngine(clock: () => DateTime(2026, 12, 26, 12));
  late FakeApi api;
  late SmartEntryController c;
  const ambiguous = 'Ahmed ko 500 rupay diye thay.';
  setUp(() {
    api = FakeApi();
    c = SmartEntryController('PKR', api: api, engine: engine);
  });
  test('multilingual questions and mixed instructions stay local', () async {
    for (final text in [
      'Ali ne kitne paisay dene hain',
      'علی نے کتنے پیسے دینے ہیں؟',
      'list payables',
      'Show borrowed items',
      'My groups',
      'Due next 7 days',
      'what about Ali',
      'Pending sync',
      'Ali ko kitne diye',
      'I lent Ali 500 and how much do I owe',
      'show my income',
      'balance',
    ]) {
      await c.reviewInput(text, online: true);
      expect(c.answer, isNotNull, reason: text);
      expect(c.reviews, isEmpty);
      expect(api.calls, 0);
    }
  });
  test('typing does no interpretation and online refinement reuses the local draft', () async {
    final counter = CountingEngine();
    final sheet = SmartEntryController('PKR', engine: counter, api: api);
    addTearDown(sheet.onClose);
    for (var i = 0; i < ambiguous.length; i++) {
      sheet.inputChanged();
    }
    expect(counter.calls, 0);
    await sheet.reviewInput(ambiguous, online: true);
    expect(counter.calls, 1);
    expect(sheet.preview.single.suggestion, Intent.lent);
    sheet.inputChanged();
    expect(sheet.reviews, isEmpty);
    await sheet.reviewInput(ambiguous, online: true);
    expect(counter.calls, 2);
    expect(api.calls, 1);
  });

  test('answers are reused until records, alias or queue change', () async {
    c.debtsLoaded = true;
    c.debts = const [
      DebtModel(
        direction: 'lent',
        personName: 'Ali',
        title: 'Loan',
        totalAmount: 1,
      ),
    ];
    await c.reviewInput('How much does Ali owe me?', online: false);
    final first = c.answer!;
    expect(c.answer, same(first));
    expect(first.lines.first, 'Receivable • PKR 1.00');
    c.pendingLoaded = true;
    expect(c.answer!.lines.length, lessThan(first.lines.length));
    c.memory.aliases['ali'] = 'Someone else';
    expect(c.answer!.lines.first, contains('No matching'));
    c.memory.aliases.clear();
    c.debts = [];
    expect(c.answer!.lines.first, contains('No matching'));
    c.debtsLoaded = false;
    expect(c.answer!.lines.first, contains('loading'));
    c.inputChanged();
    expect(c.answer, isNull);
  });

  test('chunked assistant responses stop at the size limit', () async {
    var consumed = 0;
    Stream<List<int>> chunks() async* {
      for (var i = 0; i < 20; i++) {
        consumed++;
        yield Uint8List(16000);
      }
    }

    await expectLater(
      readAssistantResponse(http.StreamedResponse(chunks(), 200)),
      throwsFormatException,
    );
    expect(consumed, 3);
    expect(
      await readAssistantResponse(
        http.StreamedResponse(
          Stream.fromIterable([
            [123],
            [125],
          ]),
          200,
        ),
      ),
      isEmpty,
    );
  });

  test('read-only answers and follow-ups never call transaction AI', () async {
    c.debtsLoaded = true;
    c.pendingLoaded = true;
    c.debts = const [
      DebtModel(
        direction: 'lent',
        personName: 'Ahmed',
        title: 'Loan',
        totalAmount: 500,
        paidAmount: 100,
      ),
      DebtModel(
        direction: 'lent',
        personName: 'Ali',
        title: 'Loan',
        totalAmount: 100,
        currency: 'USD',
      ),
    ];
    await c.reviewInput('Who owes me?', online: true);
    expect(c.answer!.lines, contains('Receivable • PKR 400.00'));
    expect(c.answer!.lines, contains('Receivable • USD 100.00'));
    expect(c.reviews, isEmpty);
    c.parse('what about Ahmed');
    await c.reviewInput('What about Ahmed?', online: true);
    expect(c.answer!.lines, contains('Receivable • PKR 400.00'));
    expect(c.answer!.lines.join(' '), isNot(contains('USD')));
    expect(c.reviews, isEmpty);
    await c.reviewInput('How much did I spend last month?', online: true);
    expect(c.answer!.title, 'Try a supported question');
    expect(c.reviews, isEmpty);
    expect(api.calls, 0);
    await c.reviewInput('I lent Ahmed 500', online: false);
    expect(c.answer, isNull);
    expect(c.reviews.single.d.intent, Intent.lent);
  });
  test(
    'cloud voice preflight selects local mode when Groq is unavailable',
    () async {
      api.voiceReady = false;
      expect(await c.cloudVoiceAvailable(), isFalse);
      expect(api.availabilityChecks, 1);
    },
  );
  for (final e in {
    'علی سے ۵۰۰ ادھار لیے': Intent.borrowed,
    'I lent Ahmed 500': Intent.lent,
    'Ahmed ko ۵۰۰ udhaar diye': Intent.lent,
    'Ahmed ne kal baqi 1000 bhi wapis kar diye.': Intent.received,
    'احمد نے کل باقی ۱۰۰۰ واپس کر دیے': Intent.received,
    'I spent 30 on lunch': Intent.expense,
  }.entries) {
    test('transcript ${e.key}', () async {
      api.transcript = e.key;
      final bytes = Uint8List.fromList([1, 2, 3]);
      final text = await c.transcribe(bytes, 'auto');
      expect(bytes, [0, 0, 0]);
      expect(c.original, e.key);
      await c.reviewInput(text!, online: true);
      final d = c.reviews.single.d;
      expect(d.blocked, isFalse);
      expect(d.intent, e.value);
      expect(api.calls, 0);
      if (e.value == Intent.received) {
        expect(d.date.day, 25);
        expect(d.minor, 100000);
      }
      c.parse('edited');
      expect(c.original, e.key);
    });
  }
  for (final s in [
    'Aaj Ali se 2000 lene thay lekin usne nahi diye.',
    'I will spend 20',
    'میں نے پیسے نہیں دیے',
    'Kal 500 dena hai',
    'I have to pay 400',
    'Ahmed ko 500 dene thay lekin nahi diye',
    'I did not spend 400 on petrol',
    'tomorrow I will pay Ali',
  ]) {
    test('blocked before network $s', () async {
      await c.reviewInput(s, online: true);
      expect(api.calls, 0);
      expect(c.reviews.single.d.blocked, isTrue);
    });
  }
  test(
    'ambiguous purpose remains a question even if model asserts a loan',
    () async {
      await c.reviewInput(ambiguous, online: false);
      expect(api.calls, 0);
      await c.reviewInput(ambiguous, online: true);
      expect(c.preview.single.suggestion, Intent.lent);
      expect(c.preview.single.intent, Intent.unknown);
      expect(c.reviews.single.validate([], []), isNotNull);
      await c.reviewInput(ambiguous, online: true);
      expect(api.calls, 1);
    },
  );
  test('correction replaces only matching unsaved draft', () {
    c.parse(ambiguous, review: true);
    c.parse('Nahi, 500 nahi 5000 diye thay.', review: true);
    final d = c.reviews.single.d;
    expect(d.minor, 500000);
    expect(d.person, 'Ahmed');
    expect(d.intent, Intent.unknown);
    c.memory.remember([d], saved: true);
    c.parse('5000 nahi 50 diye', review: true);
    expect(c.preview.single.blocked, isTrue);
  });
  test('previous person and explicit nickname', () {
    c.memory.aliases['ahmed'] = 'Ahmed Khan';
    c.parse('I lent Ahmed 500', review: true);
    expect(c.preview.single.person, 'Ahmed Khan');
    c.parse('He repaid 100', review: true);
    expect(c.preview.single.person, 'Ahmed Khan');
    expect(c.preview.single.intent, Intent.received);
  });
  test('related events need direction and separate confirmation', () {
    c.parse(
      'Ahmed ne 5000 diye, us mein se 2000 wapis kar diye.',
      review: true,
    );
    expect(c.reviews, hasLength(2));
    expect(c.preview.last.relatedTo, 0);
    expect(c.preview.last.person, 'Ahmed');
    expect(c.preview.last.minor, 200000);
    expect(c.preview.last.intent, Intent.unknown);
  });
  for (final s in [
    'Kal 300 petrol pe aur 500 khanay pe kharch kiye.',
    'Yesterday I spent 300 on petrol and 500 on food',
    'کل ۳۰۰ petrol اور ۵۰۰ کھانے پر خرچ کیے',
  ]) {
    test('independent expenses $s', () {
      c.parse(s, review: true);
      expect(c.preview.map((d) => d.category), ['Transport', 'Food']);
      expect(c.preview.map((d) => d.minor), [30000, 50000]);
      for (final r in c.reviews) {
        expect(r.d.date.day, 25);
        expect(r.d.personal, isTrue);
        expect(r.validate([], []), isNull);
      }
    });
  }
  test('unclear date or amount', () {
    c.parse('I lent Ahmed 300 or 500');
    expect(c.preview.single.minor, isNull);
    c.parse('I lent Ahmed 300 last week');
    expect(c.preview.single.unresolved, isTrue);
    c.parse('I lent Ahmed 300 Eid ke baad');
    expect(c.preview.single.unresolved, isTrue);
  });
  test('failed transcription clears bytes and leaves text untouched', () async {
    api.offline = true;
    final bytes = Uint8List.fromList([9, 9]);
    expect(await c.transcribe(bytes, 'ur'), isNull);
    expect(bytes, [0, 0]);
    expect(c.notice, isNotNull);
  });
  for (final invalid in [true, false]) {
    test(
      'fallback and retry after ${invalid ? 'bad JSON' : 'timeout'}',
      () async {
        api.offline = !invalid;
        api.invalid = invalid;
        await c.reviewInput(ambiguous, online: true);
        expect(c.retryable, isTrue);
        expect(c.preview.single.person, 'Ahmed');
        api.offline = false;
        api.invalid = false;
        await c.reviewInput(ambiguous, online: true);
        expect(c.retryable, isFalse);
        expect(api.calls, 2);
      },
    );
  }
  test('cancel discards stale interpretation', () async {
    api.delayed = Completer();
    final waiting = c.reviewInput(ambiguous, online: true);
    c.cancelRequest();
    api.delayed!.complete(reply(ambiguous));
    await waiting;
    expect(c.reviews, isEmpty);
    expect(c.processing, isFalse);
  });
  for (final change in [
    {'amount': '50000'},
    {'intent': 'delete'},
    {'person': 'Ali'},
    {'relatedTo': 0},
    {'status': 'paid'},
    {'execute': true},
    {'source': 'Ahmed'},
  ]) {
    test('malformed or fabricated evidence $change', () {
      final data = reply(ambiguous);
      data['transactions'][0].addAll(change);
      expect(
        () => FinancialContext().merge(
          ambiguous,
          data,
          engine.parse(ambiguous),
          engine,
          'PKR',
        ),
        throwsA(anything),
      );
    });
  }
}
