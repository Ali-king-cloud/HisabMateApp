import 'package:cloud_firestore/cloud_firestore.dart';

class UserSummaryModel {
  const UserSummaryModel({
    this.toReceive = 0,
    this.toPay = 0,
    this.netBalance = 0,
    this.activeBorrowedItemsCount = 0,
  });

  final double toReceive;
  final double toPay;
  final double netBalance;
  final int activeBorrowedItemsCount;

  factory UserSummaryModel.fromMap(Map<String, dynamic>? map) {
    return UserSummaryModel(
      toReceive: (map?['toReceive'] as num?)?.toDouble() ?? 0,
      toPay: (map?['toPay'] as num?)?.toDouble() ?? 0,
      netBalance: (map?['netBalance'] as num?)?.toDouble() ?? 0,
      activeBorrowedItemsCount:
          (map?['activeBorrowedItemsCount'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    'toReceive': toReceive,
    'toPay': toPay,
    'netBalance': netBalance,
    'activeBorrowedItemsCount': activeBorrowedItemsCount,
  };
}

class UserProfileModel {
  const UserProfileModel({
    required this.uid,
    this.displayName = '',
    this.email,
    this.photoUrl,
    this.phoneNumber,
    this.authProviders = const <String>[],
    this.defaultCurrency,
    this.summary,
    this.notificationPrefs,
    this.fcmTokens,
    this.createdAt,
    this.updatedAt,
    this.lastLoginAt,
  });

  final String uid;
  final String displayName;
  final String? email;
  final String? photoUrl;
  final String? phoneNumber;
  final List<String> authProviders;
  final String? defaultCurrency;
  final UserSummaryModel? summary;
  final Map<String, bool>? notificationPrefs;
  final List<String>? fcmTokens;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? lastLoginAt;

  factory UserProfileModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data() ?? <String, dynamic>{};
    final rawPrefs = data['notificationPrefs'] as Map? ?? const {};
    return UserProfileModel(
      uid: snapshot.id,
      displayName: data['displayName'] as String? ?? '',
      email: data['email'] as String?,
      photoUrl: data['photoUrl'] as String?,
      phoneNumber: data['phoneNumber'] as String?,
      authProviders: List<String>.from(data['authProviders'] as List? ?? []),
      defaultCurrency: data['defaultCurrency'] as String? ?? 'PKR',
      summary: data['summary'] is Map
          ? UserSummaryModel.fromMap(
              Map<String, dynamic>.from(data['summary'] as Map),
            )
          : null,
      notificationPrefs: data['notificationPrefs'] is Map
          ? rawPrefs.map(
              (key, value) => MapEntry(key.toString(), value as bool? ?? false),
            )
          : null,
      fcmTokens: data['fcmTokens'] is List
          ? List<String>.from(data['fcmTokens'] as List)
          : null,
      createdAt: _readDate(data['createdAt']),
      updatedAt: _readDate(data['updatedAt']),
      lastLoginAt: _readDate(data['lastLoginAt']),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    'uid': uid,
    'displayName': displayName,
    if (email != null) 'email': email,
    if (photoUrl != null) 'photoUrl': photoUrl,
    if (phoneNumber != null) 'phoneNumber': phoneNumber,
    'authProviders': authProviders,
    if (defaultCurrency != null) 'defaultCurrency': defaultCurrency,
    if (summary != null) 'summary': summary!.toMap(),
    if (notificationPrefs != null) 'notificationPrefs': notificationPrefs,
    if (fcmTokens != null) 'fcmTokens': fcmTokens,
    if (createdAt != null) 'createdAt': createdAt,
  };
}

DateTime? _readDate(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}
