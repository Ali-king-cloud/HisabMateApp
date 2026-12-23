import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/borrowed_items_controller.dart';
import '../controllers/dashboard_controller.dart';
import '../controllers/debt_controller.dart';
import '../models/borrowed_item_model.dart';
import '../models/debt_model.dart';
import 'borrowed_items_screen.dart';
import 'debt_tracking_screen.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  bool _isDueSoon(DateTime dueDate) {
    final today = DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);
    final endOfWindow = startOfToday.add(const Duration(days: 7));
    final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
    return !dueDay.isAfter(endOfWindow);
  }

  bool _isOverdue(DateTime dueDate) {
    final today = DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);
    final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
    return dueDay.isBefore(startOfToday);
  }

  @override
  Widget build(BuildContext context) {
    final debtController = Get.find<DebtController>();
    final itemController = Get.find<BorrowedItemsController>();
    final dashboardController = Get.find<DashboardController>();
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications & reminders')),
      body: StreamBuilder<List<DebtModel>>(
        stream: debtController.watchDebts(),
        builder: (context, debtSnapshot) {
          if (debtSnapshot.hasError) {
            return Center(
              child: Text(
                'Unable to load debt reminders: ${debtSnapshot.error}',
              ),
            );
          }
          if (!debtSnapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return StreamBuilder<List<BorrowedItemModel>>(
            stream: itemController.watchBorrowedItems(),
            builder: (context, itemSnapshot) {
              if (itemSnapshot.hasError) {
                return Center(
                  child: Text(
                    'Unable to load item reminders: ${itemSnapshot.error}',
                  ),
                );
              }
              if (!itemSnapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: dashboardController.watchNotifications(),
                builder: (context, notificationSnapshot) {
                  if (notificationSnapshot.hasError) {
                    return Center(
                      child: Text(
                        'Unable to load shared expense notifications: '
                        '${notificationSnapshot.error}',
                      ),
                    );
                  }
                  if (!notificationSnapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final notifications = notificationSnapshot.data!.docs;
                  final reminders = <_Reminder>[
                    for (final debt in debtSnapshot.data!)
                      if (debt.reminderEnabled &&
                          debt.dueDate != null &&
                          (debt.remainingAmount ?? 0) > 0 &&
                          _isDueSoon(debt.dueDate!))
                        _Reminder(
                          title: debt.title,
                          personName: debt.personName,
                          dueDate: debt.dueDate!,
                          amount: debt.remainingAmount,
                          currency: debt.currency,
                          isOverdue: _isOverdue(debt.dueDate!),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => DebtTrackingScreen(
                                initialFilter: debt.direction,
                              ),
                            ),
                          ),
                        ),
                    for (final item in itemSnapshot.data!)
                      if (item.reminderEnabled &&
                          item.status != 'returned' &&
                          item.expectedReturnDate != null &&
                          _isDueSoon(item.expectedReturnDate!))
                        _Reminder(
                          title: item.itemName,
                          personName: item.personName,
                          dueDate: item.expectedReturnDate!,
                          isOverdue: _isOverdue(item.expectedReturnDate!),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => BorrowedItemsScreen(
                                initialFilter: item.direction,
                              ),
                            ),
                          ),
                        ),
                  ]..sort((left, right) => left.dueDate.compareTo(right.dueDate));

                  if (reminders.isEmpty && notifications.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No notifications or upcoming reminders.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (notifications.isNotEmpty) ...[
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text(
                            'Shared expense notifications',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        ...notifications.map(
                          (notification) => _ExpenseNotificationCard(
                            data: notification.data(),
                            onRead: () async {
                              if (notification.data()['isRead'] == true) return;
                              try {
                                await dashboardController.markNotificationRead(
                                  notification.id,
                                );
                              } catch (error) {
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Could not mark notification read: $error',
                                    ),
                                  ),
                                );
                              }
                            },
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Due dates',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (reminders.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('No upcoming due dates.'),
                        )
                      else
                        ...reminders.map(
                          (reminder) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _ReminderCard(reminder: reminder),
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class _ExpenseNotificationCard extends StatelessWidget {
  const _ExpenseNotificationCard({
    required this.data,
    required this.onRead,
  });

  final Map<String, dynamic> data;
  final VoidCallback onRead;

  @override
  Widget build(BuildContext context) {
    final isRead = data['isRead'] == true;
    return Card(
      color: isRead ? null : const Color(0xFFEAF7F3),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: onRead,
        leading: Icon(
          isRead ? Icons.receipt_long_outlined : Icons.notifications_active,
          color: const Color(0xFF079F78),
        ),
        title: Text(data['title']?.toString() ?? 'Shared expense'),
        subtitle: Text(data['body']?.toString() ?? ''),
        trailing: Icon(
          isRead ? Icons.done : Icons.fiber_new,
          color: isRead ? Colors.grey : const Color(0xFF079F78),
        ),
      ),
    );
  }
}

class _Reminder {
  const _Reminder({
    required this.title,
    required this.personName,
    required this.dueDate,
    required this.isOverdue,
    required this.onTap,
    this.amount,
    this.currency = 'PKR',
  });

  final String title;
  final String personName;
  final DateTime dueDate;
  final bool isOverdue;
  final VoidCallback onTap;
  final double? amount;
  final String currency;
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({required this.reminder});

  final _Reminder reminder;

  @override
  Widget build(BuildContext context) {
    final color = reminder.isOverdue ? Colors.red : const Color(0xFF079F78);
    final dueDate =
        '${reminder.dueDate.day.toString().padLeft(2, '0')}/'
        '${reminder.dueDate.month.toString().padLeft(2, '0')}/'
        '${reminder.dueDate.year}';
    return Card(
      child: ListTile(
        onTap: reminder.onTap,
        leading: Icon(Icons.notifications_active_outlined, color: color),
        title: Text(reminder.title),
        subtitle: Text(
          '${reminder.isOverdue ? 'Overdue' : 'Due'} $dueDate · '
          '${reminder.personName}'
          '${reminder.amount == null ? '' : ' · ${reminder.currency} ${reminder.amount!.toStringAsFixed(2)}'}',
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}
