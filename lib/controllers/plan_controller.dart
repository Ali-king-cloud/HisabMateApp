import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';

import '../database/plan_repository.dart';
import '../services/plans.dart';
import '../services/ledger.dart';

class PlanController extends GetxController {
  PlanController(this.repo);
  final PlanRepository repo;
  List<Plan> plans = [];
  final used = <String, int>{};
  bool busy = false, partial = false, expired = false;
  String? error;
  StreamSubscription<User?>? auth;
  @override
  void onInit() {
    super.onInit();
    auth = FirebaseAuth.instance.authStateChanges().listen((u) {
      if (u?.uid != repo.ledger.uid) {
        expired = true;
        plans = [];
        used.clear();
        update();
      }
    });
    refreshPlans();
  }

  @override
  void onClose() {
    auth?.cancel();
    super.onClose();
  }

  Future<void> refreshPlans([Future<void> Function()? action]) async {
    if (busy || expired || isClosed) return;
    busy = true;
    error = null;
    update();
    try {
      await action?.call();
      final next = await repo.list();
      final now = DateTime.now();
      final spent = <String, int>{};
      var incomplete = false;
      final budgets = next.where((p) => !p.bill);
      if (budgets.isNotEmpty) {
        final week = Window.at(now, Period.week),
            month = Window.at(now, Period.month);
        final range = Window(
          week.start.isBefore(month.start) ? week.start : month.start,
          week.end.isAfter(month.end) ? week.end : month.end,
        );
        final ledger = Ledger();
        await for (final page in repo.ledger.pages(range)) {
          if (isClosed || expired) return;
          ledger.append(page, range);
        }
        incomplete = ledger.partial;
        final rows = ledger.filter();
        for (final budget in budgets) {
          spent[budget.id] = budget.spent(rows, now);
        }
      }
      if (expired || isClosed) return;
      plans = next;
      partial = incomplete;
      used
        ..clear()
        ..addAll(spent);
    } catch (_) {
      error = 'Could not update plans. Check your connection and refresh.';
      partial = true;
    } finally {
      busy = false;
      if (!isClosed) update();
    }
  }

  bool alert(Plan p) =>
      p.bill ? p.dueBy(DateTime.now()) : p.alert(used[p.id] ?? 0);
  String summary(Plan p) {
    if (p.bill) {
      return '${alert(p) ? "Review due bill" : "Upcoming"} · ${dayLabel(p.due)}\nNext · ${dayLabel(p.occurrence(p.index + 1))}';
    }
    final amount = used[p.id] ?? 0;
    return '${partial ? "Partial · " : ""}${p.currency} ${decimal(p.minor - amount)} remaining this ${p.period.name} · alert at ${p.threshold}%';
  }
}
