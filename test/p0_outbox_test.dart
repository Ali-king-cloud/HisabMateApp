import 'dart:io';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hisabmateapp/database/outbox_worker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:hisabmateapp/database/local_database.dart';

void main() {
  test('receipts survive reopen and acknowledged retry; override permits distinct operation', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('p0-outbox-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = DatabaseHelper.instance;
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    Future<void> enqueue(WriteIdentity identity, {String uid = 'alice'}) =>
        db.enqueueWrite(
          id: 'expense_${identity.id}',
          uid: uid,
          entity: 'personal_expense',
          documentId: identity.id,
          payload: {'amountMinor': 100},
          identity: identity,
        );
    final one = WriteIdentity('same transaction');
    await enqueue(one);
    await db.close();
    await enqueue(one);
    expect(await db.getPendingWrites(uid: 'alice'), hasLength(1));
    await db.removePendingWrite('expense_${one.id}');
    await db.close();
    await enqueue(one);
    expect(await db.getPendingWrites(uid: 'alice'), isEmpty);
    final two = WriteIdentity('same transaction');
    await expectLater(enqueue(two), throwsA(isA<PossibleDuplicate>()));
    await enqueue(WriteIdentity('same transaction'), uid: 'bob');
    two.allowDuplicate = true;
    await enqueue(two);
    expect(await db.getPendingWrites(uid: 'alice'), hasLength(1));
    final next = DateTime.now().toUtc().add(const Duration(minutes: 2));
    await db.recordPendingWriteFailure(
      'expense_${two.id}',
      'retry: unavailable',
      nextAttemptAt: next,
    );
    final retry = (await db.getPendingWrites(uid: 'alice')).single;
    expect(retry.attempts, 1);
    expect(retry.nextAttemptAt, next);
    await db.recordPendingWriteFailure(
      'expense_${two.id}',
      'review: permission-denied',
    );
    expect(
      (await db.getPendingWrites(uid: 'alice')).single.failure,
      'review: permission-denied',
    );
  });

  test('single flight; permanent failure does not block unrelated write or its retry', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('p0-sync-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = DatabaseHelper.instance;
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    Future<void> enqueue(
      String id,
      String entity,
      Map<String, dynamic> payload,
    ) => db.enqueueWrite(
      id: id,
      uid: 'alice',
      entity: entity,
      documentId: id,
      payload: payload,
    );
    await enqueue('bad', 'debt', {});
    await enqueue('dependent', 'repayment', {'debtId': 'bad'});
    await enqueue('transient', 'personal_expense', {});
    await enqueue('good', 'personal_expense', {});
    final worker = OutboxWorker(), gate = Completer<void>();
    final seen = <String>[];
    Future<void> drain() => worker.drain(
      uid: 'alice',
      helper: db,
      isOwner: () => true,
      apply: (w) async {
        seen.add(w.id);
        if (w.id == 'bad') {
          await gate.future;
          throw StateError('bad');
        }
        if (w.id == 'transient') {
          throw FirebaseException(plugin: 'test', code: 'unavailable');
        }
      },
    );
    final first = worker.run('alice', drain);
    final second = worker.run('alice', drain);
    expect(identical(first, second), isTrue);
    gate.complete();
    await first;
    expect(seen, ['bad', 'transient', 'good']);
    final left = await db.getPendingWrites(uid: 'alice');
    expect(
      left.map((w) => w.id),
      containsAll(['bad', 'dependent', 'transient']),
    );
    expect(left.firstWhere((w) => w.id == 'bad').failure, isNotNull);
    expect(
      left.firstWhere((w) => w.id == 'transient').nextAttemptAt,
      isNotNull,
    );
    seen.clear();
    await worker.run('alice', drain);
    expect(seen, isEmpty);
  });

  test('retry after restart, owner guard and dependent discard', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('queue-owner-');
    await databaseFactory.setDatabasesPath(dir.path);
    final db = DatabaseHelper.instance;
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    for (final kind in ['debt', 'repayment']) {
      await db.enqueueWrite(
        id: kind,
        uid: 'a',
        entity: kind,
        documentId: kind,
        payload: {'debtId': 'debt'},
      );
    }
    await db.recordPendingWriteFailure(
      'debt',
      'retry: offline',
      nextAttemptAt: DateTime(2099),
    );
    await db.close();
    final debt = (await db.getPendingWrites(uid: 'a')).first;
    await expectLater(db.discard(debt, uid: 'b'), throwsStateError);
    await expectLater(db.discard(debt, uid: 'a'), throwsStateError);
    await db.retryPendingWrite('debt', uid: 'b');
    expect(
      (await db.getPendingWrites(uid: 'a')).first.nextAttemptAt,
      isNotNull,
    );
    await db.retryPendingWrite('debt', uid: 'a');
    final seen = <String>[];
    await OutboxWorker().drain(
      uid: 'a',
      helper: db,
      isOwner: () => true,
      apply: (w) async {
        seen.add(w.id);
      },
    );
    expect(seen, ['debt', 'repayment']);
  });
  test('v3 to v4 migration preserves legacy pending writes', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('p0-upgrade-');
    await databaseFactory.setDatabasesPath(dir.path);
    final old = await openDatabase(
      '${dir.path}/hisabmate.db',
      version: 3,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE pending_writes (id TEXT PRIMARY KEY, uid TEXT NOT NULL, entity TEXT NOT NULL, document_id TEXT NOT NULL, payload TEXT NOT NULL, created_at TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT)',
        );
      },
    );
    await old.insert('pending_writes', {
      'id': 'legacy',
      'uid': 'alice',
      'entity': 'personal_expense',
      'document_id': 'legacy',
      'payload': '{"amountMinor":101}',
      'created_at': '2026-01-01T00:00:00Z',
    });
    await old.close();
    final helper = DatabaseHelper.instance;
    addTearDown(() async {
      await helper.close();
      await dir.delete(recursive: true);
    });
    final row = (await helper.getPendingWrites(uid: 'alice')).single;
    expect(row.id, 'legacy');
    expect(row.payload['amountMinor'], 101);
    expect(row.nextAttemptAt, isNull);
    final identity = WriteIdentity('new');
    await helper.enqueueWrite(
      id: 'new',
      uid: 'alice',
      entity: 'personal_expense',
      documentId: identity.id,
      payload: {},
      identity: identity,
    );
    expect(await helper.getPendingWrites(uid: 'alice'), hasLength(2));
  });
}
