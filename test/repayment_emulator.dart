// Run with flutter test --no-pub --platform chrome test/repayment_emulator.dart
// Only uses the local Firestore emulator. No production Firebase options.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore_web/cloud_firestore_web.dart';
import 'package:firebase_core_web/firebase_core_web.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/database/firestore_database.dart';
import 'package:hisabmateapp/database/local_database.dart';

import 'package:hisabmateapp/database/ledger_repository.dart';
import 'package:hisabmateapp/database/plan_repository.dart';
import 'package:hisabmateapp/services/ledger.dart';

class _TestAccount extends FirestoreDatabase {
  _TestAccount(FirebaseFirestore store, this.requiredUid)
    : super(firestore: store);
  @override
  final String requiredUid;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FirebaseFirestore store;
  setUpAll(() async {
    FirebaseCoreWeb.registerWith(webPluginRegistrar);
    FirebaseFirestoreWeb.registerWith(webPluginRegistrar);
    final app = await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'demo-only',
        appId: '1:123:web:abc',
        messagingSenderId: '123',
        projectId: 'demo-hisabmate',
      ),
    );
    store = FirebaseFirestore.instanceFor(app: app);
    store.useFirestoreEmulator('127.0.0.1', 8188);
  });
  test('bill confirmation races and stale expense edits', () async {
    final user = store.collection('users').doc();
    final account = _TestAccount(store, user.id);
    final ledger = LedgerRepository(account);
    final plans = PlanRepository(ledger);
    await plans.save(null, {
      'Category': 'Bills',
      'Currency': 'PKR',
      'Amount': '10.25',
      'Period': 'month',
      'Date': '2024-01-31',
    });
    final bill = (await plans.list()).single;
    Future<bool> confirm() async {
      try {
        await plans.resolve(bill, bill.fields(single: true));
        return true;
      } catch (e) {
        if (!e.toString().contains('changed')) rethrow;
        return false;
      }
    }

    expect(
      (await Future.wait([confirm(), confirm()])).where((ok) => ok),
      hasLength(1),
    );
    expect((await plans.list()).single.due, DateTime(2024, 2, 29));
    final record = (await user.collection('activities').get()).docs.single;
    expect(record.id, bill.occurrenceId);
    final old = Spending(record.id, 'Bills', 'PKR', 1025, bill.due);
    final edited = Spending(
      record.id,
      'Bills',
      'PKR',
      1026,
      bill.due,
      revision: 1,
    );
    await ledger.change(old, edited);
    await expectLater(ledger.change(old, null), throwsA(anything));
    expect((await record.reference.get()).data()!['amountMinor'], 1026);
    await ledger.change(edited, null);
    expect((await record.reference.get()).exists, isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));
  test(
    'concurrent payments cannot exceed balance and retries are idempotent',
    () async {
      final db = FirestoreDatabase(firestore: store);
      final user = store.collection('users').doc();
      final ref = user.collection('debts').doc('loan');
      const terms = {
        'direction': 'lent',
        'currency': 'PKR',
        'personName': 'Test',
      };
      await ref.set({
        ...terms,
        'totalAmount': 10,
        'paidAmount': 0,
        'remainingAmount': 10,
      });
      Future<void> pay(String id, num amount) => db.recordRepayment(
        debtId: 'loan',
        amount: amount,
        paymentMethod: 'cash',
        queued: PendingWrite(
          id: id,
          uid: user.id,
          entity: 'repayment',
          documentId: id,
          payload: terms,
          createdAt: DateTime.now(),
        ),
      );
      await Future.wait([pay('first', 2), pay('first', 2)]);
      expect((await ref.get()).data()!['paidAmountMinor'], 200);
      Future<bool> tryPay(String id) async {
        try {
          await pay(id, 6);
          return true;
        } catch (e) {
          if (!e.toString().contains('balance')) rethrow;
          return false;
        }
      }

      final results = await Future.wait([tryPay('second'), tryPay('third')]);
      expect(results.where((ok) => ok), hasLength(1));
      expect((await ref.get()).data()!['remainingAmountMinor'], 200);
      expect((await ref.collection('repayments').get()).docs, hasLength(2));
      expect((await user.collection('activities').get()).docs, hasLength(2));
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
