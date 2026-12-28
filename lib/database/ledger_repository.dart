import 'package:cloud_firestore/cloud_firestore.dart';

import '../services/ledger.dart';
import '../services/money.dart';
import 'firestore_database.dart';
import 'local_database.dart';

class LedgerRepository {
  LedgerRepository(this.db) : uid = db.requiredUid;
  final FirestoreDatabase db;
  final String uid;
  void check() {
    if (db.requiredUid != uid) throw StateError('Account changed.');
  }

  CollectionReference<Map<String, dynamic>> get _records =>
      db.userRef(uid).collection('activities');
  Spending _read(String id, Map<String, dynamic> data, {bool pending = false}) {
    final t = data['spentAt'];
    return Spending(
      id,
      data['title'] as String,
      data['currency'] as String,
      data['amountMinor'] as int? ?? moneyMinor(data['amount'] as num),
      t is Timestamp ? t.toDate() : DateTime.parse(t as String).toLocal(),
      pending: pending,
      revision: data['revision'] as int? ?? 0,
      merchant: data['merchant'] as String? ?? '',
    );
  }

  // A loan, group expense or retry counter update must not reset pagination.
  Stream<List<PendingWrite>> watchExpenses() => DatabaseHelper.instance
      .watchPending(uid)
      .map((rows) => rows.where((w) => w.entity == 'personal_expense').toList())
      .distinct(
        (a, b) =>
            a.length == b.length &&
            a.indexed.every((entry) {
              final (i, row) = entry;
              return row.id == b[i].id && row.failure == b[i].failure;
            }),
      );

  Stream<LedgerBatch> pages(Window w, {List<PendingWrite>? snapshot}) async* {
    check();
    final pending =
        snapshot ?? await DatabaseHelper.instance.getPendingWrites(uid: uid);
    check();
    yield LedgerBatch(
      [
        for (final row in pending)
          if (row.entity == 'personal_expense' && row.failure == null)
            _read(row.documentId, row.payload, pending: true),
      ],
      more: true,
      partial: pending.any(
        (w) => w.entity == 'personal_expense' && w.failure != null,
      ),
    );
    const size = 60;
    final query = _records
        .where('spentAt', isGreaterThanOrEqualTo: w.start, isLessThan: w.end)
        .orderBy('spentAt', descending: true)
        .limit(size);
    DocumentSnapshot? last;
    while (true) {
      check();
      final snapshot =
          await (last == null ? query : query.startAfterDocument(last)).get();
      check();
      final more = snapshot.docs.length == size;
      yield LedgerBatch(
        [
          for (final doc in snapshot.docs)
            if (doc.data()['type'] == 'personal_expense')
              _read(doc.id, doc.data()),
        ],
        partial:
            snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites,
        more: more,
      );
      if (!more) return;
      last = snapshot.docs.last;
    }
  }

  Future<void> change(Spending old, Spending? next) async {
    check();
    if (old.pending ||
        next != null &&
            (next.id != old.id || next.date.isAfter(DateTime.now()))) {
      throw StateError('Check expense before updating.');
    }
    final ref = _records.doc(old.id);
    await ref.firestore.runTransaction((tx) async {
      check();
      final data = (await tx.get(ref)).data();
      if (data == null ||
          data['type'] != 'personal_expense' ||
          (data['revision'] ?? 0) != old.revision) {
        throw StateError('Expense changed. Refresh first.');
      }
      if (next == null) {
        tx.delete(ref);
      } else {
        tx.update(ref, {
          'title': next.category,
          'amountMinor': next.minor,
          'amount': next.minor / 100,
          'currency': next.currency,
          'spentAt': next.date,
          'revision': old.revision + 1,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }
}
