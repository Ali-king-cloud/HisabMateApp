import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:hisabmateapp/database/local_database.dart';

void main() {
  test('outbox isolates users, serializes repayment reservations and persists conflicts', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final path = await Directory.systemTemp.createTemp('hisab-outbox-');
    await databaseFactory.setDatabasesPath(path.path);
    final helper = DatabaseHelper.instance;
    addTearDown(() async {
      await helper.close();
      await path.delete(recursive: true);
    });
    Future<void> enqueue(String id, String uid) => helper.enqueueWrite(
      id: id,
      uid: uid,
      entity: 'repayment',
      documentId: id,
      payload: {'debtId': 'loan', 'minor': 101, 'paidAt': DateTime(2026, 1, 5)},
    );
    await helper.rememberAlias('alice', 'abu', 'Abdullah');
    final schema = (await helper.describeTables()).join(' ');
    expect(schema, contains('borrowed_items'));
    expect(schema, contains('quantity INTEGER'));
    expect(schema, contains('operation_receipts'));
    expect(schema, isNot(contains('Abdullah')));
    expect(await helper.aliases('bob'), isEmpty);
    expect((await helper.aliases('alice'))['abu'], 'Abdullah');
    await helper.rememberAlias('alice', 'abu', null);
    expect(await helper.aliases('alice'), isEmpty);
    await enqueue('one', 'alice');
    await expectLater(enqueue('two', 'alice'), throwsStateError);
    await enqueue('three', 'bob');
    await helper.recordPendingWriteFailure('one', 'review: changed balance');
    final row = (await helper.getPendingWrites(uid: 'alice')).single;
    expect(row.failure, 'review: changed balance');
    expect(row.payload['minor'], 101);
    expect(
      DateTime.parse(row.payload['paidAt']).toLocal(),
      DateTime(2026, 1, 5),
    );
    await helper.removePendingWrite('one');
    expect(await helper.getPendingWrites(uid: 'alice'), isEmpty);
    expect((await helper.getPendingWrites(uid: 'bob')).single.id, 'three');
  });
}
