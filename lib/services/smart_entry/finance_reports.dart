import '../ledger.dart';
import '../plans.dart';
import 'finance_query.dart';

FinanceAnswer planAnswer(List<Plan> plans, {required bool bills}) {
  final rows = plans.where((p) => p.bill == bills).toList();
  if (bills) rows.sort((a, b) => a.due.compareTo(b.due));
  return FinanceAnswer(bills ? 'Recurring bills' : 'Your budgets', [
    if (rows.isEmpty) 'No matching plans in the loaded records.',
    for (final p in rows)
      '${p.category} • ${p.currency} ${decimal(p.minor)} per ${p.period.name} • ${bills ? 'due ${dayLabel(p.due)}' : 'alert at ${p.threshold}%'}',
  ]);
}

FinanceAnswer spendingAnswer(Ledger ledger, Window window) {
  final totals = Ledger.totals(ledger.ordered);
  final categories = <String, int>{};
  for (final row in ledger.ordered) {
    final key = '${row.category} • ${row.currency}';
    categories[key] = (categories[key] ?? 0) + row.minor;
  }
  final ranked = categories.keys.toList()
    ..sort((a, b) => categories[b]!.compareTo(categories[a]!));
  return FinanceAnswer('Personal spending', [
    window.label,
    if (ledger.partial || ledger.more)
      'Partial results • some expenses may be missing.',
    if (ledger.ordered.any((r) => r.pending)) 'Includes queued expenses.',
    if (totals.isEmpty) 'No personal expenses in the loaded records.',
    for (final code in totals.keys.toList()..sort())
      'Total • $code ${decimal(totals[code]!)}',
    for (final key in ranked.take(20)) '$key ${decimal(categories[key]!)}',
    if (ranked.length > 20) 'Showing 20 of ${ranked.length} category totals.',
  ]);
}
