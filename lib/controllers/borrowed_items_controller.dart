import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:get/get.dart';

import '../database/firestore_database.dart';

class BorrowedItemsController extends GetxController {
  BorrowedItemsController({FirestoreDatabase? database})
    : _database = database ?? FirestoreDatabase();

  final FirestoreDatabase _database;

  Future<String> addBorrowedItem(Map<String, dynamic> item) {
    return _database.addBorrowedItem(item);
  }

  Future<void> markItemReturned(String itemId) {
    return _database.markItemReturned(itemId);
  }

  Future<void> deleteBorrowedItem(String itemId) {
    return _database.deleteBorrowedItem(itemId);
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchBorrowedItems({
    String? direction,
  }) {
    return _database.watchBorrowedItems(direction: direction);
  }
}
