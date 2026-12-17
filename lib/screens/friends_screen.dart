import 'dart:async';

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/friends_controller.dart';
import '../models/friendship_model.dart';
import '../models/user_directory_model.dart';

class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  static const Color green = Color(0xFF079F78);
  static const Color ink = Color(0xFF183B34);
  static const Color canvas = Color(0xFFF5F8F6);

  late final FriendsController _controller;
  late final Stream<List<FriendshipModel>> _friendshipsStream;
  Stream<List<UserDirectoryModel>>? _searchStream;
  Timer? _searchTimer;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _controller = Get.find<FriendsController>();
    _friendshipsStream = _controller.watchFriendships();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    super.dispose();
  }

  void _updateSearch(String value) {
    _searchTimer?.cancel();
    final query = value.trim();
    setState(() {
      _query = query;
      _searchStream = null;
    });
    if (query.length < 2) return;

    _searchTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _searchStream = _controller.searchUsers(query));
    });
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : green,
      ),
    );
  }

  Future<void> _sendRequest(UserDirectoryModel target) async {
    try {
      await _controller.sendRequest(target);
      _showMessage('Friend request sent to ${target.displayName}');
    } catch (error) {
      _showMessage('Could not send request: $error', isError: true);
    }
  }

  Future<void> _respond(FriendshipModel request, {required bool accept}) async {
    try {
      await _controller.respondToRequest(request, accept: accept);
      _showMessage(
        accept
            ? 'You and ${request.fromDisplayName} are now friends'
            : 'Friend request declined',
      );
    } catch (error) {
      _showMessage('Could not update request: $error', isError: true);
    }
  }

  Future<void> _removeFriend(FriendshipModel friendship) async {
    final friendName = friendship.displayNameFor(
      friendship.otherUid(_controller.currentUid),
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove friend?'),
        content: Text(
          '$friendName will no longer appear in your friends list. '
          'They will keep access to any group they already belong to.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _controller.removeFriend(friendship);
      _showMessage('$friendName removed from your friends');
    } catch (error) {
      _showMessage('Could not remove friend: $error', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: canvas,
      appBar: AppBar(
        title: const Text(
          'Friends',
          style: TextStyle(color: ink, fontWeight: FontWeight.w700),
        ),
        backgroundColor: canvas,
        foregroundColor: ink,
        elevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<List<FriendshipModel>>(
          stream: _friendshipsStream,
          builder: (context, friendshipSnapshot) {
            if (friendshipSnapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Could not load friends: ${friendshipSnapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            if (!friendshipSnapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(color: green),
              );
            }

            final friendships = friendshipSnapshot.data!;
            final currentUid = _controller.currentUid;
            final incoming = friendships
                .where(
                  (item) =>
                      item.status == 'pending' && item.toUid == currentUid,
                )
                .toList();
            final outgoing = friendships
                .where(
                  (item) =>
                      item.status == 'pending' && item.fromUid == currentUid,
                )
                .toList();
            final accepted =
                friendships.where((item) => item.status == 'accepted').toList()
                  ..sort(
                    (left, right) => left
                        .displayNameFor(left.otherUid(currentUid))
                        .toLowerCase()
                        .compareTo(
                          right
                              .displayNameFor(right.otherUid(currentUid))
                              .toLowerCase(),
                        ),
                  );

            return ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
              children: [
                _searchBox(),
                const SizedBox(height: 12),
                const Text(
                  'Connect with friends to add them to shared groups. '
                  'Personal debts and expenses stay private.',
                  style: TextStyle(color: Colors.black54, fontSize: 12),
                ),
                if (_query.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  _sectionTitle('Search results'),
                  const SizedBox(height: 8),
                  _searchResults(friendships, currentUid),
                ],
                if (incoming.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _sectionTitle('Friend requests', count: incoming.length),
                  const SizedBox(height: 8),
                  ...incoming.map(_incomingRequestTile),
                ],
                const SizedBox(height: 24),
                _sectionTitle('Your friends', count: accepted.length),
                const SizedBox(height: 8),
                if (accepted.isEmpty)
                  _emptyMessage(
                    'No friends yet',
                    'Search for a friend by name and send a request.',
                  )
                else
                  ...accepted.map(_acceptedFriendTile),
                if (outgoing.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _sectionTitle('Sent requests', count: outgoing.length),
                  const SizedBox(height: 8),
                  ...outgoing.map(_outgoingRequestTile),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _searchBox() {
    return TextField(
      onChanged: _updateSearch,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search people by name',
        prefixIcon: const Icon(Icons.search_rounded, color: green),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFE2EBE6)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFE2EBE6)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: green, width: 1.5),
        ),
      ),
    );
  }

  Widget _searchResults(List<FriendshipModel> friendships, String currentUid) {
    if (_query.length < 2) {
      return _emptyMessage('Keep typing', 'Enter at least two letters.');
    }
    final stream = _searchStream;
    if (stream == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator(color: green)),
      );
    }
    return StreamBuilder<List<UserDirectoryModel>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _emptyMessage(
            'Search unavailable',
            'Could not search users: ${snapshot.error}',
          );
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator(color: green)),
          );
        }
        final users = snapshot.data!;
        if (users.isEmpty) {
          return _emptyMessage(
            'No matches',
            'No HisabMate account matches this name.',
          );
        }
        return Column(
          children: users
              .map((user) => _searchResultTile(user, friendships, currentUid))
              .toList(),
        );
      },
    );
  }

  Widget _searchResultTile(
    UserDirectoryModel user,
    List<FriendshipModel> friendships,
    String currentUid,
  ) {
    FriendshipModel? relationship;
    for (final item in friendships) {
      if (item.otherUid(currentUid) == user.uid) {
        relationship = item;
        break;
      }
    }
    final existing = relationship;

    Widget action;
    if (existing?.status == 'accepted') {
      action = const _StatusChip(label: 'Friends');
    } else if (existing != null &&
        existing.status == 'pending' &&
        existing.toUid == currentUid) {
      action = TextButton(
        onPressed: () => _respond(existing, accept: true),
        child: const Text('Accept'),
      );
    } else if (existing?.status == 'pending') {
      action = const _StatusChip(label: 'Requested');
    } else {
      action = TextButton(
        onPressed: () => _sendRequest(user),
        child: const Text('Add'),
      );
    }

    return _PersonCard(
      name: user.displayName,
      subtitle: 'HisabMate user',
      photoUrl: user.photoUrl,
      action: action,
    );
  }

  Widget _incomingRequestTile(FriendshipModel request) {
    return _PersonCard(
      name: request.fromDisplayName,
      subtitle: 'Wants to connect with you',
      photoUrl: request.fromPhotoUrl,
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Decline request',
            onPressed: () => _respond(request, accept: false),
            icon: const Icon(Icons.close_rounded, color: Colors.red),
          ),
          IconButton(
            tooltip: 'Accept request',
            onPressed: () => _respond(request, accept: true),
            icon: const Icon(Icons.check_rounded, color: green),
          ),
        ],
      ),
    );
  }

  Widget _acceptedFriendTile(FriendshipModel friendship) {
    final uid = friendship.otherUid(_controller.currentUid);
    return _PersonCard(
      name: friendship.displayNameFor(uid),
      subtitle: 'Connected · group records are shared only by membership',
      photoUrl: friendship.photoUrlFor(uid),
      action: IconButton(
        tooltip: 'Remove friend',
        onPressed: () => _removeFriend(friendship),
        icon: const Icon(Icons.person_remove_alt_1_outlined, color: ink),
      ),
    );
  }

  Widget _outgoingRequestTile(FriendshipModel request) {
    final uid = request.otherUid(_controller.currentUid);
    return _PersonCard(
      name: request.displayNameFor(uid),
      subtitle: 'Waiting for them to accept',
      photoUrl: request.photoUrlFor(uid),
      action: const _StatusChip(label: 'Pending'),
    );
  }

  Widget _sectionTitle(String title, {int? count}) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            color: ink,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 8),
          _StatusChip(label: '$count'),
        ],
      ],
    );
  }

  Widget _emptyMessage(String title, String subtitle) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8EFEB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(color: ink, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(color: Colors.black54, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.name,
    required this.subtitle,
    required this.photoUrl,
    required this.action,
  });

  final String name;
  final String subtitle;
  final String? photoUrl;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final trimmedName = name.trim();
    final initials = trimmedName.isEmpty ? '?' : trimmedName[0].toUpperCase();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8EFEB)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 21,
            backgroundColor: const Color(0xFFE1F4EC),
            backgroundImage: photoUrl?.isNotEmpty == true
                ? NetworkImage(photoUrl!)
                : null,
            child: photoUrl?.isNotEmpty == true
                ? null
                : Text(
                    initials,
                    style: const TextStyle(
                      color: _FriendsScreenState.green,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trimmedName.isEmpty ? 'HisabMate user' : trimmedName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _FriendsScreenState.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.black54, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          action,
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFE9F5F0),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: _FriendsScreenState.green,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
