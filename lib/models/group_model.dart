import 'package:cloud_firestore/cloud_firestore.dart';

class GroupModel {
  const GroupModel({
    this.groupId,
    required this.name,
    this.description,
    this.currency = 'PKR',
    this.createdByUid,
    this.memberUids = const <String>[],
    this.memberCount = 0,
    this.totalExpensesAmount = 0,
    this.expensesCount = 0,
    this.createdAt,
    this.updatedAt,
  });

  final String? groupId;
  final String name;
  final String? description;
  final String currency;
  final String? createdByUid;
  final List<String> memberUids;
  final int memberCount;
  final double totalExpensesAmount;
  final int expensesCount;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory GroupModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data() ?? <String, dynamic>{};
    return GroupModel(
      groupId: snapshot.id,
      name: data['name'] as String? ?? '',
      description: data['description'] as String?,
      currency: data['currency'] as String? ?? 'PKR',
      createdByUid: data['createdByUid'] as String?,
      memberUids: List<String>.from(data['memberUids'] as List? ?? const []),
      memberCount: (data['memberCount'] as num?)?.toInt() ?? 0,
      totalExpensesAmount:
          (data['totalExpensesAmount'] as num?)?.toDouble() ?? 0,
      expensesCount: (data['expensesCount'] as num?)?.toInt() ?? 0,
      createdAt: _readDate(data['createdAt']),
      updatedAt: _readDate(data['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    'name': name,
    if (description != null) 'description': description,
    'currency': currency,
    if (createdByUid != null) 'createdByUid': createdByUid,
    'memberUids': memberUids,
    'memberCount': memberCount,
    'totalExpensesAmount': totalExpensesAmount,
    'expensesCount': expensesCount,
  };
}

DateTime? _readDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}
