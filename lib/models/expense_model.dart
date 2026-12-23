import 'package:cloud_firestore/cloud_firestore.dart';

import 'member_split_model.dart';

class ExpenseModel {
  const ExpenseModel({
    this.expenseId,
    required this.title,
    required this.amount,
    required this.payerName,
    required this.participants,
    this.currency = 'PKR',
    this.category,
    this.payerMemberId,
    this.splitType = 'equal',
    this.date,
    this.notes,
    this.status = 'pending',
    this.createdByUid,
    this.createdAt,
    this.updatedAt,
    this.isPendingSync = false,
  });

  final String? expenseId;
  final String title;
  final double amount;
  final String currency;
  final String? category;
  final String? payerMemberId;
  final String payerName;
  final String splitType;
  final List<MemberSplitModel> participants;
  final DateTime? date;
  final String? notes;
  final String status;
  final String? createdByUid;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final bool isPendingSync;

  factory ExpenseModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    return ExpenseModel.fromMap(
      snapshot.data() ?? <String, dynamic>{},
      id: snapshot.id,
    );
  }

  factory ExpenseModel.fromMap(
    Map<String, dynamic> map, {
    String? id,
    bool isPendingSync = false,
  }) {
    final participants = map['participants'] as List? ?? const [];
    return ExpenseModel(
      expenseId: id ?? map['expenseId'] as String?,
      title: map['title'] as String? ?? '',
      amount: (map['amount'] as num?)?.toDouble() ?? 0,
      currency: map['currency'] as String? ?? 'PKR',
      category: map['category'] as String?,
      payerMemberId: map['payerMemberId'] as String?,
      payerName: map['payerName'] as String? ?? map['payer'] as String? ?? '',
      splitType: map['splitType'] as String? ?? 'equal',
      participants: participants
          .whereType<Map>()
          .map(
            (participant) => MemberSplitModel.fromMap(
              Map<String, dynamic>.from(participant),
            ),
          )
          .toList(),
      date: _readDate(map['date']),
      notes: map['notes'] as String?,
      status: map['status'] as String? ?? 'pending',
      createdByUid: map['createdByUid'] as String?,
      createdAt: _readDate(map['createdAt']),
      updatedAt: _readDate(map['updatedAt']),
      isPendingSync: isPendingSync,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    if (expenseId != null) 'expenseId': expenseId,
    'title': title,
    'amount': amount,
    'currency': currency,
    if (category != null) 'category': category,
    if (payerMemberId != null) 'payerMemberId': payerMemberId,
    'payerName': payerName,
    'splitType': splitType,
    'participants': participants
        .map((participant) => participant.toMap())
        .toList(),
    'participantMemberIds': participants
        .map((participant) => participant.memberId)
        .whereType<String>()
        .toList(),
    if (date != null) 'date': date,
    if (notes != null) 'notes': notes,
    'status': status,
    if (createdByUid != null) 'createdByUid': createdByUid,
  };
}

DateTime? _readDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}
