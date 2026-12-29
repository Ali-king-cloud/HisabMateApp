import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/shared_expenses_controller.dart';
import '../models/expense_model.dart';
import '../models/group_member_model.dart';

class AddExpenseScreen extends StatefulWidget {
  final String groupId;
  final List<GroupMemberModel> availableMembers;
  final SharedExpensesController controller;
  final String currency;

  const AddExpenseScreen({
    super.key,
    required this.groupId,
    required this.availableMembers,
    required this.controller,
    this.currency = 'PKR',
  });

  @override
  State<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends State<AddExpenseScreen> {
  static const green = Color(0xFF079F78);

  final titleController = TextEditingController();
  final amountController = TextEditingController();

  String? selectedPayerId;
  String splitType = 'equal';
  String category = 'other';
  DateTime expenseDate = DateTime.now();

  final Set<String> selectedMembers = <String>{};
  final Map<String, String> splitValueInputs = <String, String>{};
  final List<GroupMemberModel> additionalMembers = <GroupMemberModel>[];

  List<GroupMemberModel> get allMembers => <GroupMemberModel>[
    ...widget.availableMembers,
    ...additionalMembers,
  ];

  @override
  void initState() {
    super.initState();

    if (widget.availableMembers.isNotEmpty) {
      selectedPayerId = widget.availableMembers.first.memberId;
    }
  }

  @override
  void dispose() {
    titleController.dispose();
    amountController.dispose();
    super.dispose();
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> addManualMember() async {
    final nameController = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add a person by name'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Person name',
            hintText: 'They do not need a HisabMate account',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, nameController.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    nameController.dispose();
    if (name == null || !mounted) return;
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      showMessage('Enter a name to add this person.');
      return;
    }
    if (allMembers.any(
      (member) => member.name.trim().toLowerCase() == cleanName.toLowerCase(),
    )) {
      showMessage('That person is already in this group.');
      return;
    }
    try {
      final memberId = await widget.controller.addMember(
        widget.groupId,
        cleanName,
      );
      if (!mounted) return;
      setState(() {
        additionalMembers.add(
          GroupMemberModel(memberId: memberId, name: cleanName),
        );
        selectedMembers.add(memberId);
      });
    } catch (error) {
      if (!mounted) return;
      showMessage('Could not add person to this group: $error');
    }
  }

  Future<void> saveExpense() async {
    final title = titleController.text.trim();

    final amountText = amountController.text.trim().replaceAll(',', '');

    final amount = double.tryParse(amountText);

    if (title.isEmpty) {
      showMessage('Please enter expense title');
      return;
    }

    if (amount == null || amount <= 0) {
      showMessage('Please enter a valid amount');
      return;
    }

    if (selectedPayerId == null) {
      showMessage('Please select who paid');
      return;
    }

    if (selectedMembers.isEmpty) {
      showMessage('Please select at least one participant');
      return;
    }

    GroupMemberModel? payer;
    for (final member in allMembers) {
      if (member.memberId == selectedPayerId) {
        payer = member;
        break;
      }
    }
    if (payer == null) {
      showMessage('Please select who paid');
      return;
    }

    try {
      final expenseData = widget.controller.createExpense(
        title: title,
        amount: amount,
        payer: payer,
        currency: widget.currency,
        participants: allMembers
            .where((member) => selectedMembers.contains(member.memberId))
            .toList(),
        splitType: splitType,
        splitValues: splitValueInputs.map(
          (key, value) => MapEntry(key, double.tryParse(value.trim()) ?? -1),
        ),
        category: category,
        date: expenseDate,
      );

      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Review ${expenseData.title}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${expenseData.payerName} paid ${expenseData.currency} ${expenseData.amount.toStringAsFixed(2)}',
                ),
                const Divider(),
                for (final p in expenseData.participants)
                  Text('${p.name} · ${p.share.toStringAsFixed(2)}'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Edit'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm split'),
            ),
          ],
        ),
      );
      if (mounted && ok == true) {
        Navigator.pop<ExpenseModel>(context, expenseData);
      }
    } on ArgumentError catch (error) {
      showMessage(error.message.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final amount = double.tryParse(
      amountController.text.trim().replaceAll(',', ''),
    );

    final selectedParticipants = allMembers
        .where((m) => selectedMembers.contains(m.memberId))
        .toList();
    ExpenseModel? preview;
    final payer = allMembers
        .where((m) => m.memberId == selectedPayerId)
        .firstOrNull;
    if (payer != null && amount != null) {
      try {
        preview = widget.controller.createExpense(
          title: 'Preview',
          amount: amount,
          payer: payer,
          currency: widget.currency,
          participants: selectedParticipants,
          splitType: splitType,
          splitValues: splitValueInputs.map(
            (key, v) => MapEntry(key, double.tryParse(v.trim()) ?? -1),
          ),
        );
      } on ArgumentError {
        preview = null;
      }
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF7F9FC),

      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back, color: Colors.black),
        ),
        title: const Text(
          'Add Expense',
          style: TextStyle(
            color: Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),

      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Title', style: TextStyle(fontWeight: FontWeight.w600)),

            const SizedBox(height: 7),

            TextField(
              controller: titleController,
              decoration: inputDecoration('Enter expense title'),
            ),

            const SizedBox(height: 16),

            const Text(
              'Total Amount',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),

            const SizedBox(height: 7),

            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) {
                setState(() {});
              },
              decoration: inputDecoration('Enter amount in ${widget.currency}'),
            ),

            const SizedBox(height: 16),

            const Text(
              'Category',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 7),
            DropdownButtonFormField<String>(
              initialValue: category,
              decoration: inputDecoration('Select category'),
              items: const <DropdownMenuItem<String>>[
                DropdownMenuItem(value: 'food', child: Text('Food & dining')),
                DropdownMenuItem(value: 'rent', child: Text('Rent & housing')),
                DropdownMenuItem(value: 'transport', child: Text('Transport')),
                DropdownMenuItem(value: 'shopping', child: Text('Shopping')),
                DropdownMenuItem(value: 'utilities', child: Text('Utilities')),
                DropdownMenuItem(value: 'other', child: Text('Other')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => category = value);
              },
            ),
            const SizedBox(height: 16),
            const Text(
              'Expense date',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 7),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: expenseDate,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (picked != null) setState(() => expenseDate = picked);
              },
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(
                '${expenseDate.day.toString().padLeft(2, '0')}/'
                '${expenseDate.month.toString().padLeft(2, '0')}/'
                '${expenseDate.year}',
              ),
            ),
            const SizedBox(height: 16),

            const Text('Payer', style: TextStyle(fontWeight: FontWeight.w600)),

            const SizedBox(height: 7),

            DropdownButtonFormField<String>(
              initialValue: selectedPayerId,
              isExpanded: true,
              decoration: inputDecoration('Select who paid'),
              items: allMembers.map((member) {
                return DropdownMenuItem<String>(
                  value: member.memberId,
                  child: Text(member.name),
                );
              }).toList(),
              onChanged: (value) {
                setState(() {
                  selectedPayerId = value;
                });
              },
            ),

            const SizedBox(height: 20),

            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Select Participants',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                ),
                TextButton.icon(
                  onPressed: addManualMember,
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: const Text('Add by name'),
                ),
              ],
            ),

            const SizedBox(height: 5),

            const Text(
              'Choose group members, or add someone by name. People without an account are saved for your records only.',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),

            const SizedBox(height: 12),

            DropdownButtonFormField<String>(
              initialValue: splitType,
              decoration: inputDecoration('How should it be split?'),
              items: const <DropdownMenuItem<String>>[
                DropdownMenuItem(value: 'equal', child: Text('Split equally')),
                DropdownMenuItem(value: 'exact', child: Text('Exact amounts')),
                DropdownMenuItem(
                  value: 'percentage',
                  child: Text('Percentages'),
                ),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    splitType = value;
                    splitValueInputs.clear();
                  });
                }
              },
            ),
            const SizedBox(height: 12),

            // Members received from Shared Expenses screen.
            ...allMembers.map((member) {
              final memberId = member.memberId!;
              final isSelected = selectedMembers.contains(memberId);

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CheckboxListTile(
                      activeColor: green,
                      value: isSelected,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        member.name,
                        style: const TextStyle(fontSize: 14),
                      ),
                      subtitle: Text(
                        member.linkedUid == null
                            ? 'Name-only record'
                            : 'HisabMate account · will be notified',
                        style: const TextStyle(fontSize: 11),
                      ),
                      secondary: CircleAvatar(
                        radius: 16,
                        backgroundColor: green.withValues(alpha: 0.1),
                        child: const Icon(
                          Icons.person_outline,
                          size: 19,
                          color: green,
                        ),
                      ),
                      onChanged: (value) {
                        setState(() {
                          if (value == true) {
                            selectedMembers.add(memberId);
                          } else {
                            selectedMembers.remove(memberId);
                            splitValueInputs.remove(memberId);
                          }
                        });
                      },
                    ),
                    if (isSelected && splitType != 'equal')
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                        child: TextFormField(
                          key: ValueKey('$splitType-$memberId'),
                          initialValue: splitValueInputs[memberId] ?? '',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: <TextInputFormatter>[
                            FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d{0,2}'),
                            ),
                          ],
                          decoration: inputDecoration(
                            splitType == 'exact'
                                ? 'Share amount (${widget.currency})'
                                : 'Share percentage (%)',
                          ),
                          onChanged: (value) {
                            splitValueInputs[memberId] = value;
                            setState(() {});
                          },
                        ),
                      ),
                  ],
                ),
              );
            }),

            const SizedBox(height: 16),

            // Automatic share calculation.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: green.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Expense Summary',
                    style: TextStyle(fontWeight: FontWeight.bold, color: green),
                  ),

                  const SizedBox(height: 10),

                  Text('Selected Members: ${selectedMembers.length}'),

                  const SizedBox(height: 5),

                  if (preview == null)
                    const Text('Check amount, payer and split to see shares.')
                  else
                    for (final part in preview.participants)
                      Text(
                        '${part.name} · ${widget.currency} ${part.share.toStringAsFixed(2)}',
                      ),
                  if (splitType == 'percentage')
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Percent assigned: '
                        '${selectedParticipants.fold<double>(0, (sum, member) => sum + (double.tryParse(splitValueInputs[member.memberId] ?? '') ?? 0)).toStringAsFixed(2)}%',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: saveExpense,
                style: ElevatedButton.styleFrom(
                  backgroundColor: green,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text(
                  'Save Expense',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: const BorderSide(color: Colors.grey),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: const BorderSide(color: Color(0xFFB8C8C5)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: const BorderSide(color: green, width: 1.5),
      ),
    );
  }
}
