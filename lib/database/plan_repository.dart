import 'package:cloud_firestore/cloud_firestore.dart';

import '../services/ledger.dart';
import '../services/plans.dart';
import 'ledger_repository.dart';

class PlanRepository {
  PlanRepository(this.ledger);
  final LedgerRepository ledger;
  DocumentReference<Map<String, dynamic>> get owner =>
      ledger.db.userRef(ledger.uid);
  CollectionReference<Map<String, dynamic>> get plans =>
      owner.collection('plans');
  Future<List<Plan>> list() async {
    ledger.check();
    final docs = (await plans.get()).docs;
    ledger.check();
    return docs.map((d) => Plan.read(d.id, d.data())).toList();
  }

  Future<void> save(Plan? previous, Map<String, String>? fields) async {
    ledger.check();
    final ref = plans.doc(previous?.id);
    await ref.firestore.runTransaction((tx) async {
      ledger.check();
      final old = (await tx.get(ref)).data();
      if (old?['version'] != previous?.version) {
        throw StateError('Refresh plans.');
      }
      if (fields == null) {
        tx.delete(ref);
        return;
      }
      final inputDate = fields['Date'];
      final same =
          previous != null &&
          previous.bill &&
          inputDate == dayLabel(previous.due) &&
          previous.period.name == fields['Period'];
      final next = Plan(
        ref.id,
        fields['Category']!,
        fields['Currency']!.toUpperCase(),
        parseMinor(fields['Amount']!)!,
        Period.values.byName(fields['Period']!),
        threshold: int.parse(fields['Alert %'] ?? '80'),
        anchor: same
            ? previous.anchor
            : inputDate == null
            ? null
            : strictDay(inputDate),
        index: same ? previous.index : 0,
        version: (previous?.version ?? 0) + 1,
      );
      tx.set(ref, next.toMap());
    });
  }

  // Commit the expense and advance the schedule as a single operation.
  Future<void> resolve(Plan bill, Map<String, String>? reviewed) async {
    ledger.check();
    final ref = plans.doc(bill.id);
    final record = owner.collection('activities').doc(bill.occurrenceId);
    await ref.firestore.runTransaction((tx) async {
      ledger.check();
      final current = (await tx.get(ref)).data();
      if (current == null || current['version'] != bill.version) {
        throw StateError('Bill changed. Refresh first.');
      }
      if (reviewed != null) {
        if (!bill.dueBy(DateTime.now()) ||
            Plan.validate(reviewed, single: true) != null) {
          throw StateError('Check bill details.');
        }
        if ((await tx.get(record)).exists) {
          throw StateError('Bill already recorded.');
        }
        final amount = parseMinor(reviewed['Amount']!)!;
        tx.set(record, {
          'activityId': record.id,
          'type': 'personal_expense',
          'title': reviewed['Category'],
          'subtitle': 'Recurring bill',
          'amountMinor': amount,
          'amount': amount / 100,
          'currency': reviewed['Currency']!.toUpperCase(),
          'spentAt': strictDay(reviewed['Date']!),
          'createdAt': FieldValue.serverTimestamp(),
          'status': 'Paid',
        });
      }
      tx.update(ref, {'index': bill.index + 1, 'version': bill.version + 1});
    });
  }
}
