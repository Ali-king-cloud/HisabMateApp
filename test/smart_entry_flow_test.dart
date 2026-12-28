import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:hisabmateapp/screens/smart_entry_screen.dart';
import 'package:hisabmateapp/screens/home_screen.dart';
import 'package:hisabmateapp/controllers/smart_entry_controller.dart';
import 'package:hisabmateapp/models/debt_model.dart';
import 'package:hisabmateapp/services/smart_entry/optional_hint.dart';
import 'package:hisabmateapp/services/smart_entry/speech_orchestrator.dart';

class TestController extends SmartEntryController {
  TestController({this.voiceReady = true}) : super('PKR');
  final bool voiceReady;
  @override
  void watchRecords() {
    // No Firebase listeners in the widget harness.
  }
  @override
  String get uid => 'test';
  @override
  Future<void> persist(Review r) async {
    writes++;
    await gate.future;
  }

  @override
  Future<bool> cloudVoiceAvailable() async => voiceReady;

  final gate = Completer<void>();
  int writes = 0;
}

class Provider implements IntentProvider {
  String response = '{"intent":"lent"}';
  int calls = 0;
  @override
  Future<String> suggest(List<String> actions) async {
    calls++;
    expect(actions, ['ko', 'diye']);
    return response;
  }
}

class TestSpeechOrchestrator extends SpeechOrchestrator {
  TestSpeechOrchestrator({this.connected = false});
  final bool connected;
  int deviceSpeechStarts = 0;
  bool usedOnline = false;
  @override
  Future<bool> networkConnected() async => connected;
  @override
  Stream<bool> get networkChanges => const Stream<bool>.empty();
  @override
  Future<void> startDeviceSpeech(
    ValueChanged<String> onTranscript, {
    bool allowOnline = false,
  }) async {
    usedOnline = allowOnline;
    deviceSpeechStarts++;
  }
}

class DelayedVoiceController extends TestController {
  final preflight = Completer<bool>();
  @override
  Future<bool> cloudVoiceAvailable() => preflight.future;
}

class FlappingSpeechOrchestrator extends TestSpeechOrchestrator {
  FlappingSpeechOrchestrator() : super(connected: true);
  final changes = StreamController<bool>.broadcast();
  @override
  Stream<bool> get networkChanges => changes.stream;
}

void main() {
  test('read-only contact choice and account reset', () async {
    final c = TestController()
      ..debtsLoaded = true
      ..debts = [
        for (final id in ['a', 'b'])
          DebtModel(
            personContact: id,
            direction: 'lent',
            personName: 'Ali',
            title: 'loan',
            totalAmount: id == 'a' ? 1 : 2,
          ),
      ];
    await c.reviewInput('How much does Ali owe me in rupees?', online: true);
    expect(c.answer!.choices, ['a', 'b']);
    c.chooseContact('b');
    await c.reviewInput('same person', online: true);
    expect(c.answer!.lines, contains('Receivable • PKR 2.00'));
    c.accountChanged('bob');
    expect(c.answer, isNull);
    expect(c.debts, isEmpty);
    expect(c.writes, 0);
  });
  final debt = DebtModel(
    debtId: 'a',
    personName: 'Ali',
    title: 'Test',
    direction: 'lent',
    totalAmount: 50.50,
    paidAmount: 20.5,
  );
  test('multiple loans require selection, reject excess', () {
    final c = TestController()..parse('Ali ne 31 wapis diye', review: true);
    final r = c.reviews.single;
    final debts = [debt, DebtModel.fromMap(debt.toMap(), id: 'b')];
    expect(matchingDebts(r.d, debts), hasLength(2));
    expect(r.validate(debts, []), contains('Select'));
    r.debtId = 'b';
    expect(r.validate(debts, []), contains('exceeds'));
    r.d.minor = 3000;
    expect(r.validate(debts, []), isNull);
    r.d.minor = 2999;
    expect(r.validate(debts, []), isNull);
  });
  for (final field in {
    'currency': 'USD',
    'status': 'paid',
    'personName': 'Other',
    'direction': 'borrowed',
    'remainingAmount': 0,
  }.entries) {
    test('no debt match for ${field.key}', () {
      final c = TestController()..parse('Ali ne 25 wapis diye', review: true);
      expect(
        matchingDebts(c.reviews.first.d, [
          DebtModel.fromMap({...debt.toMap(), field.key: field.value}, id: 'b'),
        ]),
        isEmpty,
      );
    });
  }
  test('double confirmation and reparsing cannot submit twice', () async {
    final c = TestController()..parse('I lent Ahmed 500', review: true);
    final r = c.reviews.single;
    final pending = c.confirm(r);
    await c.confirm(r);
    c.gate.complete();
    await pending;
    expect(r.saved, isTrue);
    c.parse('I lent Ahmed 500', review: true);
    await c.confirm(c.reviews.single);
    expect(c.writes, 1);
  });
  test('opt in, redaction and strict schema', () async {
    final d = (TestController()..parse('Ali ko 500 diye')).preview.single;
    final provider = Provider();
    expect(await optionalHint(d, provider, optedIn: false), isNull);
    expect(provider.calls, 0);
    expect((await optionalHint(d, provider, optedIn: true))?.name, 'lent');
    for (final invalid in [
      '{}',
      '{"intent":"lent","amount":5}',
      '{"intent":"bad"}',
      'null',
      'not JSON',
    ]) {
      provider.response = invalid;
      expect(await optionalHint(d, provider, optedIn: true), isNull);
    }
    expect(d.intent.name, 'unknown');
  });
  Future<TestController> render(WidgetTester tester, String text) async {
    tester.view.physicalSize = const mui.Size(350, 730);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = TestController();
    await tester.pumpWidget(
      GetMaterialApp(
        localizationsDelegates: const [
          mui.DefaultMaterialLocalizations.delegate,
        ],
        builder: (context, child) => mui.Theme(
          data: mui.ThemeData(primarySwatch: mui.Colors.green),
          child: mui.ScaffoldMessenger(child: child!),
        ),
        home: mui.Scaffold(
          body: SmartEntrySheet(
            controller: c,
            orchestrator: TestSpeechOrchestrator(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(mui.TextField).first, text);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(c.writes, 0);
    return c;
  }

  testWidgets('assistant defaults to a voice-first experience', (t) async {
    t.view.physicalSize = const mui.Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final c = TestController();
    await t.pumpWidget(
      GetMaterialApp(
        localizationsDelegates: const [
          mui.DefaultMaterialLocalizations.delegate,
        ],
        builder: (context, child) => mui.Theme(
          data: mui.ThemeData(primarySwatch: mui.Colors.green),
          child: mui.ScaffoldMessenger(child: child!),
        ),
        home: mui.Scaffold(
          body: SmartEntrySheet(
            controller: c,
            orchestrator: TestSpeechOrchestrator(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('AI Assistant'), findsOneWidget);
    expect(find.text('Tap to speak'), findsOneWidget);
    expect(find.textContaining('Try:'), findsOneWidget);
    expect(find.text('Or type instead'), findsOneWidget);
    expect(find.text('Prefer device'), findsNothing);
    expect(find.text('English'), findsNothing);
    expect(find.text('اردو'), findsNothing);
    expect(find.byType(mui.SwitchListTile), findsNothing);
  });
  testWidgets('uses device speech when Groq preflight is unavailable', (
    t,
  ) async {
    t.view.physicalSize = const mui.Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final controller = TestController(voiceReady: false);
    final orchestrator = TestSpeechOrchestrator(connected: true);
    await t.pumpWidget(
      GetMaterialApp(
        localizationsDelegates: const [
          mui.DefaultMaterialLocalizations.delegate,
        ],
        builder: (context, child) => mui.Theme(
          data: mui.ThemeData(primarySwatch: mui.Colors.green),
          child: mui.ScaffoldMessenger(child: child!),
        ),
        home: mui.Scaffold(
          body: SmartEntrySheet(
            controller: controller,
            orchestrator: orchestrator,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Using phone speech · Groq unavailable'), findsOneWidget);
    await t.tap(find.byIcon(mui.Icons.mic_rounded));
    await t.pumpAndSettle();
    expect(orchestrator.deviceSpeechStarts, 1);
    expect(orchestrator.usedOnline, isFalse);
    await t.tap(find.text('Use Android online speech'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(mui.Icons.mic_rounded));
    await t.pumpAndSettle();
    expect(orchestrator.usedOnline, isTrue);
  });
  testWidgets('stale cloud preflight cannot overwrite offline state', (
    t,
  ) async {
    final c = DelayedVoiceController();
    final orchestrator = FlappingSpeechOrchestrator();
    addTearDown(orchestrator.changes.close);
    await t.pumpWidget(
      GetMaterialApp(
        localizationsDelegates: const [
          mui.DefaultMaterialLocalizations.delegate,
        ],
        builder: (context, child) => mui.Theme(
          data: mui.ThemeData(primarySwatch: mui.Colors.green),
          child: mui.ScaffoldMessenger(child: child!),
        ),
        home: mui.Scaffold(
          body: SmartEntrySheet(controller: c, orchestrator: orchestrator),
        ),
      ),
    );
    await t.pump();
    orchestrator.changes.add(false);
    await t.pump();
    c.preflight.complete(true);
    await t.pumpAndSettle();
    expect(find.text('Offline · device speech if supported'), findsOneWidget);
    expect(find.text('Online · Groq voice ready'), findsNothing);
    await t.tap(find.byIcon(mui.Icons.mic_rounded));
    await t.pumpAndSettle();
    expect(orchestrator.deviceSpeechStarts, 1);
  });
  testWidgets(
    'Home keeps AI Assistant immediately above the existing add action',
    (t) async {
      await t.pumpWidget(
        const mui.MaterialApp(
          home: mui.Scaffold(
            floatingActionButton: HomeActions(currency: 'PKR'),
          ),
        ),
      );
      await t.pumpAndSettle();
      final buttons = find.byType(mui.FloatingActionButton);
      expect(buttons, findsNWidgets(2));
      final smart = t.getRect(buttons.first), add = t.getRect(buttons.last);
      expect(smart.right, add.right);
      expect(add.top - smart.bottom, 12);
      expect(find.text('AI Assistant'), findsOneWidget);
      expect(find.byIcon(mui.Icons.add), findsOneWidget);
    },
  );
  testWidgets('320px scaled read-only answer with loading and empty records', (
    t,
  ) async {
    t.view.physicalSize = const mui.Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final c = TestController();
    await t.pumpWidget(
      GetMaterialApp(
        localizationsDelegates: const [
          mui.DefaultMaterialLocalizations.delegate,
        ],
        builder: (context, child) => mui.Theme(
          data: mui.ThemeData(primarySwatch: mui.Colors.green),
          child: mui.ScaffoldMessenger(child: child!),
        ),
        home: mui.MediaQuery(
          data: const mui.MediaQueryData(
            size: mui.Size(320, 640),
            textScaler: mui.TextScaler.linear(1.35),
          ),
          child: mui.Scaffold(
            body: SmartEntrySheet(
              controller: c,
              orchestrator: TestSpeechOrchestrator(),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(mui.TextField).first, 'Who owes me?');
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Review'));
    await t.tap(find.text('Review'));
    await t.pumpAndSettle();
    expect(find.text('Money owed to you'), findsOneWidget);
    expect(c.answer!.lines.first, contains('unavailable'));
    c.debtsLoaded = true;
    c.refreshView();
    await t.pumpAndSettle();
    expect(c.answer!.lines.first, contains('No matching'));
    expect(c.writes, 0);
    expect(find.text('Confirm & Save'), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets('narrow review requires confirmation', (t) async {
    final c = await render(t, 'Ali se 2 hazar udhaar liye');
    final button = find.text('Confirm & Save');
    await t.ensureVisible(button);
    await t.tap(button);
    await t.pump();
    expect(c.writes, 1);
    c.gate.complete();
    await t.pumpAndSettle();
    expect(find.textContaining('Saved locally'), findsOneWidget);
  });
  testWidgets('unclear payment asks a question', (t) async {
    await render(t, 'Ahmed ko 500 diye');
    expect(find.text('What was this payment for?'), findsOneWidget);
    expect(
      t.widget<mui.FilledButton>(find.byType(mui.FilledButton)).onPressed,
      isNull,
    );
  });
  testWidgets('follow-up replaces the unsaved amount without submitting', (
    t,
  ) async {
    final c = await render(t, 'Ahmed ko 500 diye');
    final button = find.text('New entry or follow-up');
    await t.ensureVisible(button);
    await t.tap(button);
    await t.pumpAndSettle();
    await t.enterText(
      find.byType(mui.TextField).first,
      'Nahi, 500 nahi 5000 diye thay.',
    );
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Review'));
    await t.tap(find.text('Review'));
    await t.pumpAndSettle();
    expect(c.preview.single.minor, 500000);
    expect(c.preview.single.person, 'Ahmed');
    expect(c.writes, 0);
  });
  testWidgets('negation cannot be confirmed', (t) async {
    await render(t, 'علی نے پیسے نہیں دیے');
    expect(find.text('Confirm & Save'), findsNothing);
  });
}
