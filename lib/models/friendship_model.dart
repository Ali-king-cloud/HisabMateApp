import 'package:cloud_firestore/cloud_firestore.dart';

class FriendshipModel {
  const FriendshipModel({
    required this.friendshipId,
    required this.fromUid,
    required this.toUid,
    required this.memberUids,
    required this.status,
    required this.fromDisplayName,
    required this.toDisplayName,
    this.fromPhotoUrl,
    this.toPhotoUrl,
  });

  final String friendshipId;
  final String fromUid;
  final String toUid;
  final List<String> memberUids;
  final String status;
  final String fromDisplayName;
  final String toDisplayName;
  final String? fromPhotoUrl;
  final String? toPhotoUrl;

  bool includes(String uid) => memberUids.contains(uid);

  String otherUid(String uid) {
    if (uid == fromUid) return toUid;
    if (uid == toUid) return fromUid;
    throw ArgumentError.value(
      uid,
      'uid',
      'User is not part of this friendship.',
    );
  }

  String displayNameFor(String uid) {
    if (uid == fromUid) return fromDisplayName;
    if (uid == toUid) return toDisplayName;
    throw ArgumentError.value(
      uid,
      'uid',
      'User is not part of this friendship.',
    );
  }

  String? photoUrlFor(String uid) {
    if (uid == fromUid) return fromPhotoUrl;
    if (uid == toUid) return toPhotoUrl;
    throw ArgumentError.value(
      uid,
      'uid',
      'User is not part of this friendship.',
    );
  }

  factory FriendshipModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return FriendshipModel(
      friendshipId: snapshot.id,
      fromUid: data['fromUid'] as String? ?? '',
      toUid: data['toUid'] as String? ?? '',
      memberUids: List<String>.from(data['memberUids'] as List? ?? const []),
      status: data['status'] as String? ?? 'pending',
      fromDisplayName: data['fromDisplayName'] as String? ?? '',
      toDisplayName: data['toDisplayName'] as String? ?? '',
      fromPhotoUrl: data['fromPhotoUrl'] as String?,
      toPhotoUrl: data['toPhotoUrl'] as String?,
    );
  }

  static String documentIdFor(String uidA, String uidB) {
    if (uidA == uidB) {
      throw ArgumentError.value(
        uidA,
        'uidA',
        'A user cannot befriend themself.',
      );
    }
    final sortedUids = <String>[uidA, uidB]..sort();
    final first = sortedUids.first;
    return '${first.length}_$first${sortedUids.last}';
  }
}
