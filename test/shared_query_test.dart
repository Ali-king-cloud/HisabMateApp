import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/database/shared_query.dart';
import 'package:hisabmateapp/database/local_database.dart';

void main() {
  test('retry metadata leaves rows unchanged while owner and failure changes invalidate them', () {
    PendingWrite write({String uid = 'one', int tries = 0, String? failure}) =>
        PendingWrite(
          id: 'op',
          uid: uid,
          entity: 'debt',
          documentId: 'loan',
          payload: const {},
          createdAt: DateTime(2026),
          attempts: tries,
          failure: failure,
        );
    expect(samePendingRows([write()], [write(tries: 1)]), isTrue);
    expect(samePendingRows([write()], [write(uid: 'two')]), isFalse);
    expect(samePendingRows([write()], [write(failure: 'review')]), isFalse);
    expect(samePendingRows([write()], []), isFalse);
  });
  test(
    'one read per owner, replay only to active views, release on last cancel',
    () async {
      final changes = StreamController<void>.broadcast(sync: true);
      addTearDown(changes.close);
      var reads = 0;
      final query = SharedQuery<String, String>(
        (owner) async => '$owner ${++reads}',
        changes.stream,
      );
      final seen = <String>[];
      final sub = query.watch('A').listen(seen.add);
      expect(await query.watch('A').first, 'A 1');
      expect(await query.watch('A').first, 'A 1');
      expect(await query.watch('B').first, 'B 2');
      expect(seen, ['A 1']);
      await sub.cancel();
      expect(changes.hasListener, isFalse);
      expect(await query.watch('A').first, 'A 3');
    },
  );

  test('burst coalesces, stale result dropped, errors recover and late reads cannot leak', () async {
    final changes = StreamController<void>.broadcast(sync: true);
    addTearDown(changes.close);
    final reads = <Completer<int>>[];
    final query = SharedQuery<String, int>((_) {
      final result = Completer<int>();
      reads.add(result);
      return result.future;
    }, changes.stream);
    final seen = <Object>[];
    final sub = query.watch('a').listen(seen.add, onError: seen.add);
    for (var i = 0; i < 20; i++) {
      changes.add(null);
    }
    expect(reads, hasLength(1));
    reads.first.complete(1);
    await Future<void>.delayed(Duration.zero);
    expect(reads, hasLength(2));
    reads.last.completeError('failed');
    await Future<void>.delayed(Duration.zero);
    changes.add(null);
    reads.last.complete(3);
    await Future<void>.delayed(Duration.zero);
    expect(seen, ['failed', 3]);
    changes.add(null);
    await sub.cancel();
    final reopened = query.watch('a').first;
    reads[3].complete(4);
    reads.last.complete(5);
    expect(await reopened, 5);
    expect(seen, ['failed', 3]);
  });
}
