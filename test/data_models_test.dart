import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/models/borrowed_item_model.dart';
import 'package:hisabmateapp/models/debt_model.dart';
import 'package:hisabmateapp/models/expense_model.dart';
import 'package:hisabmateapp/models/friendship_model.dart';
import 'package:hisabmateapp/models/member_split_model.dart';
import 'package:hisabmateapp/models/user_directory_model.dart';
import 'package:hisabmateapp/models/user_profile_model.dart';

void main() {
  test('DebtModel restores date fields saved in the SQLite outbox', () {
    final debt = DebtModel.fromMap(<String, dynamic>{
      'direction': 'lent',
      'personName': 'Sara',
      'title': 'Rent',
      'totalAmount': 2500,
      'paidAmount': 500,
      'issuedDate': '2026-12-01T10:00:00.000Z',
      'dueDate': '2026-12-15T10:00:00.000Z',
    });

    expect(debt.remainingAmount, 2000);
    expect(debt.issuedDate, DateTime.utc(2026, 12, 1, 10));
    expect(debt.dueDate, DateTime.utc(2026, 12, 15, 10));
  });

  test('BorrowedItemModel reads typed dates and defaults', () {
    final item = BorrowedItemModel.fromMap(<String, dynamic>{
      'itemName': 'Projector',
      'personName': 'Ali',
      'direction': 'lent',
      'borrowedDate': '2026-12-01T00:00:00.000Z',
    });

    expect(item.itemName, 'Projector');
    expect(item.quantity, 1);
    expect(item.borrowedDate, DateTime.utc(2026, 12, 1));
  });

  test(
    'ExpenseModel restores typed participant splits from persisted data',
    () {
      final expense = ExpenseModel.fromMap(<String, dynamic>{
        'title': 'Dinner',
        'amount': 90,
        'payerName': 'Sara',
        'date': '2026-12-01T00:00:00.000Z',
        'participants': <Map<String, dynamic>>[
          <String, dynamic>{'memberId': 'ali', 'name': 'Ali', 'share': 45},
          <String, dynamic>{'memberId': 'sara', 'name': 'Sara', 'share': 45},
        ],
      });

      expect(expense.date, DateTime.utc(2026, 12, 1));
      expect(expense.participants, hasLength(2));
      expect(expense.participants.first, isA<MemberSplitModel>());
      expect(expense.participants.first.share, 45);
    },
  );

  test('expense serialization exposes participant IDs for notifications', () {
    const expense = ExpenseModel(
      title: 'Dinner',
      amount: 90,
      payerName: 'Sara',
      participants: <MemberSplitModel>[
        MemberSplitModel(memberId: 'manual-member', name: 'Ali', share: 90),
        MemberSplitModel(name: 'Legacy member', share: 0),
      ],
    );

    expect(
      expense.toMap()['participantMemberIds'],
      <String>['manual-member'],
    );
  });

  test('partial profile updates do not overwrite stored summaries', () {
    final update = UserProfileModel(
      uid: 'user-id',
      displayName: 'Sara',
      authProviders: const <String>['password'],
    ).toMap();

    expect(update, containsPair('displayName', 'Sara'));
    expect(update.containsKey('summary'), isFalse);
    expect(update.containsKey('notificationPrefs'), isFalse);
    expect(update.containsKey('fcmTokens'), isFalse);
  });

  test('friendship IDs are stable and cannot represent self-friendship', () {
    expect(
      FriendshipModel.documentIdFor('user-a', 'user-b'),
      FriendshipModel.documentIdFor('user-b', 'user-a'),
    );
    expect(
      FriendshipModel.documentIdFor('a', 'bc'),
      isNot(FriendshipModel.documentIdFor('ab', 'c')),
    );
    expect(
      () => FriendshipModel.documentIdFor('user-a', 'user-a'),
      throwsArgumentError,
    );
  });

  test('directory model contains only the fields used for friend lookup', () {
    final profile = UserDirectoryModel.fromMap(<String, dynamic>{
      'uid': 'user-a',
      'displayName': 'Sara Ali',
      'nameLower': 'sara ali',
      'photoUrl': 'https://example.invalid/avatar.png',
    });

    expect(profile.displayName, 'Sara Ali');
    expect(profile.nameLower, 'sara ali');
    expect(
      profile.toMap().keys,
      unorderedEquals(['uid', 'displayName', 'nameLower', 'photoUrl']),
    );
    expect(profile.toMap(), isNot(contains('email')));
  });

  test('friendship only reveals the other member to participants', () {
    const friendship = FriendshipModel(
      friendshipId: 'relation',
      fromUid: 'user-a',
      toUid: 'user-b',
      memberUids: <String>['user-a', 'user-b'],
      status: 'accepted',
      fromDisplayName: 'Sara',
      toDisplayName: 'Ali',
    );

    expect(friendship.otherUid('user-a'), 'user-b');
    expect(friendship.displayNameFor('user-b'), 'Ali');
    expect(() => friendship.otherUid('user-c'), throwsArgumentError);
  });
}
