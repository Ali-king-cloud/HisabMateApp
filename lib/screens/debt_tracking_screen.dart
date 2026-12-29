import '../database/local_database.dart';
import '../services/ledger.dart';
import '../widgets/finance_dialogs.dart' show confirmAction;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/debt_controller.dart';
import '../models/debt_model.dart';
import '../services/money.dart';

/// Tracks money lent ("Udhaar Diya") and borrowed ("Udhaar Liya"),
/// including full and partial installment repayments ("Qiston Mein Wapsi").
class DebtTrackingScreen extends StatefulWidget {
  final String initialFilter;
  final bool showBackButton;

  const DebtTrackingScreen({
    super.key,
    this.initialFilter = 'all',
    this.showBackButton = true,
  });

  @override
  State<DebtTrackingScreen> createState() => _DebtTrackingScreenState();
}

class _DebtTrackingScreenState extends State<DebtTrackingScreen> {
  static const Color green = Color(0xFF079F78);
  static const Color red = Color(0xFFE94349);
  static const Color amber = Color(0xFFF39A22);
  static const Color indigo = Color(0xFF4846B9);

  final DebtController _debtController = Get.find<DebtController>();
  final TextEditingController _searchController = TextEditingController();

  late String _selectedFilter;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _selectedFilter = widget.initialFilter;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _formatAmount(num? value, {String currency = 'PKR'}) {
    final amount = (value ?? 0).toDouble();
    final isWhole = amount == amount.truncateToDouble();
    final fixed = isWhole
        ? amount.toInt().toString()
        : amount.toStringAsFixed(2);
    final parts = fixed.split('.');
    final intPart = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (match) => '${match[1]},',
    );
    final formatted = parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
    return '$currency $formatted';
  }

  String _formatDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${date.day.toString().padLeft(2, '0')} ${months[date.month - 1]} ${date.year}';
  }

  DateTime? _readTimestamp(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  bool _isOverdue(DebtModel debt) {
    final remaining = debt.remainingAmount ?? 0.0;
    if (remaining <= 0) return false;
    final dueDate = debt.dueDate;
    if (dueDate == null) return false;
    final today = DateTime.now();
    final todayStart = DateTime(today.year, today.month, today.day);
    final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
    return dueDay.isBefore(todayStart);
  }

  String _effectiveStatus(DebtModel debt) {
    final remaining = debt.remainingAmount ?? 0.0;
    final paid = debt.paidAmount;
    if (remaining <= 0) return 'Paid';
    if (_isOverdue(debt)) return 'Overdue';
    if (paid > 0) return 'Partial';
    return 'Pending';
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'Paid':
        return green;
      case 'Overdue':
        return red;
      case 'Partial':
        return indigo;
      default:
        return amber;
    }
  }

  void _showSnackBar(String message, {Color backgroundColor = green}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: backgroundColor),
    );
  }

  Future<void> _showAddDebtSheet() async {
    final formKey = GlobalKey<FormState>();
    final personController = TextEditingController();
    final titleController = TextEditingController();
    final amountController = TextEditingController();
    final contactController = TextEditingController();
    final notesController = TextEditingController();

    final owner = FirebaseAuth.instance.currentUser?.uid;
    WriteIdentity? operation;
    String currency = 'PKR';
    String direction = _selectedFilter == 'borrowed' ? 'borrowed' : 'lent';
    DateTime? dueDate;
    bool isSaving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Add Debt Record',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Record money lent (Udhaar Diya) or borrowed (Udhaar Liya).',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _directionOption(
                              label: 'I Lent (Diya)',
                              icon: Icons.arrow_upward_rounded,
                              color: green,
                              selected: direction == 'lent',
                              onTap: () =>
                                  setModalState(() => direction = 'lent'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _directionOption(
                              label: 'I Borrowed (Liya)',
                              icon: Icons.arrow_downward_rounded,
                              color: red,
                              selected: direction == 'borrowed',
                              onTap: () =>
                                  setModalState(() => direction = 'borrowed'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: personController,
                        textCapitalization: TextCapitalization.words,
                        decoration: _inputDecoration(
                          label: direction == 'lent'
                              ? 'Borrower Name'
                              : 'Lender Name',
                          hint: 'e.g. Ali, Bilal',
                          icon: Icons.person_outline,
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please enter person name';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: titleController,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: _inputDecoration(
                          label: 'Reason / Title',
                          hint: 'e.g. Hostel Rent, Emergency Loan',
                          icon: Icons.description_outlined,
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please enter a reason or title';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: amountController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: _inputDecoration(
                          label: 'Amount',
                          hint: 'e.g. 5000',
                          icon: Icons.payments_outlined,
                        ),
                        validator: (value) {
                          final parsed = double.tryParse(
                            (value ?? '').trim().replaceAll(',', ''),
                          );
                          if (parsed == null ||
                              parseMinor(value!.replaceAll(',', '')) == null) {
                            return 'Use a positive amount with up to two decimals.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        initialValue: currency,
                        decoration: _inputDecoration(
                          label: 'Currency',
                          hint: 'PKR',
                          icon: Icons.currency_exchange,
                        ),
                        onChanged: (s) => currency = s.trim().toUpperCase(),
                        validator: (_) =>
                            RegExp(r'^[A-Z]{3}$').hasMatch(currency)
                            ? null
                            : 'Enter a three-letter currency.',
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: contactController,
                        keyboardType: TextInputType.phone,
                        decoration: _inputDecoration(
                          label: 'Phone / Contact (Optional)',
                          hint: 'e.g. 0300-1234567',
                          icon: Icons.phone_outlined,
                        ),
                      ),
                      const SizedBox(height: 12),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          final now = DateTime.now();
                          final picked = await showDatePicker(
                            context: context,
                            initialDate:
                                dueDate ?? now.add(const Duration(days: 7)),
                            firstDate: now.subtract(const Duration(days: 365)),
                            lastDate: now.add(const Duration(days: 365 * 5)),
                          );
                          if (picked != null) {
                            setModalState(() => dueDate = picked);
                          }
                        },
                        child: InputDecorator(
                          decoration: _inputDecoration(
                            label: 'Due Date (Optional)',
                            hint: 'Select return date',
                            icon: Icons.calendar_today_outlined,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                dueDate != null
                                    ? _formatDate(dueDate!)
                                    : 'No due date set',
                                style: TextStyle(
                                  color: dueDate != null
                                      ? Colors.black87
                                      : Colors.black45,
                                ),
                              ),
                              if (dueDate != null)
                                GestureDetector(
                                  onTap: () =>
                                      setModalState(() => dueDate = null),
                                  child: const Icon(
                                    Icons.close,
                                    size: 18,
                                    color: Colors.grey,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: notesController,
                        maxLines: 2,
                        decoration: _inputDecoration(
                          label: 'Notes (Optional)',
                          hint: 'Any extra details...',
                          icon: Icons.note_alt_outlined,
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          onPressed: isSaving
                              ? null
                              : () async {
                                  if (!formKey.currentState!.validate()) return;
                                  setModalState(() => isSaving = true);
                                  try {
                                    final amount = double.parse(
                                      amountController.text.trim().replaceAll(
                                        ',',
                                        '',
                                      ),
                                    );
                                    final debt = DebtModel(
                                      currency: currency,
                                      direction: direction,
                                      personName: personController.text.trim(),
                                      personContact:
                                          contactController.text.trim().isEmpty
                                          ? null
                                          : contactController.text.trim(),
                                      title: titleController.text.trim(),
                                      totalAmount: amount,
                                      issuedDate: DateTime.now(),
                                      dueDate: dueDate,
                                      reminderEnabled: dueDate != null,
                                      notes: notesController.text.trim().isEmpty
                                          ? null
                                          : notesController.text.trim(),
                                    );
                                    final fingerprint =
                                        'loan:$direction:${debt.personName.toLowerCase()}:${debt.personContact}:$currency:${moneyMinor(amount)}:${debt.title.toLowerCase()}';
                                    if (operation?.fingerprint != fingerprint) {
                                      operation = WriteIdentity(fingerprint);
                                    }
                                    Future<String> submit() {
                                      if (owner !=
                                          FirebaseAuth
                                              .instance
                                              .currentUser
                                              ?.uid) {
                                        throw StateError('Account changed.');
                                      }
                                      return _debtController.addDebt(
                                        debt,
                                        identity: operation,
                                        background: true,
                                      );
                                    }

                                    String debtId;
                                    try {
                                      debtId = await submit();
                                    } on PossibleDuplicate {
                                      if (!sheetContext.mounted) {
                                        return;
                                      }
                                      final again = await confirmAction(
                                        sheetContext,
                                        'Similar loan found. Record another loan?',
                                        'Record another',
                                      );
                                      if (!sheetContext.mounted) {
                                        return;
                                      }
                                      if (!again) {
                                        setModalState(() => isSaving = false);
                                        return;
                                      }
                                      operation!.allowDuplicate = true;
                                      debtId = await submit();
                                    }
                                    final pendingSync = await _debtController
                                        .isPendingSync(debtId);
                                    if (!sheetContext.mounted) return;
                                    Navigator.pop(sheetContext);
                                    _showSnackBar(
                                      pendingSync
                                          ? 'Debt saved on this device; sync is pending'
                                          : 'Debt record added',
                                    );
                                  } catch (e) {
                                    if (sheetContext.mounted) {
                                      setModalState(() => isSaving = false);
                                    }
                                    _showSnackBar(
                                      'Failed to add debt: $e',
                                      backgroundColor: red,
                                    );
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: green,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: isSaving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text(
                                  'Save Debt',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showRepaymentSheet(String debtId, DebtModel debt) async {
    final formKey = GlobalKey<FormState>();
    final owner = FirebaseAuth.instance.currentUser?.uid;
    final remaining = debt.remainingAmount ?? 0.0;
    final currency = debt.currency;
    final amountController = TextEditingController();
    final noteController = TextEditingController();

    WriteIdentity? operation;
    String paymentMethod = 'cash';
    bool isSaving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Record Installment / Repayment',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${debt.personName} • Remaining: ${_formatAmount(remaining, currency: currency)}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          ActionChip(
                            label: Text(
                              'Full (${_formatAmount(remaining, currency: currency)})',
                              style: const TextStyle(
                                color: green,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                            backgroundColor: green.withValues(alpha: 0.1),
                            side: BorderSide.none,
                            onPressed: () {
                              amountController.text =
                                  remaining == remaining.truncateToDouble()
                                  ? remaining.toInt().toString()
                                  : remaining.toStringAsFixed(2);
                            },
                          ),
                          if (remaining >= 2)
                            ActionChip(
                              label: Text(
                                'Half (${_formatAmount(remaining / 2, currency: currency)})',
                                style: const TextStyle(fontSize: 12),
                              ),
                              onPressed: () {
                                final half = remaining / 2;
                                amountController.text =
                                    half == half.truncateToDouble()
                                    ? half.toInt().toString()
                                    : half.toStringAsFixed(2);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: amountController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: _inputDecoration(
                          label: 'Installment Amount ($currency)',
                          hint: 'Enter amount received/paid',
                          icon: Icons.payments_outlined,
                        ),
                        validator: (value) {
                          final parsed = double.tryParse(
                            (value ?? '').trim().replaceAll(',', ''),
                          );
                          if (parsed == null || parsed <= 0) {
                            return 'Enter an amount greater than 0';
                          }
                          if (parseMinor(value!.trim().replaceAll(',', '')) ==
                              null) {
                            return 'Use at most two decimals.';
                          }
                          if (moneyMinor(parsed) > moneyMinor(remaining)) {
                            return 'Cannot exceed remaining ${_formatAmount(remaining, currency: currency)}';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: paymentMethod,
                        decoration: _inputDecoration(
                          label: 'Payment Method',
                          hint: 'Select payment method',
                          icon: Icons.account_balance_wallet_outlined,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'cash', child: Text('Cash')),
                          DropdownMenuItem(
                            value: 'easypaisa',
                            child: Text('Easypaisa'),
                          ),
                          DropdownMenuItem(
                            value: 'jazzcash',
                            child: Text('JazzCash'),
                          ),
                          DropdownMenuItem(
                            value: 'bank_transfer',
                            child: Text('Bank Transfer'),
                          ),
                          DropdownMenuItem(
                            value: 'other',
                            child: Text('Other'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setModalState(() => paymentMethod = value);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: noteController,
                        decoration: _inputDecoration(
                          label: 'Note (Optional)',
                          hint: 'e.g. 1st installment',
                          icon: Icons.note_outlined,
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          onPressed: isSaving
                              ? null
                              : () async {
                                  if (!formKey.currentState!.validate()) return;
                                  setModalState(() => isSaving = true);
                                  try {
                                    final amount = double.parse(
                                      amountController.text.trim().replaceAll(
                                        ',',
                                        '',
                                      ),
                                    );
                                    final minor = moneyMinor(amount);
                                    final fingerprint =
                                        'payment:$debtId:${debt.currency}:$minor';
                                    if (operation?.fingerprint != fingerprint) {
                                      operation = WriteIdentity(fingerprint);
                                    }
                                    Future<void> submit() {
                                      if (owner !=
                                          FirebaseAuth
                                              .instance
                                              .currentUser
                                              ?.uid) {
                                        throw StateError('Account changed.');
                                      }
                                      return _debtController.queueRepayment(
                                        debt,
                                        minor,
                                        DateTime.now(),
                                        identity: operation,
                                        paymentMethod: paymentMethod,
                                        note: noteController.text.trim(),
                                      );
                                    }

                                    try {
                                      await submit();
                                    } on PossibleDuplicate {
                                      if (!sheetContext.mounted) return;
                                      if (!await confirmAction(
                                        sheetContext,
                                        'A similar payment was recorded recently. Record a separate payment?',
                                        'Record another',
                                      )) {
                                        if (sheetContext.mounted) {
                                          setModalState(() => isSaving = false);
                                        }
                                        return;
                                      }
                                      operation!.allowDuplicate = true;
                                      await submit();
                                    }
                                    if (!sheetContext.mounted) return;
                                    Navigator.pop(sheetContext);
                                    _showSnackBar('Repayment queued for sync.');
                                  } catch (e) {
                                    if (sheetContext.mounted) {
                                      setModalState(() => isSaving = false);
                                    }
                                    _showSnackBar(
                                      'Failed to record repayment: $e',
                                      backgroundColor: red,
                                    );
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: green,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: isSaving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text(
                                  'Save Repayment',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showRepaymentHistorySheet(String debtId, DebtModel debt) {
    final currency = debt.currency;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.55,
          minChildSize: 0.35,
          maxChildSize: 0.85,
          builder: (context, scrollController) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Installment History • ${debt.personName}',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${debt.title} • Total ${_formatAmount(debt.totalAmount, currency: currency)}',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const Divider(height: 24),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                      stream: _debtController.watchRepayments(debtId),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(color: green),
                          );
                        }
                        final docs = snapshot.data?.docs ?? [];
                        if (docs.isEmpty) {
                          return const Center(
                            child: Text(
                              'No installments recorded yet.',
                              style: TextStyle(color: Colors.grey),
                            ),
                          );
                        }
                        return ListView.separated(
                          controller: scrollController,
                          itemCount: docs.length,
                          separatorBuilder: (_, _) => const Divider(height: 16),
                          itemBuilder: (context, index) {
                            final rep = docs[index].data();
                            final amount = rep['amount'] as num?;
                            final method =
                                rep['paymentMethod']?.toString().replaceAll(
                                  '_',
                                  ' ',
                                ) ??
                                'cash';
                            final note = rep['note']?.toString();
                            final paidAt = _readTimestamp(rep['paidAt']);

                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                backgroundColor: green.withValues(alpha: 0.12),
                                child: const Icon(
                                  Icons.check_rounded,
                                  color: green,
                                ),
                              ),
                              title: Text(
                                _formatAmount(amount, currency: currency),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                [
                                  method.toUpperCase(),
                                  if (paidAt != null) _formatDate(paidAt),
                                  if (note != null && note.isNotEmpty) note,
                                ].join(' • '),
                                style: const TextStyle(fontSize: 12),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _confirmDeleteDebt(String debtId, String personName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete Debt Record?'),
          content: Text(
            'Remove the debt record with $personName and all its installment history?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete', style: TextStyle(color: red)),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      try {
        await _debtController.deleteDebt(debtId);
        _showSnackBar('Debt record deleted');
      } catch (e) {
        _showSnackBar('Failed to delete: $e', backgroundColor: red);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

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
          'Debt Tracker',
          style: TextStyle(
            color: Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),
      body: user == null
          ? const Center(child: Text('Please sign in to manage your debts.'))
          : StreamBuilder<List<DebtModel>>(
              stream: _debtController.watchDebts(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: green),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Unable to load debts: ${snapshot.error}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.black54),
                      ),
                    ),
                  );
                }

                final allDocs = snapshot.data ?? <DebtModel>[];
                final filteredDocs = allDocs.where((debt) {
                  final status = _effectiveStatus(debt);
                  final matchesFilter = switch (_selectedFilter) {
                    'lent' => debt.direction == 'lent' && status != 'Paid',
                    'borrowed' =>
                      debt.direction == 'borrowed' && status != 'Paid',
                    'settled' => status == 'Paid',
                    _ => true,
                  };
                  if (!matchesFilter) return false;

                  if (_searchQuery.isEmpty) return true;
                  final person = debt.personName.toLowerCase();
                  final title = debt.title.toLowerCase();
                  return person.contains(_searchQuery) ||
                      title.contains(_searchQuery);
                }).toList();

                return Column(
                  children: [
                    // Summary Strip
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: _summaryPill(
                              title: 'To Receive',
                              amount: outstandingLabel(allDocs, 'lent'),
                              color: green,
                              icon: Icons.arrow_upward_rounded,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _summaryPill(
                              title: 'To Pay',
                              amount: outstandingLabel(allDocs, 'borrowed'),
                              color: red,
                              icon: Icons.arrow_downward_rounded,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Search Bar
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (value) {
                          setState(() {
                            _searchQuery = value.trim().toLowerCase();
                          });
                        },
                        decoration: InputDecoration(
                          hintText: 'Search by person or reason...',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),

                    // Filter Chips
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          _filterChip('all', 'All (${allDocs.length})'),
                          const SizedBox(width: 8),
                          _filterChip('lent', 'Lent (Diya)'),
                          const SizedBox(width: 8),
                          _filterChip('borrowed', 'Borrowed (Liya)'),
                          const SizedBox(width: 8),
                          _filterChip('settled', 'Settled'),
                        ],
                      ),
                    ),

                    // List
                    Expanded(
                      child: filteredDocs.isEmpty
                          ? _emptyState()
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                              itemCount: filteredDocs.length,
                              itemBuilder: (context, index) {
                                final doc = filteredDocs[index];
                                return _debtCard(doc.debtId!, doc);
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
      floatingActionButton: user == null
          ? null
          : FloatingActionButton.extended(
              heroTag: null,
              backgroundColor: green,
              foregroundColor: Colors.white,
              onPressed: _showAddDebtSheet,
              icon: const Icon(Icons.add),
              label: const Text(
                'Add Debt',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
    );
  }

  Widget _summaryPill({
    required String title,
    required String amount,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(13),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.22),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
                Text(
                  amount,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String key, String label) {
    final selected = _selectedFilter == key;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: green,
      backgroundColor: Colors.white,
      labelStyle: TextStyle(
        color: selected ? Colors.white : Colors.black87,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide(color: selected ? green : Colors.grey.shade300),
      onSelected: (_) {
        setState(() => _selectedFilter = key);
      },
    );
  }

  Widget _debtCard(String debtId, DebtModel debt) {
    final isLent = debt.direction == 'lent';
    final directionColor = isLent ? green : red;
    final personName = debt.personName;
    final title = debt.title;
    final currency = debt.currency;
    final total = debt.totalAmount;
    final paid = debt.paidAmount;
    final remaining = debt.remainingAmount ?? 0.0;
    final progress = total > 0 ? (paid / total).clamp(0.0, 1.0) : 0.0;
    final status = _effectiveStatus(debt);
    final statusColor = _statusColor(status);
    final dueDate = debt.dueDate;
    final notes = debt.notes;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: directionColor.withValues(alpha: 0.12),
                child: Icon(
                  isLent
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  color: directionColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      personName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${isLent ? 'Lent' : 'Borrowed'} • $title',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (debt.isPendingSync)
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: Icon(
                    Icons.cloud_upload_outlined,
                    color: Colors.orange,
                    size: 18,
                  ),
                ),
              IconButton(
                onPressed: debt.paymentPending || debt.isPendingSync
                    ? null
                    : () => _confirmDeleteDebt(debtId, personName),
                icon: const Icon(
                  Icons.delete_outline,
                  color: Colors.grey,
                  size: 20,
                ),
                tooltip: 'Delete',
              ),
            ],
          ),
          if (debt.paymentPending)
            const Text('Repayment pending sync · balance before payment'),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _amountColumn('Total', _formatAmount(total, currency: currency)),
              _amountColumn(
                'Paid',
                _formatAmount(paid, currency: currency),
                color: green,
              ),
              _amountColumn(
                'Remaining',
                _formatAmount(remaining, currency: currency),
                color: remaining > 0 ? directionColor : Colors.black54,
                alignEnd: true,
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: Colors.grey.shade200,
              valueColor: AlwaysStoppedAnimation<Color>(
                remaining <= 0 ? green : directionColor,
              ),
            ),
          ),
          if (dueDate != null || (notes != null && notes.isNotEmpty)) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (dueDate != null)
                  Row(
                    children: [
                      Icon(
                        Icons.event_outlined,
                        size: 14,
                        color: _isOverdue(debt) ? red : Colors.black54,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Due ${_formatDate(dueDate)}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: _isOverdue(debt)
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: _isOverdue(debt) ? red : Colors.black54,
                        ),
                      ),
                    ],
                  ),
                if (dueDate != null && notes != null && notes.isNotEmpty)
                  const Text(' • ', style: TextStyle(color: Colors.black38)),
                if (notes != null && notes.isNotEmpty)
                  Expanded(
                    child: Text(
                      notes,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: () => _showRepaymentHistorySheet(debtId, debt),
                icon: const Icon(Icons.history, size: 16),
                label: const Text('History'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.black87,
                  side: BorderSide(color: Colors.grey.shade300),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (remaining > 0 && !debt.paymentPending)
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _showRepaymentSheet(debtId, debt),
                    icon: const Icon(Icons.payments_outlined, size: 16),
                    label: const Text('Record Repayment'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: green,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                )
              else
                const Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.verified_rounded, color: green, size: 18),
                        SizedBox(width: 4),
                        Text(
                          'Settled',
                          style: TextStyle(
                            color: green,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _amountColumn(
    String label,
    String value, {
    Color color = Colors.black87,
    bool alignEnd = false,
  }) {
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Colors.black54),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.account_balance_wallet_outlined,
              size: 58,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 12),
            const Text(
              'No debt records found',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.black54,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Tap "Add Debt" to record money lent or borrowed and track installment repayments.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _directionOption({
    required String label,
    required IconData icon,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.12)
              : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? color : Colors.grey.shade300,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17, color: selected ? color : Colors.black54),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: selected ? color : Colors.black87,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String label,
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, size: 20),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: green, width: 1.5),
      ),
    );
  }
}
