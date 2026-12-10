import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:get/get.dart';

import '../database/firestore_database.dart';

class DashboardController extends GetxController {
  DashboardController({FirestoreDatabase? database})
    : _database = database ?? FirestoreDatabase();

  final FirestoreDatabase _database;

  Stream<DocumentSnapshot<Map<String, dynamic>>> watchUserProfile(String uid) {
    return _database.watchUserProfile(uid);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchActivities({
    int limit = 20,
  }) {
    return _database.watchActivities(limit: limit);
  }
}
