class SharedExpensesController {
  final List<String> members = [];
  final List<Map<String, dynamic>> expenses = [];

  bool addMember(String name) {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty ||
        members.any(
          (member) => member.toLowerCase() == trimmedName.toLowerCase(),
        )) {
      return false;
    }

    members.add(trimmedName);
    return true;
  }

  String removeMemberAt(int index) {
    return members.removeAt(index);
  }

  void addExpense(Map<String, dynamic> expense) {
    expenses.insert(0, expense);
  }

  Map<String, dynamic> createExpense({
    required String title,
    required double amount,
    required String payer,
    required Set<String> participants,
  }) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty || amount <= 0 || payer.trim().isEmpty) {
      throw ArgumentError('A title, positive amount, and payer are required.');
    }
    if (participants.isEmpty) {
      throw ArgumentError('At least one participant is required.');
    }

    final share = amount / participants.length;
    return <String, dynamic>{
      'title': cleanTitle,
      'amount': amount,
      'payer': payer,
      'participants': participants
          .map((member) => <String, dynamic>{'name': member, 'share': share})
          .toList(),
      'date': DateTime.now().toIso8601String(),
    };
  }
}
