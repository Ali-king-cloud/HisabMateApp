enum Intent {
  unknown('Other / unclear'),
  lent('Money lent'),
  borrowed('Money borrowed'),
  received('Repayment received'),
  repaid('Debt repayment'),
  shared('Shared expense'),
  expense('Personal expense'),
  itemLent('Item lent'),
  itemBorrowed('Item borrowed');

  const Intent(this.label);
  final String label;
  bool get item => this == itemLent || this == itemBorrowed;
  bool get payment => this == received || this == repaid;
  bool get loan => this == lent || this == borrowed;
  String get direction =>
      [lent, itemLent, received].contains(this) ? 'lent' : 'borrowed';
}

class SmartDraft {
  SmartDraft(this.source, this.language, this.date, this.currency);
  final String source, language;
  DateTime date;
  DateTime? due;
  bool unresolved = false, reminder = false, blocked = false, duplicate = false;
  String person = '', item = '', currency, category = 'Other';
  Intent intent = Intent.unknown;
  int? minor;
  int quantity = 1;
  List<String> people = [];
  final reasons = <String>[];
  int? relatedTo;
  Intent? suggestion;
  String? alias;
  bool get personal => intent == Intent.expense;
  int get confidence {
    if (blocked) return 0;
    final value = intent.item ? item.isNotEmpty : minor != null;
    final who = personal
        ? category != 'Other'
        : intent == Intent.shared
        ? people.isNotEmpty
        : person.isNotEmpty;
    return (intent == Intent.unknown ? 0 : 40) +
        (value ? 30 : 0) +
        (who ? 20 : 0) +
        (unresolved ? 0 : 10);
  }

  String? get question {
    if (blocked) {
      return 'This may be unpaid or planned. Describe a completed transaction to continue.';
    }
    if (intent == Intent.unknown) return 'What was this payment for?';
    if (personal && category.trim().isEmpty) return 'Which category?';
    if (!personal && intent != Intent.shared && person.trim().isEmpty) {
      return 'Who was involved?';
    }
    if (intent.item && item.trim().isEmpty) return 'Which item?';
    if (intent.item && (quantity < 1 || quantity > 999999)) {
      return 'How many items? Enter a positive whole number up to 999999.';
    }
    if (!intent.item && minor == null) {
      return 'Enter one positive amount with up to two decimals.';
    }
    if (!intent.item && !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      return 'Check the currency.';
    }
    if (unresolved) return 'Choose the exact date to clarify the timing.';
    if (due?.isBefore(DateTime(date.year, date.month, date.day)) == true) {
      return 'Check the due date.';
    }
    return null;
  }
}
