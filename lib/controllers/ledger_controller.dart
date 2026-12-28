import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';

import '../database/ledger_repository.dart';
import '../database/local_database.dart';
import '../services/ledger.dart';

class LedgerController extends GetxController {
  LedgerController(this.repo);
  final LedgerRepository repo;
  DateTime date = DateTime.now();
  Period period = Period.month;
  Window get window => Window.at(date, period);
  Ledger ledger = Ledger();
  String query = '', currency = '';
  int searchVersion = 0;
  final recent = <String>[];
  String? error;
  bool busy = false, expired = false, saving = false;
  StreamSubscription<LedgerBatch>? _stream;
  StreamSubscription<void>? _pending;
  StreamSubscription<User?>? _auth;
  @override
  void onInit() {
    super.onInit();
    _auth = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user?.uid != repo.uid) {
        expired = true;
        _stream?.cancel();
        ledger = Ledger();
        recent.clear();
        update();
      }
    });
    _pending = DatabaseHelper.instance.pendingWriteChanges.listen((_) {
      if (!expired) reload();
    });
    reload();
  }

  List<Spending> rows = [];
  Map<String, int> totals = {};
  Iterable<String> get categories =>
      ledger.filter().map((r) => r.category).toSet().take(6);
  Iterable<String> get currencies => {
    if (currency.isNotEmpty) currency,
    ...ledger.filter().map((r) => r.currency),
  };
  void filter({String? search, String? code, bool remember = false}) {
    query = search ?? query;
    currency = code ?? currency;
    if (remember) searchVersion++;
    if (remember && query.trim().isNotEmpty) {
      recent.remove(query);
      recent.insert(0, query);
      if (recent.length > 5) recent.removeLast();
    }
    rows = ledger.filter(query, currency);
    totals = Ledger.totals(rows);
    update();
  }

  bool _first = true;
  void reload() {
    if (expired || isClosed) return;
    _stream?.cancel();
    _first = true;
    ledger = Ledger();
    error = null;
    busy = true;
    filter();
    _stream = repo
        .pages(window)
        .listen(
          (batch) {
            ledger.append(batch, window);
            if (_first) {
              _first = false;
              filter();
              return;
            }
            busy = false;
            filter();
            if (batch.more) _stream?.pause();
          },
          onError: (_) {
            error = 'History unavailable. Refresh to retry.';
            busy = false;
            ledger.partial = true;
            ledger.more = false;
            update();
          },
        );
  }

  void more() {
    busy = true;
    update();
    _stream?.resume();
  }

  Future<void> change(Spending old, Spending? next) async {
    if (saving || expired) return;
    saving = true;
    update();
    try {
      await repo.change(old, next);
      reload();
    } catch (_) {
      error = 'Could not save. Check your connection and refresh.';
    } finally {
      saving = false;
      if (!isClosed) update();
    }
  }

  @override
  void onClose() {
    _stream?.cancel();
    _pending?.cancel();
    _auth?.cancel();
    super.onClose();
  }
}
