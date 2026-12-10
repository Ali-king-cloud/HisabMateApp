import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/auth_controller.dart';
import '../controllers/dashboard_controller.dart';
import 'borrowed_items_screen.dart';
import 'debt_tracking_screen.dart';
import 'shared_expenses_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static const green = Color(0xFF079F78);
  static const red = Color(0xFFE94349);

  String _resolveGreetingName(User? user, Map<String, dynamic>? profile) {
    final profileName = profile?['displayName']?.toString().trim() ?? '';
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

    return Scaffold(
      body: SafeArea(
        child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: user != null
              ? dashboardController.watchUserProfile(user.uid)
              : null,
          builder: (context, profileSnapshot) {
            final profile = profileSnapshot.data?.data();
            final summary = profile?['summary'] as Map<String, dynamic>?;
            final currency = profile?['defaultCurrency']?.toString() ?? 'PKR';
            final toReceive = (summary?['toReceive'] as num?) ?? 0;
            final toPay = (summary?['toPay'] as num?) ?? 0;
            final greetingName = _resolveGreetingName(user, profile);

            return Column(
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
                      const Icon(Icons.notifications_none),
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

                const SizedBox(height: 18),

                // Summary Cards
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const DebtTrackingScreen(
                                  initialFilter: 'lent',
                                ),
                              ),
                            );
                          },
                          child: summaryCard(
                            'To Receive',
                            _formatAmount(toReceive, currency: currency),
                            'Receivable',
                            green,
                            Icons.arrow_upward,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const DebtTrackingScreen(
                                  initialFilter: 'borrowed',
                                ),
                              ),
                            );
                          },
                          child: summaryCard(
                            'To Pay',
                            _formatAmount(toPay, currency: currency),
                            'Payable',
                            red,
                            Icons.arrow_downward,
                          ),
                        ),
                      ),
                    ],
                  ),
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
                              builder: (context) =>
                                  const SharedExpensesScreen(),
                            ),
                          );
                        },
                        child: const Text('View All'),
                      ),
                    ],
                  ),
                ),

                // Activity List
                Expanded(
                  child: user == null
                      ? _emptyActivityState()
                      : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: dashboardController.watchActivities(),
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

                            final docs = activitySnapshot.data?.docs ?? [];
                            if (docs.isEmpty) {
                              return _emptyActivityState();
                            }

                            return ListView.builder(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              itemCount: docs.length,
                              itemBuilder: (context, index) {
                                final data = docs[index].data();
                                final title = data['title']?.toString() ?? '';
                                final subtitle =
                                    data['subtitle']?.toString() ?? '';
                                final amount = data['amount'] as num?;
                                final itemCurrency =
                                    data['currency']?.toString() ?? currency;
                                final status =
                                    data['status']?.toString() ?? 'Pending';

                                return activityCard(
                                  title,
                                  subtitle,
                                  amount != null
                                      ? _formatAmount(
                                          amount,
                                          currency: itemCurrency,
                                        )
                                      : 'Item',
                                  status,
                                  _statusColor(status),
                                );
                              },
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),

      // Floating Button
      floatingActionButton: FloatingActionButton(
        backgroundColor: green,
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
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,

      // Bottom Navigation
      bottomNavigationBar: BottomAppBar(
        color: Colors.white,
        shape: const CircularNotchedRectangle(),
        notchMargin: 8,
        child: SizedBox(
          height: 55,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              navIcon(Icons.home, green),
              navIcon(Icons.people_outline, Colors.grey),
              const SizedBox(width: 45),
              navIcon(Icons.notifications_none, Colors.grey),
              navIcon(Icons.person_outline, Colors.grey),
            ],
          ),
        ),
      ),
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

  // Summary Card
  static Widget summaryCard(
    String title,
    String amount,
    String label,
    Color color,
    IconData icon,
  ) {
    return Container(
      height: 125,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(13),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.25),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Icon(icon, color: Colors.white, size: 18),
            ],
          ),
          const Spacer(),
          Text(
            title,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            amount,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // Navigation Icon
  static Widget navIcon(IconData icon, Color color) {
    return IconButton(
      onPressed: () {},
      icon: Icon(icon, color: color, size: 23),
    );
  }
}

// Activity Card
Widget activityCard(
  String name,
  String subtitle,
  String amount,
  String status,
  Color color,
) {
  return Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(13),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.06),
          blurRadius: 8,
          offset: const Offset(0, 3),
        ),
      ],
    ),
    child: Row(
      children: [
        const CircleAvatar(
          backgroundColor: Color(0xFFE9EAF5),
          child: Icon(Icons.person, color: Color(0xFF292B65)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 11, color: Colors.black54),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              amount,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
            ),
            const SizedBox(height: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Text(
                status,
                style: const TextStyle(color: Colors.white, fontSize: 10),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
