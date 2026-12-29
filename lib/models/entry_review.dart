import 'dart:convert';

import '../database/local_database.dart';
import '../services/money.dart';
import 'debt_model.dart';
import 'group_member_model.dart';
import 'group_model.dart';
import 'smart_transaction_draft.dart';

int balance(DebtModel debt) {
  try {
    return moneyMinor(
      debt.remainingAmount ?? debt.totalAmount - debt.paidAmount,
    );
  } on ArgumentError {
    return 0;
  }
}

List<DebtModel> matchingDebts(SmartDraft d, Iterable<DebtModel> debts) => debts
    .where(
      (x) =>
          d.intent.payment &&
          x.debtId != null &&
          x.status != 'paid' &&
          !x.paymentPending &&
          balance(x) > 0 &&
          x.direction == d.intent.direction &&
          x.currency == d.currency &&
          x.personName.trim().toLowerCase() == d.person.trim().toLowerCase(),
    )
    .toList();

class Review {
  Review(this.d);
  final SmartDraft d;
  WriteIdentity? identity;
  bool duplicateWarning = false;
  String? contact;
  String? group, payer, debtId, error;
  bool saving = false, saved = false, manualParticipants = false;
  final selected = <String>{};
  List<GroupMemberModel> members = [];
  List<GroupMemberModel> get participants =>
      members.where((m) => selected.contains(m.memberId)).toList();
  List<(String, int)> get sharePreview {
    final people = participants;
    if (people.isEmpty ||
        d.minor == null ||
        d.minor! <= 0 ||
        d.minor! > maxMoneyMinor) {
      return [];
    }
    final shares = allocateMinor(d.minor!, List.filled(people.length, 1));
    return [
      for (final (index, member) in people.indexed)
        (member.name, shares[index]),
    ];
  }

  GroupMemberModel? get paidBy =>
      members.where((m) => payer != null && m.memberId == payer).firstOrNull;
  DebtModel? target(List<DebtModel> debts) {
    final options = matchingDebts(d, debts);
    return options.where((x) => x.debtId == debtId).firstOrNull;
  }

  String? validate(List<DebtModel> debts, List<GroupModel> groups) {
    if (d.question != null) return d.question;
    if (d.date.isAfter(DateTime.now())) {
      return 'Only completed transactions can be saved.';
    }
    if (d.intent.payment) {
      final debt = target(debts);
      if (debt == null) {
        return 'Select an outstanding debt for this person and currency.';
      }
      if (balance(debt) < d.minor!) {
        return 'Amount exceeds the remaining balance.';
      }
      if (debt.issuedDate?.isAfter(d.date) == true) {
        return 'Payment precedes the loan.';
      }
    }
    if (d.intent == Intent.shared) {
      if (!groups.any((g) => g.groupId == group && g.currency == d.currency)) {
        return 'Choose an existing group with the same currency.';
      }
      if (selected.length != participants.length) {
        return 'Group members changed. Select the group again.';
      }
      if (paidBy == null || participants.length < 2) {
        return 'Choose a payer and at least two participants.';
      }
      if (!manualParticipants &&
          d.people.any(
            (name) => !participants.any(
              (m) => m.name.toLowerCase() == name.toLowerCase(),
            ),
          )) {
        return 'Some names could not be matched. Check the participants below.';
      }
      if (d.category.trim().isEmpty) return 'Enter a category.';
      if (d.minor! < participants.length) {
        return 'Each share must be at least one minor unit.';
      }
    }
    return null;
  }

  String fingerprint(String uid) => jsonEncode([
    uid,
    d.intent.name,
    d.person.trim().toLowerCase(),
    if (d.personal || d.intent == Intent.shared)
      d.category.trim().toLowerCase(),
    if (contact != null) contact,
    d.item.trim().toLowerCase(),
    if (d.intent.item && d.quantity != 1) d.quantity,
    d.minor,
    d.currency,
    d.date.year,
    d.date.month,
    d.date.day,
    group,
    payer,
    debtId,
    ...(selected.toList()..sort()),
  ]);
}
