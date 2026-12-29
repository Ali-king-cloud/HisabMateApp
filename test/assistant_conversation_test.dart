import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/controllers/smart_entry_controller.dart';
import 'package:hisabmateapp/main.dart';
import 'package:hisabmateapp/models/smart_transaction_draft.dart';
import 'package:hisabmateapp/services/ledger.dart';
import 'package:hisabmateapp/services/plans.dart';
import 'package:hisabmateapp/services/smart_entry/finance_query.dart';
import 'package:hisabmateapp/services/smart_entry/financial_context.dart';
import 'package:hisabmateapp/services/smart_entry/finance_reports.dart';
import 'package:hisabmateapp/services/smart_entry/smart_entry_engine.dart';
import 'package:hisabmateapp/services/smart_entry/speech_service.dart';

void main() {
  final engine = SmartEntryEngine();
  SmartDraft parse(String text) => engine.parse(text).single;

  test('AI cannot convert a pen count to money or change its direction', () {
    const source = 'Maine Ahmed se ek pen liya';
    for (final intent in ['unknown', 'itemBorrowed', 'itemLent']) {
      final draft = FinancialContext()
          .merge(
            source,
            {
              'requires_confirmation': true,
              'transactions': [
                {
                  'source': source,
                  'person': 'Ahmed',
                  'amount': 'ek',
                  'date': '',
                  'intent': intent,
                  'status': 'completed',
                  'category': 'Other',
                  'relatedTo': -1,
                  'ambiguity': 'Price unspecified',
                  'explanation': 'An item transfer.',
                },
              ],
            },
            [parse(source)],
            engine,
            'PKR',
          )
          .single;
      expect(draft.minor, isNull);
      expect(draft.quantity, 1);
      expect(
        draft.intent,
        intent == 'itemLent' ? Intent.unknown : Intent.itemBorrowed,
      );
    }
  });

  for (final prompt in [
    'Maine Ali se sau rupay liye',
    'Main ne Ali se 100 rupees liye.',
    'Mene Ali se aik sau rupay liay',
    'मैंने अली से सौ रुपये लिए।',
    'میں نے علی سے سو روپے لیے',
    'मैंने अली से १०० रुपये लिए',
  ]) {
    test(prompt, () {
      final d = parse(prompt);
      expect(d.intent, Intent.borrowed);
      expect(d.person, prompt.contains('علی') ? 'علی' : 'Ali');
      expect(d.minor, 10000);
      expect(d.currency, 'PKR');
      expect(d.question, isNull);
    });
  }
  for (final prompt in [
    'Maine Ahmed se ek pen liya',
    'मैंने उससे, अहमद से एक पेन लिया।',
    'میں نے احمد سے ایک پین لیا',
    'I borrowed one pen from Ahmed',
  ]) {
    test(prompt, () {
      final d = parse(prompt);
      expect(d.intent, Intent.itemBorrowed);
      expect(d.person, prompt.contains('احمد') ? 'احمد' : 'Ahmed');
      expect(d.item, 'Pen');
      expect(d.quantity, 1);
      expect(d.minor, isNull);
      expect(d.question, isNull);
    });
  }
  test('item counts persist in duplicate checks and never act as money', () {
    final d = parse('Maine Ahmed ko do pens diye');
    expect(d.intent, Intent.itemLent);
    expect(d.quantity, 2);
    final review = Review(d);
    final key = review.fingerprint('user');
    d.quantity = 3;
    expect(review.fingerprint('user'), isNot(key));
    expect(parse('Ahmed se 1.5 pen liya').question, isNotNull);
    expect(parse('Ahmed se 2 pens 100 rupay liye').question, isNotNull);
  });
  test('speaker and counterparty reverse, third-party and uncertain statements need review', () {
    expect(parse('Ali ne mujh se sau rupay liye').intent, Intent.lent);
    expect(parse('Ali ne Ahmed se sau rupay liye').intent, Intent.unknown);
    expect(parse('मैंने अली से सौ रुपये नहीं लिए').blocked, isTrue);
    expect(parse('Ali ne 100 liye').question, isNotNull);
    expect(parse('Ali se 100 wapas liye').intent, Intent.received);
  });
  test('voice split retains participants, currency and amount', () {
    final d = parse(
      'Maine dinner par 900 rupay kharch kiye Ali aur Ahmed ke saath split kar do',
    );
    expect(d.intent, Intent.shared);
    expect(d.people, ['Ali', 'Ahmed']);
    expect(d.minor, 90000);
    expect(d.category, 'Food');
  });
  test(
    'direction, amount and person can be clarified without writing',
    () async {
      final c = SmartEntryController('PKR');
      addTearDown(c.onClose);
      Future<void> say(String s) => c.reviewInput(s, online: false);
      await say('Ali ko sau rupay diye');
      expect(c.reviews.single.d.question, isNotNull);
      await say('udhaar diye');
      expect(c.reviews.single.d.intent, Intent.lent);
      expect(c.reviews.single.d.minor, 10000);
      await say('I borrowed from Bilal');
      await say('sau rupay');
      expect(c.reviews.single.d.person, 'Bilal');
      expect(c.reviews.single.d.minor, 10000);
      await say('I borrowed 500');
      await say('Ahmed');
      expect(c.reviews.single.d.person, 'Ahmed');
      expect(c.reviews.single.d.minor, 50000);
      expect(c.reviews.single.saved, isFalse);
    },
  );
  test('device locale respects choices with incomplete Android lists', () {
    expect(recognitionLocale('ur', ['en-US', 'ur_IN', 'ur_PK']), 'ur_PK');
    expect(recognitionLocale('hi', []), 'hi-IN');
    expect(recognitionLocale('en', ['ur_PK', 'en_GB']), 'en_GB');
  });
  test('local spending report uses calendar boundaries, queue and separate currencies', () {
    final now = DateTime(2027, 1, 4);
    final q = FinanceQuery.parse('How much did I spend last month?')!;
    final w = q.window(now);
    expect(w.start, DateTime(2026, 12));
    expect(w.end, DateTime(2027));
    final ledger = Ledger()
      ..append(
        LedgerBatch([
          Spending('1', 'Food', 'PKR', 15050, w.start, pending: true),
          Spending('1', 'Food', 'PKR', 15050, w.start),
          Spending('2', 'Food', 'USD', 350, w.start),
          Spending('3', 'Bills', 'USD', 200, w.end),
        ], partial: true),
        w,
      );
    final lines = spendingAnswer(ledger, w).lines.join(' ');
    expect(lines, contains('Partial results'));
    expect(lines, contains('queued'));
    expect(lines, contains('PKR 150.50'));
    expect(lines, contains('USD 3.50'));
    expect(lines, isNot(contains('Bills')));
    expect(
      FinanceQuery.parse('Is mahine maine kitna kharch kiya?')!.kind,
      FinanceQuestionKind.spending,
    );
    expect(
      FinanceQuery.parse('Database schema')!.kind,
      FinanceQuestionKind.schema,
    );
    expect(FinanceQuery.parse('My budgets')!.kind, FinanceQuestionKind.budgets);
    expect(FinanceQuery.parse('Mere bills')!.kind, FinanceQuestionKind.bills);
    final plans = [
      Plan('a', 'Rent', 'PKR', 10000, Period.month, anchor: w.start),
      Plan('b', 'Food', 'USD', 500, Period.week),
    ];
    expect(planAnswer(plans, bills: true).lines.single, contains('Rent'));
    expect(planAnswer(plans, bills: false).lines.single, contains('Food'));
  });
  testWidgets(
    'startup failure renders a retry that runs initialization again',
    (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        AppStartup(
          initialize: () async {
            attempts++;
            throw StateError('Simulated startup failure');
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.text('Retry'), findsOneWidget);
    },
  );
}
