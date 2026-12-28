import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/controllers/smart_entry_controller.dart';
import 'package:hisabmateapp/database/assistant_repository.dart';
import 'package:hisabmateapp/database/local_database.dart';
import 'package:hisabmateapp/models/borrowed_item_model.dart';
import 'package:hisabmateapp/models/debt_model.dart';
import 'package:hisabmateapp/models/friendship_model.dart';
import 'package:hisabmateapp/models/group_member_model.dart';
import 'package:hisabmateapp/models/group_model.dart';
import 'package:hisabmateapp/models/smart_transaction_draft.dart';

class _Records implements AssistantRepository {
  @override
  String get uid => 'owner';
  final auth = StreamController<String?>.broadcast(sync: true);
  final queue = StreamController<List<PendingWrite>>.broadcast(sync: true);
  final loans = StreamController<List<DebtModel>>.broadcast(sync: true);
  final circles = StreamController<List<GroupModel>>.broadcast(sync: true);
  final people = StreamController<List<FriendshipModel>>.broadcast(sync: true);
  final things = StreamController<List<BorrowedItemModel>>.broadcast(
    sync: true,
  );
  final participants = StreamController<List<GroupMemberModel>>.broadcast(
    sync: true,
  );
  int count = 0;
  @override
  Stream<String?> accounts() => auth.stream;
  @override
  Stream<List<PendingWrite>> pending() => queue.stream;
  @override
  Stream<List<DebtModel>> debts() {
    count++;
    return loans.stream;
  }

  @override
  Stream<List<GroupModel>> groups() => circles.stream;
  @override
  Stream<List<FriendshipModel>> friendships() => people.stream;
  @override
  Stream<List<BorrowedItemModel>> items() => things.stream;
  @override
  Stream<List<GroupMemberModel>> members(String group) => participants.stream;
  @override
  Future<Map<String, String>> aliases() async => {'a': 'Ali'};
  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);

  List<String> get active => [
    if (loans.hasListener) 'debts',
    if (circles.hasListener) 'groups',
    if (people.hasListener) 'contacts',
    if (things.hasListener) 'items',
    if (participants.hasListener) 'members',
  ];
}

void main() {
  late _Records records;
  late SmartEntryController c;
  setUp(() {
    records = _Records();
    c = SmartEntryController('PKR', repository: records)..watchRecords();
  });
  tearDown(() {
    c.onClose();
    expect(records.active, isEmpty);
    expect(records.auth.hasListener || records.queue.hasListener, isFalse);
  });
  test(
    'no eager remote reads, only the relevant query stream stays attached',
    () async {
      expect(records.active, isEmpty);
      expect(records.auth.hasListener && records.queue.hasListener, isTrue);
      await c.reviewInput('Pending sync', online: true);
      expect(records.active, isEmpty);
      await c.reviewInput('My groups', online: true);
      expect(records.active, ['groups']);
      await c.reviewInput('Show borrowed items', online: true);
      expect(records.active, ['items']);
      await c.reviewInput('Who owes me?', online: true);
      c.syncRecords();
      expect(records.count, 1);
      expect(records.active, ['debts']);
      records.loans.add(const [
        DebtModel(
          direction: 'lent',
          personName: 'Ali',
          title: 'Loan',
          totalAmount: 20,
        ),
      ]);
      expect(c.answer!.lines.first, contains('20.00'));
      records.loans.addError(StateError('unavailable'));
      expect(c.answer!.lines.first, contains('unavailable'));
      expect(records.active, isEmpty);
      c.inputChanged();
      expect(c.answer, isNull);
    },
  );
  test(
    'intent edits switch streams and account change clears all state',
    () async {
      await c.reviewInput('I spent 300 on petrol', online: false);
      expect(records.active, isEmpty);
      final r = c.reviews.single;
      r.d.intent = Intent.lent;
      c.syncRecords();
      expect(records.active, ['debts', 'contacts']);
      r.d.intent = Intent.shared;
      c.syncRecords();
      c.selectGroup(r, 'one');
      expect(records.active, ['groups', 'members']);
      r.d.intent = Intent.expense;
      c.syncRecords();
      expect(records.active, isEmpty);
      expect(c.memory.aliases, isNotEmpty);
      records.auth.add('someone else');
      expect(c.expired, isTrue);
      expect(c.memory.aliases, isEmpty);
      expect(c.reviews, isEmpty);
      expect(records.queue.hasListener, isFalse);
      await c.reviewInput('Who owes me?', online: true);
      expect(c.answer, isNull);
    },
  );
}
