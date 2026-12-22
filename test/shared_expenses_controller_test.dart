import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/controllers/shared_expenses_controller.dart';
import 'package:hisabmateapp/models/group_member_model.dart';

void main() {
  group('SharedExpensesController', () {
    test('rejects empty group and member names', () {
      final controller = SharedExpensesController();

      expect(() => controller.createGroup(' '), throwsArgumentError);
      expect(() => controller.addMember('group-id', ' '), throwsArgumentError);
    });

    test('creates an equal split expense for selected participants', () {
      final controller = SharedExpensesController();
      const payer = GroupMemberModel(memberId: 'sara', name: 'Sara');
      const participants = <GroupMemberModel>[
        GroupMemberModel(memberId: 'sara', name: 'Sara'),
        GroupMemberModel(memberId: 'ali', name: 'Ali'),
        GroupMemberModel(memberId: 'noor', name: 'Noor'),
      ];

      final expense = controller.createExpense(
        title: 'Dinner',
        amount: 90,
        payer: payer,
        participants: participants,
      );

      expect(expense.title, 'Dinner');
      expect(expense.payerName, 'Sara');
      expect(expense.payerMemberId, 'sara');
      expect(expense.amount, 90);
      expect(
        expense.participants.map((participant) => participant.share),
        everyElement(30),
      );
      expect(
        expense.participants.map((participant) => participant.memberId),
        <String?>['sara', 'ali', 'noor'],
      );
    });

    test('supports exact and percentage splits with cent-accurate totals', () {
      final controller = SharedExpensesController();
      const payer = GroupMemberModel(memberId: 'sara', name: 'Sara');
      const participants = <GroupMemberModel>[
        GroupMemberModel(memberId: 'sara', name: 'Sara'),
        GroupMemberModel(memberId: 'ali', name: 'Ali'),
        GroupMemberModel(memberId: 'noor', name: 'Noor'),
      ];

      final exact = controller.createExpense(
        title: 'Dinner',
        amount: 10,
        payer: payer,
        participants: participants,
        splitType: 'exact',
        splitValues: const <String, double>{
          'sara': 5,
          'ali': 3,
          'noor': 2,
        },
      );
      final percentage = controller.createExpense(
        title: 'Dinner',
        amount: 10,
        payer: payer,
        participants: participants,
        splitType: 'percentage',
        splitValues: const <String, double>{
          'sara': 50,
          'ali': 30,
          'noor': 20,
        },
      );

      expect(exact.splitType, 'exact');
      expect(
        exact.participants.map((participant) => participant.share),
        <double>[5, 3, 2],
      );
      expect(
        percentage.participants.map((participant) => participant.share),
        <double>[5, 3, 2],
      );
    });

    test('distributes equal-split remainder cents without losing money', () {
      final controller = SharedExpensesController();
      const participants = <GroupMemberModel>[
        GroupMemberModel(memberId: 'sara', name: 'Sara'),
        GroupMemberModel(memberId: 'ali', name: 'Ali'),
        GroupMemberModel(memberId: 'noor', name: 'Noor'),
      ];

      final expense = controller.createExpense(
        title: 'Coffee',
        amount: 10,
        payer: participants.first,
        participants: participants,
      );
      final shares = expense.participants
          .map((participant) => participant.share)
          .toList();

      expect(shares, <double>[3.34, 3.33, 3.33]);
      expect(shares.fold<double>(0, (sum, share) => sum + share), 10);
    });

    test('rejects custom splits that do not equal the expense total', () {
      final controller = SharedExpensesController();
      const participants = <GroupMemberModel>[
        GroupMemberModel(memberId: 'sara', name: 'Sara'),
        GroupMemberModel(memberId: 'ali', name: 'Ali'),
      ];

      expect(
        () => controller.createExpense(
          title: 'Dinner',
          amount: 10,
          payer: participants.first,
          participants: participants,
          splitType: 'exact',
          splitValues: const <String, double>{'sara': 6, 'ali': 3},
        ),
        throwsArgumentError,
      );
      expect(
        () => controller.createExpense(
          title: 'Dinner',
          amount: 10,
          payer: participants.first,
          participants: participants,
          splitType: 'percentage',
          splitValues: const <String, double>{'sara': 60, 'ali': 30},
        ),
        throwsArgumentError,
      );
    });

    test('requires at least one expense participant', () {
      final controller = SharedExpensesController();

      expect(
        () => controller.createExpense(
          title: 'Dinner',
          amount: 90,
          payer: const GroupMemberModel(name: 'Sara'),
          participants: const <GroupMemberModel>[],
        ),
        throwsArgumentError,
      );
    });
  });
}
