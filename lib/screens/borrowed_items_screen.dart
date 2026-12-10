import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/borrowed_items_controller.dart';

/// Tracks physical items lent out or borrowed, expected return dates,
/// overdue alerts, and provides a one-click "Wapis Mil Gayi" / Return action.
class BorrowedItemsScreen extends StatefulWidget {
  final String initialFilter;

  const BorrowedItemsScreen({super.key, this.initialFilter = 'all'});

  @override
  State<BorrowedItemsScreen> createState() => _BorrowedItemsScreenState();
}

class _BorrowedItemsScreenState extends State<BorrowedItemsScreen> {
  static const Color green = Color(0xFF079F78);
  static const Color red = Color(0xFFE94349);
  static const Color indigo = Color(0xFF4846B9);
  static const Color amber = Color(0xFFF39A22);

  final BorrowedItemsController _borrowedItemsController =
      Get.find<BorrowedItemsController>();
  final TextEditingController _searchController = TextEditingController();

  late String _selectedFilter;
  String _searchQuery = '';
  final Set<String> _returningIds = {};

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

  DateTime? _readTimestamp(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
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

  bool _isOverdue(Map<String, dynamic> item) {
    if (item['status'] == 'returned') return false;
    final expectedReturn = _readTimestamp(item['expectedReturnDate']);
    if (expectedReturn == null) return false;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final returnDay = DateTime(
      expectedReturn.year,
      expectedReturn.month,
      expectedReturn.day,
    );
    return returnDay.isBefore(todayStart);
  }

  String _effectiveStatus(Map<String, dynamic> item) {
    if (item['status'] == 'returned') return 'Returned';
    if (_isOverdue(item)) return 'Overdue';
    return 'Active';
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'Returned':
        return green;
      case 'Overdue':
        return red;
      default:
        return amber;
    }
  }

  IconData _categoryIcon(String category) {
    switch (category) {
      case 'books':
        return Icons.menu_book_rounded;
      case 'chargers_electronics':
        return Icons.cable_rounded;
      case 'tools':
        return Icons.build_rounded;
      default:
        return Icons.inventory_2_rounded;
    }
  }

  String _categoryLabel(String category) {
    switch (category) {
      case 'books':
        return 'Books';
      case 'chargers_electronics':
        return 'Electronics';
      case 'tools':
        return 'Tools';
      default:
        return 'Other';
    }
  }

  void _showSnackBar(String message, {Color backgroundColor = green}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: backgroundColor),
    );
  }

  Future<void> _handleOneClickReturn(
    String itemId,
    Map<String, dynamic> item,
  ) async {
    setState(() => _returningIds.add(itemId));
    try {
      await _borrowedItemsController.markItemReturned(itemId);
      final itemName = item['itemName']?.toString() ?? 'Item';
      _showSnackBar('$itemName marked as returned (Wapis Mil Gayi)');
    } catch (e) {
      _showSnackBar('Failed to mark returned: $e', backgroundColor: red);
    } finally {
      if (mounted) {
        setState(() => _returningIds.remove(itemId));
      }
    }
  }

  Future<void> _confirmDeleteItem(String itemId, String itemName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete Item?'),
          content: Text('Are you sure you want to remove "$itemName"?'),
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
        await _borrowedItemsController.deleteBorrowedItem(itemId);
        _showSnackBar('Item removed');
      } catch (e) {
        _showSnackBar('Failed to delete item: $e', backgroundColor: red);
      }
    }
  }

  Future<void> _showAddItemSheet() async {
    final formKey = GlobalKey<FormState>();
    final itemNameController = TextEditingController();
    final personNameController = TextEditingController();
    final contactController = TextEditingController();
    final notesController = TextEditingController();

    String direction = _selectedFilter == 'borrowed' ? 'borrowed' : 'lent';
    String category = 'chargers_electronics';
    int quantity = 1;
    DateTime? expectedReturnDate = DateTime.now().add(const Duration(days: 3));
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
                        'Add Borrowed / Lent Item',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Track chargers, books, tools, or belongings with a return date.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _directionOption(
                              label: 'I Lent Item',
                              icon: Icons.north_east_rounded,
                              color: green,
                              selected: direction == 'lent',
                              onTap: () =>
                                  setModalState(() => direction = 'lent'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _directionOption(
                              label: 'I Borrowed Item',
                              icon: Icons.south_west_rounded,
                              color: indigo,
                              selected: direction == 'borrowed',
                              onTap: () =>
                                  setModalState(() => direction = 'borrowed'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: itemNameController,
                        textCapitalization: TextCapitalization.words,
                        decoration: _inputDecoration(
                          label: 'Item Name',
                          hint: 'e.g. Type-C Charger, Calculus Book',
                          icon: Icons.inventory_2_outlined,
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please enter item name';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Category',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final key in [
                            'chargers_electronics',
                            'books',
                            'tools',
                            'other',
                          ])
                            ChoiceChip(
                              avatar: Icon(
                                _categoryIcon(key),
                                size: 16,
                                color: category == key ? Colors.white : green,
                              ),
                              label: Text(_categoryLabel(key)),
                              selected: category == key,
                              selectedColor: green,
                              backgroundColor: const Color(0xFFF1F5F9),
                              labelStyle: TextStyle(
                                fontSize: 12,
                                color: category == key
                                    ? Colors.white
                                    : Colors.black87,
                              ),
                              side: BorderSide.none,
                              onSelected: (_) {
                                setModalState(() => category = key);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: personNameController,
                        textCapitalization: TextCapitalization.words,
                        decoration: _inputDecoration(
                          label: direction == 'lent'
                              ? 'Given To (Person Name)'
                              : 'Taken From (Person Name)',
                          hint: 'e.g. Talha, Hamza',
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
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: contactController,
                              keyboardType: TextInputType.phone,
                              decoration: _inputDecoration(
                                label: 'Contact (Optional)',
                                hint: 'Phone number',
                                icon: Icons.phone_outlined,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  onPressed: quantity > 1
                                      ? () => setModalState(() => quantity--)
                                      : null,
                                  icon: const Icon(Icons.remove, size: 18),
                                  constraints: const BoxConstraints(),
                                  padding: const EdgeInsets.all(6),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  child: Text(
                                    'Qty: $quantity',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () =>
                                      setModalState(() => quantity++),
                                  icon: const Icon(Icons.add, size: 18),
                                  constraints: const BoxConstraints(),
                                  padding: const EdgeInsets.all(6),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          final now = DateTime.now();
                          final picked = await showDatePicker(
                            context: context,
                            initialDate:
                                expectedReturnDate ??
                                now.add(const Duration(days: 3)),
                            firstDate: now.subtract(const Duration(days: 30)),
                            lastDate: now.add(const Duration(days: 365 * 3)),
                          );
                          if (picked != null) {
                            setModalState(() => expectedReturnDate = picked);
                          }
                        },
                        child: InputDecorator(
                          decoration: _inputDecoration(
                            label: 'Expected Return Date',
                            hint: 'Select return date',
                            icon: Icons.event_available_outlined,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                expectedReturnDate != null
                                    ? _formatDate(expectedReturnDate!)
                                    : 'No return date set',
                                style: TextStyle(
                                  color: expectedReturnDate != null
                                      ? Colors.black87
                                      : Colors.black45,
                                ),
                              ),
                              if (expectedReturnDate != null)
                                GestureDetector(
                                  onTap: () => setModalState(
                                    () => expectedReturnDate = null,
                                  ),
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
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          ActionChip(
                            label: const Text(
                              'Tomorrow',
                              style: TextStyle(fontSize: 11),
                            ),
                            onPressed: () {
                              setModalState(() {
                                expectedReturnDate = DateTime.now().add(
                                  const Duration(days: 1),
                                );
                              });
                            },
                          ),
                          ActionChip(
                            label: const Text(
                              'In 3 Days',
                              style: TextStyle(fontSize: 11),
                            ),
                            onPressed: () {
                              setModalState(() {
                                expectedReturnDate = DateTime.now().add(
                                  const Duration(days: 3),
                                );
                              });
                            },
                          ),
                          ActionChip(
                            label: const Text(
                              'Next Week',
                              style: TextStyle(fontSize: 11),
                            ),
                            onPressed: () {
                              setModalState(() {
                                expectedReturnDate = DateTime.now().add(
                                  const Duration(days: 7),
                                );
                              });
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: notesController,
                        maxLines: 2,
                        decoration: _inputDecoration(
                          label: 'Condition / Notes (Optional)',
                          hint: 'e.g. Black cable with adapter',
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
                                    await _borrowedItemsController
                                        .addBorrowedItem(<String, dynamic>{
                                          'itemName': itemNameController.text
                                              .trim(),
                                          'category': category,
                                          'direction': direction,
                                          'personName': personNameController
                                              .text
                                              .trim(),
                                          'personContact':
                                              contactController.text
                                                  .trim()
                                                  .isEmpty
                                              ? null
                                              : contactController.text.trim(),
                                          'quantity': quantity,
                                          'conditionNotes':
                                              notesController.text
                                                  .trim()
                                                  .isEmpty
                                              ? null
                                              : notesController.text.trim(),
                                          'borrowedDate': Timestamp.now(),
                                          'expectedReturnDate':
                                              expectedReturnDate != null
                                              ? Timestamp.fromDate(
                                                  expectedReturnDate!,
                                                )
                                              : null,
                                          'reminderEnabled':
                                              expectedReturnDate != null,
                                        });
                                    if (!sheetContext.mounted) return;
                                    Navigator.pop(sheetContext);
                                    _showSnackBar('Item added');
                                  } catch (e) {
                                    setModalState(() => isSaving = false);
                                    _showSnackBar(
                                      'Failed to save item: $e',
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
                                  'Save Item',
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

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFFF7F9FC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Borrowed Items',
          style: TextStyle(
            color: Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),
      body: user == null
          ? const Center(
              child: Text('Please sign in to manage borrowed items.'),
            )
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _borrowedItemsController.watchBorrowedItems(),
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
                        'Unable to load items: ${snapshot.error}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.black54),
                      ),
                    ),
                  );
                }

                final allDocs = snapshot.data?.docs ?? [];
                int activeLent = 0;
                int activeBorrowed = 0;
                int overdueCount = 0;

                for (final doc in allDocs) {
                  final data = doc.data();
                  if (data['status'] != 'returned') {
                    if (data['direction'] == 'lent') {
                      activeLent++;
                    } else {
                      activeBorrowed++;
                    }
                    if (_isOverdue(data)) {
                      overdueCount++;
                    }
                  }
                }

                final filteredDocs = allDocs.where((doc) {
                  final data = doc.data();
                  final status = _effectiveStatus(data);
                  final matchesFilter = switch (_selectedFilter) {
                    'lent' =>
                      data['direction'] == 'lent' && status != 'Returned',
                    'borrowed' =>
                      data['direction'] == 'borrowed' && status != 'Returned',
                    'overdue' => status == 'Overdue',
                    'returned' => status == 'Returned',
                    _ => true,
                  };
                  if (!matchesFilter) return false;

                  if (_searchQuery.isEmpty) return true;
                  final itemName =
                      data['itemName']?.toString().toLowerCase() ?? '';
                  final person =
                      data['personName']?.toString().toLowerCase() ?? '';
                  return itemName.contains(_searchQuery) ||
                      person.contains(_searchQuery);
                }).toList();

                return Column(
                  children: [
                    // Summary Strip
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: _statBox('Lent Out', '$activeLent', green),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _statBox(
                              'Borrowed',
                              '$activeBorrowed',
                              indigo,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _statBox(
                              'Overdue',
                              '$overdueCount',
                              overdueCount > 0 ? red : Colors.blueGrey,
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
                          hintText: 'Search by item or person...',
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
                          _filterChip('lent', 'Lent Out'),
                          const SizedBox(width: 8),
                          _filterChip('borrowed', 'Borrowed'),
                          const SizedBox(width: 8),
                          _filterChip('overdue', 'Overdue'),
                          const SizedBox(width: 8),
                          _filterChip('returned', 'Returned'),
                        ],
                      ),
                    ),

                    // Items List
                    Expanded(
                      child: filteredDocs.isEmpty
                          ? _emptyState()
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                              itemCount: filteredDocs.length,
                              itemBuilder: (context, index) {
                                final doc = filteredDocs[index];
                                return _itemCard(doc.id, doc.data());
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
              backgroundColor: green,
              foregroundColor: Colors.white,
              onPressed: _showAddItemSheet,
              icon: const Icon(Icons.add),
              label: const Text(
                'Add Item',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
    );
  }

  Widget _statBox(String label, String count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        children: [
          Text(
            count,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Colors.black54),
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

  Widget _itemCard(String itemId, Map<String, dynamic> item) {
    final isLent = item['direction'] == 'lent';
    final accentColor = isLent ? green : indigo;
    final itemName = item['itemName']?.toString() ?? 'Item';
    final personName = item['personName']?.toString() ?? 'Unknown';
    final category = item['category']?.toString() ?? 'other';
    final quantity = (item['quantity'] as num?)?.toInt() ?? 1;
    final notes = item['conditionNotes']?.toString();
    final borrowedDate = _readTimestamp(item['borrowedDate']);
    final expectedReturnDate = _readTimestamp(item['expectedReturnDate']);
    final returnedDate = _readTimestamp(item['returnedDate']);
    final status = _effectiveStatus(item);
    final statusColor = _statusColor(status);
    final isReturned = status == 'Returned';
    final isReturning = _returningIds.contains(itemId);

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
                radius: 21,
                backgroundColor: accentColor.withValues(alpha: 0.12),
                child: Icon(_categoryIcon(category), color: accentColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            itemName,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (quantity > 1) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'x$quantity',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isLent
                          ? 'Lent to $personName'
                          : 'Borrowed from $personName',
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
              IconButton(
                onPressed: () => _confirmDeleteItem(itemId, itemName),
                icon: const Icon(
                  Icons.delete_outline,
                  color: Colors.grey,
                  size: 20,
                ),
                tooltip: 'Delete',
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              if (borrowedDate != null)
                _dateTag(
                  Icons.calendar_today_outlined,
                  'Given: ${_formatDate(borrowedDate)}',
                ),
              if (!isReturned && expectedReturnDate != null)
                _dateTag(
                  Icons.event_outlined,
                  'Return by: ${_formatDate(expectedReturnDate)}',
                  color: status == 'Overdue' ? red : Colors.black54,
                  bold: status == 'Overdue',
                ),
              if (isReturned && returnedDate != null)
                _dateTag(
                  Icons.check_circle_outline,
                  'Returned: ${_formatDate(returnedDate)}',
                  color: green,
                  bold: true,
                ),
            ],
          ),
          if (notes != null && notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              notes,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
          if (!isReturned) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: isReturning
                    ? null
                    : () => _handleOneClickReturn(itemId, item),
                icon: isReturning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.check_circle_outline, size: 18),
                label: Text(
                  isReturning
                      ? 'Updating...'
                      : 'Wapis Mil Gayi (Mark Returned)',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: green,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _dateTag(
    IconData icon,
    String text, {
    Color color = Colors.black54,
    bool bold = false,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontSize: 11,
            color: color,
            fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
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
              Icons.inventory_2_outlined,
              size: 58,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 12),
            const Text(
              'No borrowed items tracked yet',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.black54,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Tap "Add Item" to log chargers, books, or tools with a return date.',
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
