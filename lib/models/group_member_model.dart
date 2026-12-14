import 'package:cloud_firestore/cloud_firestore.dart';

class GroupMemberModel {
  const GroupMemberModel({
    this.memberId,
    required this.name,
    this.linkedUid,
    this.contactId,
    this.totalPaid = 0,
    this.totalOwedShare = 0,
    this.netBalance = 0,
    this.addedAt,
  });

  final String? memberId;
  final String name;
  final String? linkedUid;
  final String? contactId;
  final double totalPaid;
  final double totalOwedShare;
  final double netBalance;
  final DateTime? addedAt;

  factory GroupMemberModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data() ?? <String, dynamic>{};
    final addedAt = data['addedAt'];
    return GroupMemberModel(
      memberId: snapshot.id,
      name: data['name'] as String? ?? '',
      linkedUid: data['linkedUid'] as String?,
      contactId: data['contactId'] as String?,
      totalPaid: (data['totalPaid'] as num?)?.toDouble() ?? 0,
      totalOwedShare: (data['totalOwedShare'] as num?)?.toDouble() ?? 0,
      netBalance: (data['netBalance'] as num?)?.toDouble() ?? 0,
      addedAt: addedAt is Timestamp
          ? addedAt.toDate()
          : addedAt is DateTime
          ? addedAt
          : null,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    'name': name,
    if (linkedUid != null) 'linkedUid': linkedUid,
    if (contactId != null) 'contactId': contactId,
    'totalPaid': totalPaid,
    'totalOwedShare': totalOwedShare,
    'netBalance': netBalance,
  };
}
