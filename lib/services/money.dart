// P0 uses the app's existing two-decimal money contract. Reject precision loss.
import '../models/debt_model.dart';

const maxMoneyMinor = 1000000000000;

int moneyMinor(num amount) {
  final scaled = amount * 100;
  if (!scaled.isFinite ||
      scaled.abs() > maxMoneyMinor ||
      (scaled - scaled.round()).abs() > 0.00001) {
    throw ArgumentError('Use a finite amount with at most two decimal places.');
  }
  return scaled.round();
}

/// Rank fractional remainders without floating point or negative last shares.
List<int> allocateMinor(int total, List<int> weights) {
  final sum = weights.fold<int>(0, (a, b) => a + b);
  if (total < 0 ||
      total > maxMoneyMinor ||
      weights.isEmpty ||
      weights.any((w) => w < 0) ||
      sum <= 0 ||
      sum > 10000) {
    throw ArgumentError('Invalid split weights.');
  }
  // BigInt also makes the calculation exact on Flutter web.
  final denominator = BigInt.from(sum);
  final products = weights
      .map((w) => BigInt.from(total) * BigInt.from(w))
      .toList();
  final shares = products.map((p) => (p ~/ denominator).toInt()).toList();
  final order = List<int>.generate(weights.length, (i) => i)
    ..sort((a, b) {
      final cmp = (products[b] % denominator).compareTo(
        products[a] % denominator,
      );
      return cmp == 0 ? a.compareTo(b) : cmp;
    });
  final missing = total - shares.fold<int>(0, (a, b) => a + b);
  for (var i = 0; i < missing; i++) {
    shares[order[i]]++;
  }
  return shares;
}

/// Never aggregate unlike currencies. Legacy records are read, not rewritten.
Map<String, int> outstandingByCurrency(
  Iterable<DebtModel> debts,
  String direction,
) {
  final totals = <String, int>{};
  for (final debt in debts.where(
    (d) => d.direction == direction && d.status != 'paid',
  )) {
    final remaining =
        debt.remainingAmount ?? debt.totalAmount - debt.paidAmount;
    if (!remaining.isFinite ||
        remaining < 0 ||
        remaining * 100 > maxMoneyMinor) {
      throw StateError('Invalid legacy debt balance. Review data.');
    }
    final currency = debt.currency.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw StateError('Invalid legacy debt currency. Review data.');
    }
    // Existing records can contain floating-point noise. Do not silently sum
    // currencies or convert them; round each legacy balance to its minor unit.
    final minor = moneyMinor(remaining);
    if (minor > 0) totals[currency] = (totals[currency] ?? 0) + minor;
  }
  return totals;
}

String outstandingLabel(
  Iterable<DebtModel> debts,
  String direction, {
  String defaultCurrency = 'PKR',
}) {
  try {
    final totals = outstandingByCurrency(debts, direction);
    final keys = totals.keys.toList()..sort();
    final label = keys.isEmpty
        ? '$defaultCurrency 0'
        : keys
              .map((k) => '$k ${(totals[k]! / 100).toStringAsFixed(2)}')
              .join('\n');
    return debts.any(
          (d) =>
              d.direction == direction && (d.paymentPending || d.isPendingSync),
        )
        ? '$label\nPending sync'
        : label;
  } on StateError {
    return 'Review balances';
  } on ArgumentError {
    return 'Review balances';
  }
}

int dueFirst(DebtModel a, DebtModel b) {
  final x = a.dueDate, y = b.dueDate;
  return x == null
      ? (y == null ? 0 : 1)
      : y == null
      ? -1
      : x.compareTo(y);
}

int validatedPayment(DebtModel debt, int minor, DateTime date) {
  final total = moneyMinor(debt.totalAmount),
      paid = moneyMinor(debt.paidAmount);
  if (!['lent', 'borrowed'].contains(debt.direction) ||
      !RegExp(r'^[A-Z]{3}$').hasMatch(debt.currency) ||
      debt.status == 'paid' ||
      paid < 0 ||
      debt.paymentPending ||
      minor <= 0 ||
      minor > total - paid ||
      debt.remainingAmount != null &&
          moneyMinor(debt.remainingAmount!) != total - paid) {
    throw StateError('Check the debt and outstanding balance.');
  }
  if (date.isAfter(DateTime.now()) || debt.issuedDate?.isAfter(date) == true) {
    throw StateError('Check the repayment date.');
  }
  return paid + minor;
}
