import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'local_database.dart';

/// Single-flight per account, shared by all callers of the database service.
class OutboxWorker {
  final _running = <String, Future<void>>{};
  final _again = <String>{};
  Future<void> manage(String uid, Future<void> Function() change) async {
    if (_running.containsKey(uid)) {
      throw StateError('Sync is running. Try again when it finishes.');
    }
    final done = Completer<void>();
    _running[uid] = done.future;
    try {
      await change();
    } finally {
      _running.remove(uid);
      _again.remove(uid);
      done.complete();
    }
  }

  Future<void> run(String uid, Future<void> Function() drain) {
    final current = _running[uid];
    if (current != null) {
      _again.add(uid);
      return current;
    }
    final completion = Completer<void>();
    _running[uid] = completion.future;
    unawaited(() async {
      try {
        do {
          await drain();
        } while (_again.remove(uid));
        completion.complete();
      } catch (error, stack) {
        completion.completeError(error, stack);
      } finally {
        _running.remove(uid);
        _again.remove(uid);
      }
    }());
    return completion.future;
  }

  /// No permanent failure or delayed retry may block unrelated operations.
  /// A repayment still waits for its own queued parent debt.
  Future<void> drain({
    required String uid,
    required DatabaseHelper helper,
    required bool Function() isOwner,
    required Future<void> Function(PendingWrite) apply,
    DateTime Function()? clock,
  }) async {
    final now = clock ?? DateTime.now;
    final writes = await helper.getPendingWrites(uid: uid);
    final dependentDebts = {
      for (final w in writes.where((w) => w.entity == 'debt')) w.documentId,
    };
    for (final write in writes) {
      if (!isOwner()) return;
      if (write.failure != null ||
          (write.nextAttemptAt?.isAfter(now()) ?? false)) {
        continue;
      }
      if (write.entity == 'repayment' &&
          dependentDebts.contains(write.payload['debtId'])) {
        continue;
      }
      try {
        await apply(write);
        await helper.removePendingWrite(write.id, uid: uid);
        if (write.entity == 'debt') dependentDebts.remove(write.documentId);
      } catch (error) {
        if (!isOwner()) return;
        final code = error is FirebaseException ? error.code : null;
        final permanent =
            error is StateError ||
            error is ArgumentError ||
            error is FormatException ||
            error is TypeError ||
            const {
              'permission-denied',
              'invalid-argument',
              'not-found',
              'failed-precondition',
              'already-exists',
            }.contains(code);
        final delay = Duration(
          seconds: 30 * (1 << write.attempts.clamp(0, 6).toInt()),
        );
        await helper.recordPendingWriteFailure(
          write.id,
          permanent
              ? 'review: ${code ?? error.runtimeType}'
              : 'retry: ${code ?? error.runtimeType}',
          nextAttemptAt: permanent ? null : now().add(delay),
        );
      }
    }
  }
}
