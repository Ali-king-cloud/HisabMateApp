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
