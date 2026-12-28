import '../services/ledger.dart' show decimal;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/friends_controller.dart';
import '../controllers/shared_expenses_controller.dart';
import '../models/expense_model.dart';
import '../models/friendship_model.dart';
import '../models/group_member_model.dart';
import '../models/group_model.dart';
import '../models/user_directory_model.dart';
import '../services/debt_simplifier.dart';
import 'add_expense_screen.dart';

class SharedExpensesScreen extends StatefulWidget {
  const SharedExpensesScreen({super.key, this.showBackButton = true});

  final bool showBackButton;

  @override
  State<SharedExpensesScreen> createState() => _SharedExpensesScreenState();
}

class _SharedExpensesScreenState extends State<SharedExpensesScreen> {
  static const green = Color(0xFF079F78);

  final SharedExpensesController _controller = SharedExpensesController();
  final FriendsController _friendsController = Get.find<FriendsController>();
  final Set<String> _recordingSettlementKeys = <String>{};
  String? _selectedGroupId;

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : green,
      ),
    );
  }

  Future<void> _createGroup() async {
    final name = await _askForName(
      title: 'Create Expense Group',
      fieldHint: 'e.g. Hostel Roommates',
      action: 'Create',
    );
    if (name == null) return;
    try {
      final groupId = await _controller.createGroup(name);
      if (!mounted) return;
      setState(() => _selectedGroupId = groupId);
      _showMessage('Group created');
    } catch (error) {
      _showMessage('Could not create group: $error', isError: true);
    }
  }

  Future<String?> _askForName({
    required String title,
    required String fieldHint,
    required String action,
  }) async {
    final nameController = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: InputDecoration(
            hintText: fieldHint,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.pop(dialogContext, nameController.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: green,
              foregroundColor: Colors.white,
            ),
            child: Text(action),
          ),
        ],
      ),
    );
    nameController.dispose();
    return result;
  }

  Future<void> _addMember(
    String groupId,
    List<GroupMemberModel> currentMembers,
  ) async {
    final addType = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.people_alt_outlined, color: green),
              title: const Text('Add a HisabMate friend'),
              subtitle: const Text('They can see live expenses in this group'),
              onTap: () => Navigator.pop(sheetContext, 'friend'),
            ),
            ListTile(
              leading: const Icon(Icons.person_add_alt_1_outlined),
              title: const Text('Add a person without the app'),
              subtitle: const Text('They appear in records but cannot sign in'),
              onTap: () => Navigator.pop(sheetContext, 'manual'),
            ),
          ],
        ),
      ),
    );
    if (addType == 'friend') {
      await _addFriendMember(groupId, currentMembers);
    } else if (addType == 'manual') {
      await _addManualMember(groupId, currentMembers);
    }
  }

  Future<void> _addManualMember(
    String groupId,
    List<GroupMemberModel> currentMembers,
  ) async {
    final name = await _askForName(
      title: 'Add Group Member',
      fieldHint: 'Enter member name',
      action: 'Add',
    );
    if (name == null || name.trim().isEmpty) return;
    if (currentMembers.any(
      (member) => member.name.toLowerCase() == name.trim().toLowerCase(),
    )) {
      _showMessage('This member already exists', isError: true);
      return;
    }
    try {
      await _controller.addMember(groupId, name);
      _showMessage('Member added');
    } catch (error) {
      _showMessage('Could not add member: $error', isError: true);
    }
  }

  Future<void> _addFriendMember(
    String groupId,
    List<GroupMemberModel> currentMembers,
  ) async {
    final currentUid = _friendsController.currentUid;
    final linkedUids = currentMembers
        .map((member) => member.linkedUid)
        .whereType<String>()
        .toSet();
    final friend = await showDialog<UserDirectoryModel>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add a friend to this group'),
        content: SizedBox(
          width: 360,
          height: 320,
          child: StreamBuilder<List<FriendshipModel>>(
            stream: _friendsController.watchFriendships(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Text('Unable to load friends: ${snapshot.error}'),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final friends = snapshot.data!
                  .where(
                    (friendship) =>
                        friendship.status == 'accepted' &&
                        friendship.includes(currentUid),
                  )
                  .where((friendship) {
                    return !linkedUids.contains(
                      friendship.otherUid(currentUid),
                    );
                  })
                  .toList();
              if (friends.isEmpty) {
                return const Center(
                  child: Text(
                    'Accept a friend request first, or all your friends may already be in this group.',
                    textAlign: TextAlign.center,
                  ),
                );
              }
              return ListView.separated(
                itemCount: friends.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final friendship = friends[index];
                  final friendUid = friendship.otherUid(currentUid);
                  final name = friendship.displayNameFor(friendUid);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: green.withValues(alpha: 0.12),
                      child: Text(
                        name.isEmpty ? '?' : name[0].toUpperCase(),
                        style: const TextStyle(
                          color: green,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    title: Text(name),
                    subtitle: const Text('Friend · live group access'),
                    onTap: () => Navigator.pop(
                      dialogContext,
                      UserDirectoryModel(
                        uid: friendUid,
                        displayName: name,
                        nameLower: name.toLowerCase(),
                        photoUrl: friendship.photoUrlFor(friendUid),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (friend == null) return;

    try {
      await _controller.addFriendMember(groupId, friend);
      _showMessage('${friend.displayName} added to the group');
    } catch (error) {
      _showMessage('Could not add friend: $error', isError: true);
    }
  }

  Future<void> _deleteMember(String groupId, GroupMemberModel member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Member?'),
        content: Text('Are you sure you want to delete ${member.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true || member.memberId == null) return;
    try {
      await _controller.deleteMember(groupId, member.memberId!);
      _showMessage('${member.name} deleted');
    } catch (error) {
      _showMessage('Could not delete member: $error', isError: true);
    }
  }

  Future<void> _addExpense(
    String groupId,
    List<GroupMemberModel> members,
    String currency,
  ) async {
    if (members.isEmpty) {
      _showMessage('Add group members before creating an expense');
      return;
    }
    final expense = await Navigator.push<ExpenseModel>(
      context,
      MaterialPageRoute(
        builder: (context) => AddExpenseScreen(
          groupId: groupId,
          availableMembers: members,
          controller: _controller,
          currency: currency,
        ),
      ),
    );
    if (expense == null) return;
    try {
      final expenseId = await _controller.addExpense(groupId, expense);
      final pendingSync = await _controller.isExpensePendingSync(expenseId);
      _showMessage(
        pendingSync
            ? 'Expense saved on this device; sync is pending'
            : 'Expense added successfully',
      );
    } catch (error) {
      _showMessage('Could not save expense: $error', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F9FC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: widget.showBackButton,
        leading: widget.showBackButton
            ? IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.black),
                onPressed: () => Navigator.pop(context),
              )
            : null,
        title: const Text(
          'Shared Expenses',
          style: TextStyle(
            color: Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            onPressed: _createGroup,
            icon: const Icon(Icons.create_new_folder_outlined, color: green),
            tooltip: 'Create group',
          ),
        ],
      ),
      body: FirebaseAuth.instance.currentUser == null
          ? const Center(
              child: Text('Please sign in to manage shared expenses.'),
            )
          : StreamBuilder<List<GroupModel>>(
              stream: _controller.watchGroups(),
              builder: (context, groupSnapshot) {
                if (groupSnapshot.hasError) {
                  return _errorState(
                    'Unable to load groups: ${groupSnapshot.error}',
                  );
                }
                if (groupSnapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: green),
                  );
                }
                final groups = groupSnapshot.data ?? const <GroupModel>[];
                if (groups.isEmpty) return _emptyGroups();
                var group = groups.first;
                for (final item in groups) {
                  if (item.groupId == _selectedGroupId) {
                    group = item;
                    break;
                  }
                }
                return _groupContent(group, groups);
              },
            ),
    );
  }

  Widget _groupContent(GroupModel group, List<GroupModel> groups) {
    final groupId = group.groupId!;
    final isGroupCreator =
        group.createdByUid == FirebaseAuth.instance.currentUser?.uid;
    return Column(
      children: [
        if (groups.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: DropdownButtonFormField<String>(
              initialValue: groupId,
              decoration: const InputDecoration(
                labelText: 'Expense group',
                border: OutlineInputBorder(),
              ),
              items: groups
                  .map(
                    (item) => DropdownMenuItem(
                      value: item.groupId,
                      child: Text(item.name),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _selectedGroupId = value),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                group.name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        Expanded(
          child: StreamBuilder<List<GroupMemberModel>>(
            stream: _controller.watchMembers(groupId),
            builder: (context, memberSnapshot) {
              if (memberSnapshot.hasError) {
                return _errorState(
                  'Unable to load members: ${memberSnapshot.error}',
                );
              }
              if (!memberSnapshot.hasData) {
                return const Center(
                  child: CircularProgressIndicator(color: green),
                );
              }
              final members = memberSnapshot.data!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Group Members (${members.length})',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (isGroupCreator)
                          TextButton.icon(
                            onPressed: () => _addMember(groupId, members),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Add Member'),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 82,
                    child: members.isEmpty
                        ? const Center(
                            child: Text(
                              'No members yet. Add your first member.',
                              style: TextStyle(color: Colors.grey),
                            ),
                          )
                        : ListView.builder(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: members.length,
                            itemBuilder: (context, index) {
                              final member = members[index];
                              return GestureDetector(
                                onLongPress: isGroupCreator
                                    ? () => _deleteMember(groupId, member)
                                    : null,
                                child: Container(
                                  width: 75,
                                  margin: const EdgeInsets.only(right: 12),
                                  child: Column(
                                    children: [
                                      CircleAvatar(
                                        radius: 23,
                                        backgroundColor: green.withValues(
                                          alpha: 0.1,
                                        ),
                                        child: Icon(
                                          member.linkedUid == null
                                              ? Icons.person
                                              : Icons.sync,
                                          color: green,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        member.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  const Divider(height: 24),
                  Expanded(
                    child: _groupLedger(groupId, members, group.currency),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () =>
                            _addExpense(groupId, members, group.currency),
                        icon: const Icon(Icons.add),
                        label: const Text('Add Expense'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: green,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _groupLedger(
    String groupId,
    List<GroupMemberModel> members,
    String currency,
  ) {
    return StreamBuilder<List<ExpenseModel>>(
      stream: _controller.watchExpenses(groupId),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _errorState('Unable to load expenses: ${snapshot.error}');
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator(color: green));
        }
        final expenses = snapshot.data!;
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _controller.watchSettlements(groupId),
          builder: (context, settlementSnapshot) {
            if (settlementSnapshot.hasError) {
              return _errorState(
                'Unable to load settlements: ${settlementSnapshot.error}',
              );
            }
            if (!settlementSnapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(color: green),
              );
            }
            final settlements = settlementSnapshot.data!.docs
                .map((doc) => doc.data())
                .toList();
            final sections = <Widget>[];
            try {
              final groups = DebtSimplifier.grouped(
                expenses: expenses,
                members: members,
                settlements: settlements,
                groupCurrency: currency,
              );
              for (final group in groups.entries) {
                final suggestions = DebtSimplifier.simplifyMinor(
                  balances: group.value,
                  members: members,
                );
                sections.add(
                  ExpansionTile(
                    title: Text('${group.key} · Net balances'),
                    subtitle: const Text('Positive receives · negative pays'),
                    children: [
                      for (final member in members)
                        ListTile(
                          title: Text(member.name),
                          subtitle: Text(
                            decimal(group.value[member.memberId]!),
                          ),
                        ),
                    ],
                  ),
                );
                sections.add(
                  _settlementSuggestions(groupId, suggestions, group.key),
                );
              }
            } on Object {
              sections
                ..clear()
                ..add(
                  const Text(
                    'Check member identities, currencies and shares before settling.',
                  ),
                );
            }
            final header = <Widget>[
              if (expenses.any((e) => e.isPendingSync))
                const Text('Balances include pending expenses.'),
              ...sections,
              if (settlements.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(2, 14, 2, 8),
                  child: Text(
                    'Settlement history',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                ...settlements.map(
                  (settlement) => _settlementHistoryCard(settlement, currency),
                ),
              ],
              const Padding(
                padding: EdgeInsets.fromLTRB(2, 14, 2, 8),
                child: Text(
                  'Expenses',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              if (expenses.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'No expenses added yet',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                ),
            ];
            return ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: header.length + expenses.length,
              itemBuilder: (_, index) => index < header.length
                  ? header[index]
                  : _expenseCard(expenses[index - header.length]),
            );
          },
        );
      },
    );
  }

  Widget _settlementSuggestions(
    String groupId,
    List<SettlementSuggestion> suggestions,
    String currency,
  ) {
    return Card(
      margin: const EdgeInsets.only(top: 14),
      color: green.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Suggested settlements',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 6),
            if (suggestions.isEmpty)
              const Text(
                'Everyone is settled up.',
                style: TextStyle(color: Colors.black54),
              )
            else
              ...suggestions.map((suggestion) {
                final key =
                    '$groupId:$currency:${suggestion.fromMemberId}:'
                    '${suggestion.toMemberId}:${suggestion.amount}';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${suggestion.fromName} pays ${suggestion.toName}',
                  ),
                  subtitle: Text(
                    '$currency ${suggestion.amount.toStringAsFixed(2)}',
                  ),
                  trailing: IconButton(
                    tooltip: 'Record payment',
                    icon: _recordingSettlementKeys.contains(key)
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_circle_outline, color: green),
                    onPressed: _recordingSettlementKeys.contains(key)
                        ? null
                        : () => _recordSettlement(
                            groupId,
                            suggestion,
                            key,
                            currency,
                          ),
                  ),
                );
              }),
            if (suggestions.isNotEmpty)
              const Text(
                'Record a transfer after it has actually been paid.',
                style: TextStyle(fontSize: 11, color: Colors.black54),
              ),
          ],
        ),
      ),
    );
  }

  Widget _settlementHistoryCard(
    Map<String, dynamic> settlement,
    String groupCurrency,
  ) {
    final amount = (settlement['amount'] as num?)?.toDouble() ?? 0;
    final currency = settlement['currency']?.toString() ?? groupCurrency;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        dense: true,
        leading: const Icon(Icons.check_circle, color: green),
        title: Text(
          '${settlement['fromName'] ?? 'Member'} paid '
          '${settlement['toName'] ?? 'member'}',
        ),
        subtitle: Text(
          '$currency ${amount.toStringAsFixed(2)} · '
          '${settlement['paymentMethod'] ?? 'other'}',
        ),
      ),
    );
  }

  Future<void> _recordSettlement(
    String groupId,
    SettlementSuggestion suggestion,
    String key,
    String currency,
  ) async {
    var paymentMethod = 'cash';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Record settlement?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Confirm that ${suggestion.fromName} paid '
                '$currency ${suggestion.amount.toStringAsFixed(2)} to '
                '${suggestion.toName}.',
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: paymentMethod,
                decoration: const InputDecoration(
                  labelText: 'Payment method',
                  border: OutlineInputBorder(),
                ),
                items: const <DropdownMenuItem<String>>[
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(
                    value: 'bank_transfer',
                    child: Text('Bank transfer'),
                  ),
                  DropdownMenuItem(
                    value: 'easypaisa',
                    child: Text('Easypaisa'),
                  ),
                  DropdownMenuItem(value: 'jazzcash', child: Text('JazzCash')),
                  DropdownMenuItem(value: 'other', child: Text('Other')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => paymentMethod = value);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Record payment'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _recordingSettlementKeys.add(key));
    try {
      await _controller.recordSettlement(
        groupId,
        suggestion: suggestion,
        currency: currency,
        paymentMethod: paymentMethod,
      );
      _showMessage('Settlement recorded');
    } catch (error) {
      _showMessage('Could not record settlement: $error', isError: true);
    } finally {
      if (mounted) setState(() => _recordingSettlementKeys.remove(key));
    }
  }

  Widget _expenseCard(ExpenseModel expense) {
    final categoryLabel = switch (expense.category) {
      'food' => 'Food & dining',
      'rent' => 'Rent & housing',
      'transport' => 'Transport',
      'shopping' => 'Shopping',
      'utilities' => 'Utilities',
      'other' => 'Other',
      _ => 'Other',
    };
    final splitLabel = switch (expense.splitType) {
      'equal' => 'Equal split',
      'exact' => 'Exact split',
      'percentage' => 'Percentage split',
      _ => expense.splitType,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    expense.title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (expense.isPendingSync)
                  const Icon(Icons.cloud_upload_outlined, color: Colors.orange),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${expense.currency} ${expense.amount.toStringAsFixed(2)}',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: green,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (expense.category != null)
                  Chip(
                    label: Text(categoryLabel),
                    visualDensity: VisualDensity.compact,
                    side: BorderSide.none,
                  ),
                if (expense.date != null)
                  Chip(
                    label: Text(
                      '${expense.date!.day.toString().padLeft(2, '0')}/'
                      '${expense.date!.month.toString().padLeft(2, '0')}/'
                      '${expense.date!.year}',
                    ),
                    visualDensity: VisualDensity.compact,
                    side: BorderSide.none,
                  ),
                Chip(
                  label: Text(splitLabel),
                  visualDensity: VisualDensity.compact,
                  side: BorderSide.none,
                ),
              ],
            ),
            Text(
              'Paid by: ${expense.payerName}',
              style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
            ),
            const SizedBox(height: 8),
            const Text(
              'Participants:',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: expense.participants
                  .map(
                    (participant) => Chip(
                      label: Text(
                        '${participant.name} · '
                        '${expense.currency} '
                        '${participant.share.toStringAsFixed(2)}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      backgroundColor: green.withValues(alpha: 0.1),
                      side: BorderSide.none,
                      visualDensity: VisualDensity.compact,
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyGroups() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.groups_outlined, size: 56, color: green),
            const SizedBox(height: 12),
            const Text(
              'Create a group to keep shared expenses synced.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _createGroup,
              style: ElevatedButton.styleFrom(
                backgroundColor: green,
                foregroundColor: Colors.white,
              ),
              child: const Text('Create Group'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorState(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(message, textAlign: TextAlign.center),
      ),
    );
  }
}
