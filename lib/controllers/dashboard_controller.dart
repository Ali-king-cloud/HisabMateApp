import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:get/get.dart';

import '../database/firestore_database.dart';
import '../models/user_profile_model.dart';

class DashboardController extends GetxController {
  DashboardController({FirestoreDatabase? database})
    : _database = database ?? FirestoreDatabase();

  final FirestoreDatabase _database;

  Stream<UserProfileModel?> watchUserProfile(String uid) {
    return _database.watchUserProfile(uid);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchActivities({
    int limit = 20,
  }) {
    return _database.watchActivities(limit: limit);
  }

  Stream<List<Map<String, dynamic>>> watchActivityRows({int limit = 20}) =>
      _database.watchActivityRows(limit: limit);

  Future<void> updateUserSettings({
    required String displayName,
    required String? phoneNumber,
  }) {
    return _database.updateUserSettings(
      displayName: displayName,
      phoneNumber: phoneNumber,
    );
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchNotifications({
    bool unreadOnly = false,
  }) {
    return _database.watchNotifications(unreadOnly: unreadOnly);
  }

  Future<void> markNotificationRead(String notificationId) {
    return _database.markNotificationRead(notificationId);
  }
}
