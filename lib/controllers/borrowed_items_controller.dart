import 'package:get/get.dart';

import '../database/firestore_database.dart';
import '../database/local_database.dart';
import '../models/borrowed_item_model.dart';

class BorrowedItemsController extends GetxController {
  BorrowedItemsController({FirestoreDatabase? database})
    : _database = database ?? FirestoreDatabase();

  final FirestoreDatabase _database;

  Future<String> addBorrowedItem(
    BorrowedItemModel item, {
    bool background = false,
    WriteIdentity? identity,
  }) {
    if (background) return _database.queueItem(item, identity: identity);
    return _database.addBorrowedItem(item);
  }

  Future<void> markItemReturned(String itemId) {
    return _database.markItemReturned(itemId);
  }

  Future<void> deleteBorrowedItem(String itemId) {
    return _database.deleteBorrowedItem(itemId);
  }

  Stream<List<BorrowedItemModel>> watchBorrowedItems({String? direction}) {
    return _database.watchBorrowedItems(direction: direction);
  }
}
