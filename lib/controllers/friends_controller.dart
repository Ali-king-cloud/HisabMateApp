import '../database/firestore_database.dart';
import '../models/friendship_model.dart';
import '../models/user_directory_model.dart';

class FriendsController {
  FriendsController({FirestoreDatabase? database})
    : _database = database ?? FirestoreDatabase();

  final FirestoreDatabase _database;

  String get currentUid => _database.requiredUid;

  Stream<List<UserDirectoryModel>> searchUsers(String name) {
    final query = name.trim();
    if (query.length < 2) {
      throw ArgumentError('Enter at least two letters to search.');
    }
    return _database.searchUserDirectory(query);
  }

  Stream<List<FriendshipModel>> watchFriendships() {
    return _database.watchMyFriendships();
  }

  Future<void> sendRequest(UserDirectoryModel target) {
    if (target.uid == currentUid) {
      throw ArgumentError('You cannot send a friend request to yourself.');
    }
    return _database.sendFriendRequest(target);
  }

  Future<void> respondToRequest(
    FriendshipModel request, {
    required bool accept,
  }) {
    if (request.toUid != currentUid || request.status != 'pending') {
      throw StateError('This friend request is no longer available.');
    }
    return _database.respondToFriendRequest(request, accept: accept);
  }

  Future<void> removeFriend(FriendshipModel friendship) {
    if (friendship.status != 'accepted' || !friendship.includes(currentUid)) {
      throw StateError('This friendship is no longer available.');
    }
    return _database.removeFriendship(friendship);
  }

  Future<String> addFriendToGroup(String groupId, UserDirectoryModel friend) {
    if (friend.uid == currentUid) {
      throw ArgumentError('You cannot add yourself to a group twice.');
    }
    return _database.addGroupFriend(groupId, friend);
  }
}
