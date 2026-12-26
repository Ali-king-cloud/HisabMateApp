import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class DemoModeScreen extends StatefulWidget {
  const DemoModeScreen({super.key});

  @override
  State<DemoModeScreen> createState() => _DemoModeScreenState();
}

class _DemoModeScreenState extends State<DemoModeScreen> {
  static const _green = Color(0xFF079F78);
  static const _red = Color(0xFFE94349);
  static const _purple = Color(0xFF4846B9);
  static const _orange = Color(0xFFF39A22);

  int _selectedTab = 0;
  final List<_DemoExpense> _expenses = [
    _DemoExpense(
      title: 'Dinner at Monal',
      amount: 6400,
      category: 'Food & dining',
      date: 'Today',
      icon: Icons.restaurant,
      color: _orange,
    ),
    _DemoExpense(
      title: 'Grocery run',
      amount: 3850,
      category: 'Groceries',
      date: 'Yesterday',
      icon: Icons.shopping_basket_outlined,
      color: _green,
    ),
    _DemoExpense(
      title: 'Weekend trip',
      amount: 12000,
      category: 'Travel',
      date: 'Jun 12',
      icon: Icons.directions_car_outlined,
      color: _purple,
    ),
  ];
  final List<_DemoDebt> _debts = [
    _DemoDebt(
      person: 'Hamza Khan',
      title: 'Concert tickets',
      amount: 4500,
      paid: 1500,
      direction: 'lent',
      due: 'Due Jun 28',
    ),
    _DemoDebt(
      person: 'Sara Ahmed',
      title: 'Weekend getaway',
      amount: 8000,
      paid: 0,
      direction: 'lent',
      due: 'Due Jul 02',
    ),
    _DemoDebt(
      person: 'Usman Ali',
      title: 'Dinner split',
      amount: 3200,
      paid: 1200,
      direction: 'borrowed',
      due: 'Due Jun 25',
    ),
  ];
  final List<_DemoItem> _items = [
    _DemoItem(
      name: 'Power bank',
      person: 'Borrowed from Sara',
      icon: Icons.battery_charging_full,
      due: 'Return by Jun 24',
    ),
    _DemoItem(
      name: 'The Pragmatic Programmer',
      person: 'Lent to Hamza',
      icon: Icons.menu_book_outlined,
      due: 'Return by Jun 30',
    ),
    _DemoItem(
      name: 'Camping tent',
      person: 'Borrowed from Usman',
      icon: Icons.park_outlined,
      due: 'Return by Jul 05',
    ),
  ];

  double get _toReceive => _debts
      .where((debt) => debt.direction == 'lent')
      .fold(0.0, (total, debt) => total + debt.remaining);

  double get _toPay => _debts
      .where((debt) => debt.direction == 'borrowed')
      .fold(0.0, (total, debt) => total + debt.remaining);

  String _money(num amount) {
    final value = amount.toDouble();
    final fixed = value == value.truncateToDouble()
        ? value.toInt().toString()
        : value.toStringAsFixed(2);
    final parts = fixed.split('.');
    final whole = parts.first.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (match) => '${match[1]},',
    );
    final formatted = parts.length == 1 ? whole : '$whole.${parts[1]}';
    return 'PKR $formatted';
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'Overview',
      'Shared bills',
      'Debt tracker',
      'Borrowed items',
    ];
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        title: Row(
          children: [
            const Icon(Icons.account_balance_wallet, color: _green, size: 25),
            const SizedBox(width: 8),
            Text(
              titles[_selectedTab],
              style: const TextStyle(
                color: Color(0xFF1E293B),
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: _showResetDialog,
            icon: const Icon(Icons.restart_alt, size: 18),
            label: const Text('Reset'),
          ),
          IconButton(
            tooltip: 'Exit demo',
            onPressed: () => Get.offAllNamed('/login'),
            icon: const Icon(Icons.logout, color: Color(0xFF64748B)),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: const Color(0xFFE8F7F1),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: const Row(
              children: [
                Icon(Icons.auto_awesome, color: _green, size: 17),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'DEMO MODE  ·  Sample data only; changes are not saved',
                    style: TextStyle(
                      color: Color(0xFF08785D),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _selectedTab,
              children: [
                _buildOverview(),
                _buildBills(),
                _buildDebts(),
                _buildItems(),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: _selectedTab < 2
          ? FloatingActionButton.extended(
              onPressed: _showAddExpenseDialog,
              backgroundColor: _green,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Add expense'),
            )
          : null,
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedTab,
        onTap: (index) => setState(() => _selectedTab = index),
        type: BottomNavigationBarType.fixed,
        selectedItemColor: _green,
        unselectedItemColor: const Color(0xFF94A3B8),
        backgroundColor: Colors.white,
        selectedFontSize: 11,
        unselectedFontSize: 11,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.space_dashboard_outlined),
            activeIcon: Icon(Icons.space_dashboard),
            label: 'Overview',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.receipt_long_outlined),
            activeIcon: Icon(Icons.receipt_long),
            label: 'Bills',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.swap_horiz),
            label: 'Debts',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.inventory_2_outlined),
            label: 'Items',
          ),
        ],
      ),
    );
  }

  Widget _buildOverview() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 88),
      children: [
        const Text(
          'Hello, Ayesha 👋',
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.bold,
            color: Color(0xFF1E293B),
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Your money, shared clearly.',
          style: TextStyle(color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: _balanceCard(
                title: 'To receive',
                amount: _money(_toReceive),
                icon: Icons.arrow_downward,
                color: _green,
                onTap: () => setState(() => _selectedTab = 2),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _balanceCard(
                title: 'To pay',
                amount: _money(_toPay),
                icon: Icons.arrow_upward,
                color: _red,
                onTap: () => setState(() => _selectedTab = 2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        _sectionTitle('Explore HisabMate', trailing: '4 features'),
        const SizedBox(height: 10),
        Row(
          children: [
            _quickAction('Shared bills', Icons.groups_outlined, _green, 1),
            const SizedBox(width: 9),
            _quickAction('Debt tracker', Icons.payments_outlined, _purple, 2),
            const SizedBox(width: 9),
            _quickAction('Items', Icons.inventory_2_outlined, _orange, 3),
          ],
        ),
        const SizedBox(height: 23),
        _sectionTitle('Recent activity', trailing: 'Latest updates'),
        const SizedBox(height: 8),
        ..._expenses.take(3).map(_expenseTile),
        const SizedBox(height: 8),
        _infoCard(
          icon: Icons.people_alt_outlined,
          title: 'Made for sharing',
          subtitle: 'Keep group bills, repayments, and borrowed items together.',
          color: _purple,
        ),
      ],
    );
  }

  Widget _buildBills() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 88),
      children: [
        const Text(
          'Split everyday costs with your people.',
          style: TextStyle(color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 16),
        _infoCard(
          icon: Icons.groups_outlined,
          title: '${_expenses.length} shared expenses',
          subtitle: 'Sample group: Islamabad Weekend Crew',
          color: _green,
        ),
        const SizedBox(height: 14),
        ..._expenses.map(_expenseTile),
      ],
    );
  }

  Widget _buildDebts() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      children: [
        const Text(
          'Track money lent and borrowed.',
          style: TextStyle(color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _balanceCard(
                title: 'People owe you',
                amount: _money(_toReceive),
                icon: Icons.call_received,
                color: _green,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _balanceCard(
                title: 'You owe',
                amount: _money(_toPay),
                icon: Icons.call_made,
                color: _red,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        ..._debts.map(_debtTile),
      ],
    );
  }

  Widget _buildItems() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      children: [
        const Text(
          'Remember what you lend and borrow.',
          style: TextStyle(color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 16),
        _infoCard(
          icon: Icons.inventory_2_outlined,
          title: '${_items.where((item) => !item.returned).length} items to track',
          subtitle: 'Mark an item returned to update its status.',
          color: _orange,
        ),
        const SizedBox(height: 14),
        ..._items.map(_itemTile),
      ],
    );
  }

  Widget _balanceCard({
    required String title,
    required String amount,
    required IconData icon,
    required Color color,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.035),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                amount,
                style: TextStyle(
                  color: color,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quickAction(String title, IconData icon, Color color, int tab) {
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedTab = tab),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, {required String trailing}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        Text(
          trailing,
          style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
        ),
      ],
    );
  }

  Widget _infoCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.1),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _expenseTile(_DemoExpense expense) {
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: expense.color.withValues(alpha: 0.1),
            child: Icon(expense.icon, color: expense.color, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  expense.title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  '${expense.category} · ${expense.date}',
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _money(expense.amount),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _debtTile(_DemoDebt debt) {
    final color = debt.direction == 'lent' ? _green : _red;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.1),
                child: Text(
                  debt.person.substring(0, 1),
                  style: TextStyle(color: color, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      debt.person,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${debt.title} · ${debt.due}',
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                _money(debt.remaining),
                style: TextStyle(color: color, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: debt.amount == 0 ? 1 : debt.paid / debt.amount,
            backgroundColor: const Color(0xFFE2E8F0),
            color: color,
            minHeight: 5,
            borderRadius: BorderRadius.circular(5),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_money(debt.paid)} paid of ${_money(debt.amount)}',
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 11,
                  ),
                ),
              ),
              if (debt.remaining > 0)
                TextButton(
                  onPressed: () => _showPaymentDialog(debt),
                  child: const Text('Record payment'),
                )
              else
                const Text(
                  'Settled',
                  style: TextStyle(
                    color: _green,
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _itemTile(_DemoItem item) {
    final done = item.returned;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: _orange.withValues(alpha: 0.1),
            child: Icon(item.icon, color: _orange, size: 20),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  done ? 'Returned' : '${item.person} · ${item.due}',
                  style: TextStyle(
                    color: done ? _green : const Color(0xFF64748B),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: done ? 'Mark as not returned' : 'Mark as returned',
            onPressed: () => setState(() => item.returned = !item.returned),
            icon: Icon(
              done ? Icons.undo : Icons.check_circle_outline,
              color: done ? _green : _orange,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddExpenseDialog() async {
    final expense = await showDialog<_DemoExpense>(
      context: context,
      builder: (_) => const _DemoAddExpenseDialog(),
    );
    if (expense == null || !mounted) return;
    setState(() => _expenses.insert(0, expense));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Demo expense added locally.')),
      );
  }

  Future<void> _showPaymentDialog(_DemoDebt debt) async {
    final amount = await showDialog<double>(
      context: context,
      builder: (_) => _DemoPaymentDialog(
        person: debt.person,
        remaining: debt.remaining,
        formattedRemaining: _money(debt.remaining),
      ),
    );
    if (amount == null || !mounted) return;
    setState(() => debt.paid += amount);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Payment recorded in demo mode.')),
      );
  }

  Future<void> _showResetDialog() async {
    final reset = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset demo data?'),
        content: const Text(
          'This restores the original sample expenses, debts, and items.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset demo'),
          ),
        ],
      ),
    );
    if (reset == true && mounted) {
      setState(() {
        _expenses
          ..clear()
          ..addAll(_initialExpenses());
        _debts
          ..clear()
          ..addAll(_initialDebts());
        _items
          ..clear()
          ..addAll(_initialItems());
      });
    }
  }

  List<_DemoExpense> _initialExpenses() => [
    _DemoExpense(
      title: 'Dinner at Monal',
      amount: 6400,
      category: 'Food & dining',
      date: 'Today',
      icon: Icons.restaurant,
      color: _orange,
    ),
    _DemoExpense(
      title: 'Grocery run',
      amount: 3850,
      category: 'Groceries',
      date: 'Yesterday',
      icon: Icons.shopping_basket_outlined,
      color: _green,
    ),
    _DemoExpense(
      title: 'Weekend trip',
      amount: 12000,
      category: 'Travel',
      date: 'Jun 12',
      icon: Icons.directions_car_outlined,
      color: _purple,
    ),
  ];

  List<_DemoDebt> _initialDebts() => [
    _DemoDebt(
      person: 'Hamza Khan',
      title: 'Concert tickets',
      amount: 4500,
      paid: 1500,
      direction: 'lent',
      due: 'Due Jun 28',
    ),
    _DemoDebt(
      person: 'Sara Ahmed',
      title: 'Weekend getaway',
      amount: 8000,
      paid: 0,
      direction: 'lent',
      due: 'Due Jul 02',
    ),
    _DemoDebt(
      person: 'Usman Ali',
      title: 'Dinner split',
      amount: 3200,
      paid: 1200,
      direction: 'borrowed',
      due: 'Due Jun 25',
    ),
  ];

  List<_DemoItem> _initialItems() => [
    _DemoItem(
      name: 'Power bank',
      person: 'Borrowed from Sara',
      icon: Icons.battery_charging_full,
      due: 'Return by Jun 24',
    ),
    _DemoItem(
      name: 'The Pragmatic Programmer',
      person: 'Lent to Hamza',
      icon: Icons.menu_book_outlined,
      due: 'Return by Jun 30',
    ),
    _DemoItem(
      name: 'Camping tent',
      person: 'Borrowed from Usman',
      icon: Icons.park_outlined,
      due: 'Return by Jul 05',
    ),
  ];
}

class _DemoExpense {
  const _DemoExpense({
    required this.title,
    required this.amount,
    required this.category,
    required this.date,
    required this.icon,
    required this.color,
  });

  final String title;
  final double amount;
  final String category;
  final String date;
  final IconData icon;
  final Color color;
}

class _DemoDebt {
  _DemoDebt({
    required this.person,
    required this.title,
    required this.amount,
    required this.paid,
    required this.direction,
    required this.due,
  });

  final String person;
  final String title;
  final double amount;
  double paid;
  final String direction;
  final String due;

  double get remaining => (amount - paid).clamp(0, amount).toDouble();
}

class _DemoAddExpenseDialog extends StatefulWidget {
  const _DemoAddExpenseDialog();

  @override
  State<_DemoAddExpenseDialog> createState() => _DemoAddExpenseDialogState();
}

class _DemoAddExpenseDialogState extends State<_DemoAddExpenseDialog> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _amountController = TextEditingController();

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final parsed = double.parse(
      _amountController.text.replaceAll(',', '').trim(),
    );
    Navigator.pop(
      context,
      _DemoExpense(
        title: _titleController.text.trim(),
        amount: parsed,
        category: 'Shared expense',
        date: 'Just now',
        icon: Icons.receipt_long,
        color: _DemoModeScreenState._green,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a shared expense'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _titleController,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'What was it for?'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter an expense name'
                  : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Total amount',
                prefixText: 'PKR ',
              ),
              validator: (value) {
                final cleaned = (value ?? '').replaceAll(',', '').trim();
                final amount = double.tryParse(cleaned);
                return amount == null || amount <= 0
                    ? 'Enter an amount greater than zero'
                    : null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add expense')),
      ],
    );
  }
}

class _DemoPaymentDialog extends StatefulWidget {
  final String person;
  final double remaining;
  final String formattedRemaining;

  const _DemoPaymentDialog({
    required this.person,
    required this.remaining,
    required this.formattedRemaining,
  });

  @override
  State<_DemoPaymentDialog> createState() => _DemoPaymentDialogState();
}

class _DemoPaymentDialogState extends State<_DemoPaymentDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.remaining == widget.remaining.truncateToDouble()
          ? widget.remaining.toStringAsFixed(0)
          : widget.remaining.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final entered = double.parse(_controller.text.replaceAll(',', '').trim());
    Navigator.pop(context, entered);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Record payment from ${widget.person}'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Payment amount',
            prefixText: 'PKR ',
            helperText: 'Remaining: ${widget.formattedRemaining}',
          ),
          validator: (value) {
            final cleaned = (value ?? '').replaceAll(',', '').trim();
            final entered = double.tryParse(cleaned);
            if (entered == null ||
                entered <= 0 ||
                entered > widget.remaining) {
              return 'Enter an amount up to ${widget.formattedRemaining}.';
            }
            return null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save payment')),
      ],
    );
  }
}

class _DemoItem {
  _DemoItem({
    required this.name,
    required this.person,
    required this.icon,
    required this.due,
  });

  final String name;
  final String person;
  final IconData icon;
  final String due;
  bool returned = false;
}
