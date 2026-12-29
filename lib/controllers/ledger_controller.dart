import '../services/receipt.dart';
import '../services/receipt_capture.dart';

import 'package:flutter/services.dart';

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
  StreamSubscription<List<PendingWrite>>? _pending;
  List<PendingWrite>? _snapshot;
  StreamSubscription<User?>? _auth;
  @override
  void onInit() {
    super.onInit();
    _auth = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user?.uid != repo.uid) {
        expired = true;
        _stream?.cancel();
        _pending?.cancel();
        _snapshot = null;
        ledger = Ledger();
        recent.clear();
        rows = [];
        totals = {};
        query = currency = '';
        _receipt = null;
        update();
      }
    });
    busy = true;
    _pending = repo.watchExpenses().listen(
      (rows) {
        _snapshot = rows;
        reload();
      },
      onError: (Object error) {
        _snapshot = null;
        reload();
      },
    );
  }

  List<Spending> rows = [];
  Map<String, int> totals = {};
  Iterable<String> get categories =>
      ledger.ordered.map((r) => r.category).toSet().take(6);
  Iterable<String> get currencies => {
    if (currency.isNotEmpty) currency,
    ...ledger.ordered.map((r) => r.currency),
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

  bool get canScan => ReceiptCapture.supported;
  bool scanning = false;
  WriteIdentity? _receipt;
  Future<Receipt?> scan(bool camera) async {
    if (scanning || expired || saving) return null;
    scanning = true;
    error = null;
    update();
    try {
      final draft = await ReceiptCapture().scan(camera);
      if (expired || isClosed) return null;
      repo.check();
      _receipt = null;
      return draft;
    } on FormatException catch (e) {
      error = e.message;
    } on PlatformException catch (e) {
      error = e.code.contains('denied')
          ? 'Photo access denied. Check permissions or choose another source.'
          : 'Could not read the image. Try another photo.';
    } catch (_) {
      error = 'Scan unavailable. Retry or type the expense in Smart Entry.';
    } finally {
      scanning = false;
      if (!isClosed) update();
    }
    return null;
  }

  Future<bool> confirmReceipt(
    Map<String, String> fields, {
    bool separate = false,
  }) async {
    if (expired || isClosed || saving || Receipt.validate(fields) != null) {
      return false;
    }
    final key = Receipt.fingerprint(fields);
    if (_receipt?.fingerprint != key) _receipt = WriteIdentity(key);
    saving = true;
    update();
    try {
      repo.check();
      _receipt!.allowDuplicate = separate;
      await repo.db.queuePersonalExpense(
        minor: parseMinor(fields['Amount']!)!,
        currency: fields['Currency']!.toUpperCase(),
        category: fields['Category']!,
        spentAt: strictDay(fields['Date']!)!,
        identity: _receipt,
        merchant: fields['Merchant'],
        receiptItems: fields['Items']!
            .split('\n')
            .where((v) => v.trim().isNotEmpty)
            .toList(),
      );
      if (expired || isClosed) return false;
      date = strictDay(fields['Date']!)!;
      filter(search: '', code: '', remember: true);
      reload();
      return true;
    } on PossibleDuplicate {
      rethrow;
    } catch (_) {
      error = 'Could not queue the receipt. Check storage and retry.';
      return false;
    } finally {
      saving = false;
      if (!isClosed) update();
    }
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
        .pages(window, snapshot: _snapshot)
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
