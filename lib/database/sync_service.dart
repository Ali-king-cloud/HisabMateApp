import 'dart:async';
import 'dart:developer' as developer;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';

import 'firestore_database.dart';

class SyncService with WidgetsBindingObserver {
  SyncService({
    required FirestoreDatabase firestoreDatabase,
    Connectivity? connectivity,
    FirebaseAuth? auth,
  }) : _database = firestoreDatabase,
       _connectivity = connectivity ?? Connectivity(),
       _auth = auth ?? FirebaseAuth.instance;

  final FirestoreDatabase _database;
  final Connectivity _connectivity;
  final FirebaseAuth _auth;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  StreamSubscription<User?>? _authSubscription;
  Timer? _retryTimer;
  bool _isSyncing = false;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen(
      (results) {
        if (results.any((result) => result != ConnectivityResult.none)) {
          _scheduleSync();
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        developer.log(
          'Network-state monitoring failed.',
          name: 'HisabMate.sync',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
    _authSubscription = _auth.authStateChanges().listen(
      (user) {
        if (user != null) {
          unawaited(
            _database.syncCurrentUserProfile().catchError((
              Object error,
              StackTrace stackTrace,
            ) {
              developer.log(
                'Signed-in profile sync failed.',
                name: 'HisabMate.sync',
                error: error,
                stackTrace: stackTrace,
              );
            }),
          );
          _scheduleSync();
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        developer.log(
          'Authentication-state monitoring failed.',
          name: 'HisabMate.sync',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
    _retryTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _scheduleSync(),
    );
    _scheduleSync();
  }

  void _scheduleSync() {
    unawaited(
      _sync().catchError((Object error, StackTrace stackTrace) {
        developer.log(
          'Queued data sync failed.',
          name: 'HisabMate.sync',
          error: error,
          stackTrace: stackTrace,
        );
      }),
    );
  }

  Future<void> _sync() async {
    if (_isSyncing || _auth.currentUser == null) return;
    _isSyncing = true;
    try {
      await _database.syncPendingWrites();
    } finally {
      _isSyncing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _scheduleSync();
  }

  Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    await _connectivitySubscription?.cancel();
    await _authSubscription?.cancel();
  }
}
