import 'package:cloud_firestore/cloud_firestore.dart';

class UserDirectoryModel {
  const UserDirectoryModel({
    required this.uid,
    required this.displayName,
    required this.nameLower,
    this.photoUrl,
  });

  final String uid;
  final String displayName;
  final String nameLower;
  final String? photoUrl;

  factory UserDirectoryModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return UserDirectoryModel.fromMap(data, uid: snapshot.id);
  }

  factory UserDirectoryModel.fromMap(Map<String, dynamic> data, {String? uid}) {
    final displayName = data['displayName'] as String? ?? '';
    return UserDirectoryModel(
      uid: uid ?? data['uid'] as String? ?? '',
      displayName: displayName,
      nameLower:
          data['nameLower'] as String? ?? displayName.trim().toLowerCase(),
      photoUrl: data['photoUrl'] as String?,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    'uid': uid,
    'displayName': displayName,
    'nameLower': nameLower,
    if (photoUrl != null) 'photoUrl': photoUrl,
  };
}
