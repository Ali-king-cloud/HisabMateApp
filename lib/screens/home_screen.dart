import 'ledger_screen.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/auth_controller.dart';
import '../controllers/dashboard_controller.dart';
import '../models/user_profile_model.dart';
import '../models/debt_model.dart';
import '../services/money.dart';
import '../controllers/debt_controller.dart';
import '../widgets/activity_card.dart';
import '../widgets/summary_card.dart';
import 'borrowed_items_screen.dart';
import 'debt_tracking_screen.dart';
import 'shared_expenses_screen.dart';
import 'notifications_screen.dart';
import 'smart_entry_screen.dart' show openSmartEntry;

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static const green = Color(0xFF079F78);
  static const red = Color(0xFFE94349);

  String _resolveGreetingName(User? user, UserProfileModel? profile) {
    final profileName = profile?.displayName.trim() ?? '';
    if (profileName.isNotEmpty) {
      return profileName;
    }
    final authName = user?.displayName?.trim() ?? '';
    if (authName.isNotEmpty) {
      return authName;
    }
    final email = user?.email?.trim() ?? '';
    if (email.contains('@')) {
      return email.split('@').first;
    }
    return 'there';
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

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'paid':
      case 'settled':
      case 'returned':
        return green;
      case 'overdue':
        return red;
      case 'pending sync':
        return const Color(0xFFF39A22);
      case 'partial':
      case 'active':
        return const Color(0xFF4846B9);
      default:
        return const Color(0xFFF39A22);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final dashboardController = Get.find<DashboardController>();

    return StreamBuilder<UserProfileModel?>(
      stream: user != null
          ? dashboardController.watchUserProfile(user.uid)
          : null,
      builder: (context, profileSnapshot) {
        final profile = profileSnapshot.data;
        final currency = profile?.defaultCurrency ?? 'PKR';
        final greetingName = _resolveGreetingName(user, profile);

        return Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 152),
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.account_balance_wallet,
                        color: green,
                        size: 30,
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'HisabMate',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                          color: green,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  const SharedExpensesScreen(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.receipt_long),
                        tooltip: 'Shared Expenses',
                      ),
                      IconButton(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (context) => const NotificationsScreen(),
                            ),
                          );
                        },
                        icon: user == null
                            ? const Icon(Icons.notifications_none)
                            : StreamBuilder<
                                QuerySnapshot<Map<String, dynamic>>
                              >(
                                stream: dashboardController.watchNotifications(
                                  unreadOnly: true,
                                ),
                                builder: (context, snapshot) {
                                  final unreadCount =
                                      snapshot.data?.docs.length ?? 0;
                                  return Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      const Icon(Icons.notifications_none),
                                      if (unreadCount > 0)
                                        Positioned(
                                          right: -7,
                                          top: -5,
                                          child: Container(
                                            constraints: const BoxConstraints(
                                              minWidth: 17,
                                              minHeight: 17,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                            ),
                                            decoration: const BoxDecoration(
                                              color: red,
                                              shape: BoxShape.circle,
                                            ),
                                            child: Center(
                                              child: Text(
                                                unreadCount > 9
                                                    ? '9+'
                                                    : '$unreadCount',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                        tooltip: 'Notifications and reminders',
                      ),
                      IconButton(
                        onPressed: () async {
                          final shouldLogout = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('Log out?'),
                              content: const Text(
                                'Are you sure you want to log out?',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('Cancel'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text('Log out'),
                                ),
                              ],
                            ),
                          );

                          if (shouldLogout != true) {
                            return;
                          }

                          try {
                            await Get.find<AuthController>().logout();
                            Get.offAllNamed('/onboarding');
                          } catch (error) {
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Could not log out: $error'),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.logout),
                        tooltip: 'Log out',
                      ),
                    ],
                  ),
                ),

                // Greeting
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hello, $greetingName',
                          style: const TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text(
                          'Track your shared expenses & debts',
                          style: TextStyle(color: Colors.black54),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                // Summary Cards
                StreamBuilder<List<DebtModel>>(
                  stream: user == null
                      ? null
                      : Get.find<DebtController>().watchDebts(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError || !snapshot.hasData) {
                      return const Center(
                        child: Text('Balances unavailable or loading'),
                      );
                    }
                    final debts = snapshot.data!;
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: SummaryCard(
                              title: 'To Receive',
                              amount: outstandingLabel(
                                debts,
                                'lent',
                                defaultCurrency: currency,
                              ),
                              label: 'Receivable',
                              color: green,
                              icon: Icons.arrow_upward,
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        const DebtTrackingScreen(
                                          initialFilter: 'lent',
                                        ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SummaryCard(
                              title: 'To Pay',
                              amount: outstandingLabel(
                                debts,
                                'borrowed',
                                defaultCurrency: currency,
                              ),
                              label: 'Payable',
                              color: red,
                              icon: Icons.arrow_downward,
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        const DebtTrackingScreen(
                                          initialFilter: 'borrowed',
                                        ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),

                const SizedBox(height: 16),

                // Quick Actions
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: _quickActionTile(
                          icon: Icons.groups_outlined,
                          label: 'Shared Bills',
                          color: green,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    const SharedExpensesScreen(),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _quickActionTile(
                          icon: Icons.payments_outlined,
                          label: 'Debt Tracker',
                          color: const Color(0xFF4846B9),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    const DebtTrackingScreen(),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _quickActionTile(
                          icon: Icons.inventory_2_outlined,
                          label: 'Borrowed Items',
                          color: const Color(0xFFF39A22),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    const BorrowedItemsScreen(),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // Recent Activity
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Recent Activity',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const LedgerScreen(),
                            ),
                          );
                        },
                        child: const Text('My expenses'),
                      ),
                    ],
                  ),
                ),

                // Activity List
                user == null
                    ? _emptyActivityState()
                    : StreamBuilder<List<Map<String, dynamic>>>(
                        stream: dashboardController.watchActivityRows(),
                        builder: (context, activitySnapshot) {
                          if (activitySnapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const Center(
                              child: CircularProgressIndicator(color: green),
                            );
                          }

                          if (activitySnapshot.hasError) {
                            return const Center(
                              child: Text(
                                'Unable to load recent activity.',
                                style: TextStyle(color: Colors.black54),
                              ),
                            );
                          }

                          final docs = activitySnapshot.data ?? [];
                          if (docs.isEmpty) {
                            return _emptyActivityState();
                          }

                          return ListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: docs.length,
                            itemBuilder: (context, index) {
                              final data = docs[index];
                              final title = data['title']?.toString() ?? '';
                              final subtitle =
                                  data['subtitle']?.toString() ?? '';
                              final amount = data['amount'] as num?;
                              final itemCurrency =
                                  data['currency']?.toString() ?? currency;
                              final status =
                                  data['status']?.toString() ?? 'Pending';

                              return ActivityCard(
                                name: title,
                                subtitle: subtitle,
                                amount: amount != null
                                    ? _formatAmount(
                                        amount,
                                        currency: itemCurrency,
                                      )
                                    : 'Item',
                                status: status,
                                color: _statusColor(status),
                              );
                            },
                          );
                        },
                      ),
              ],
            ),
          ),
          floatingActionButton: HomeActions(
            currency: currency,
            userName: greetingName == 'there' ? 'You' : greetingName,
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
        );
      },
    );
  }

  static Widget _emptyActivityState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 52,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 10),
            const Text(
              'No recent activity yet',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Colors.black54,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Tap + to add your first shared expense.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _quickActionTile({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class HomeActions extends StatelessWidget {
  const HomeActions({super.key, required this.currency, this.userName = 'You'});
  final String currency;
  final String userName;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      FloatingActionButton.extended(
        heroTag: 'smartEntry',
        backgroundColor: const Color(0xff113E31),
        foregroundColor: Colors.white,
        elevation: 2,
        tooltip: 'Ask about your finances or record a transaction',
        onPressed: () => openSmartEntry(context, currency, userName: userName),
        icon: const Icon(Icons.auto_awesome_rounded),
        label: const Text('AI Assistant'),
      ),
      const SizedBox(height: 12),
      FloatingActionButton(
        heroTag: null,
        backgroundColor: HomeScreen.green,
        foregroundColor: Colors.white,
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => const SharedExpensesScreen(),
            ),
          );
        },
        child: const Icon(Icons.add, size: 30),
      ),
    ],
  );
}
