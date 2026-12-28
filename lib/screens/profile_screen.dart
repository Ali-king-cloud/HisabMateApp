import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/auth_controller.dart';
import '../controllers/dashboard_controller.dart';
import '../models/user_profile_model.dart';
import '../models/debt_model.dart';
import '../controllers/debt_controller.dart';
import '../services/money.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  static const Color green = Color(0xFF079F78);
  static const Color ink = Color(0xFF183B34);
  static const Color canvas = Color(0xFFF4F8F6);

  String _displayName(User user, UserProfileModel? profile) {
    final name = profile?.displayName.trim();
    if (name != null && name.isNotEmpty) return name;

    final authName = user.displayName?.trim();
    if (authName != null && authName.isNotEmpty) return authName;

    final email = user.email?.trim();
    if (email != null && email.contains('@')) return email.split('@').first;
    return 'HisabMate user';
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty);
    final initials = parts.take(2).map((part) => part[0].toUpperCase()).join();
    return initials.isEmpty ? 'HM' : initials;
  }

  String _memberSince(DateTime? date) {
    if (date == null) return 'Welcome to HisabMate';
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
    return 'Member since ${months[date.month - 1]} ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return Scaffold(
        backgroundColor: canvas,
        appBar: AppBar(
          title: const Text('Profile'),
          backgroundColor: canvas,
          foregroundColor: ink,
          elevation: 0,
        ),
        body: const Center(child: Text('Sign in to view your profile.')),
      );
    }

    final dashboardController = Get.find<DashboardController>();
    return Scaffold(
      backgroundColor: canvas,
      appBar: AppBar(
        title: const Text(
          'My profile',
          style: TextStyle(fontWeight: FontWeight.w700, color: ink),
        ),
        backgroundColor: canvas,
        foregroundColor: ink,
        elevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<UserProfileModel?>(
          stream: dashboardController.watchUserProfile(user.uid),
          builder: (context, snapshot) {
            final profile = snapshot.data;
            final name = _displayName(user, profile);
            final email = profile?.email ?? user.email ?? 'No email added';
            final phone = profile?.phoneNumber ?? user.phoneNumber;
            final currency = profile?.defaultCurrency ?? 'PKR';
            final memberDate = profile?.createdAt ?? user.metadata.creationTime;
            final canResetPassword =
                user.email != null &&
                user.providerData.any(
                  (provider) => provider.providerId == 'password',
                );

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  children: [
                    _profileHeader(
                      name: name,
                      email: email,
                      photoUrl: profile?.photoUrl ?? user.photoURL,
                      initials: _initials(name),
                      memberSince: _memberSince(memberDate),
                    ),
                    if (snapshot.hasError) ...[
                      const SizedBox(height: 12),
                      _messageCard(
                        icon: Icons.cloud_off_outlined,
                        message: 'Some profile details could not be loaded. Showing your account information instead.',
                      ),
                    ],
                    const SizedBox(height: 22),
                    const _SectionTitle(
                      title: 'Your money overview',
                      subtitle: 'A quick snapshot of your active balances',
                    ),
                    const SizedBox(height: 12),
                    StreamBuilder<List<DebtModel>>(
                      stream: Get.find<DebtController>().watchDebts(),
                      builder: (context, snapshot) {
                        if (snapshot.hasError || !snapshot.hasData) {
                          return const Text('Balances unavailable or loading');
                        }
                        final debts = snapshot.data!;
                        return Row(
                          children: [
                            Expanded(
                              child: _BalanceCard(
                                label: 'TO RECEIVE',
                                amount: outstandingLabel(
                                  debts,
                                  'lent',
                                  defaultCurrency: currency,
                                ),
                                icon: Icons.south_west_rounded,
                                color: green,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _BalanceCard(
                                label: 'TO PAY',
                                amount: outstandingLabel(
                                  debts,
                                  'borrowed',
                                  defaultCurrency: currency,
                                ),
                                icon: Icons.north_east_rounded,
                                color: const Color(0xFFE36A58),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 24),
                    const _SectionTitle(
                      title: 'Account details',
                      subtitle: 'The information linked to your account',
                    ),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFE8EFEB)),
                      ),
                      child: Column(
                        children: [
                          _DetailTile(
                            icon: Icons.email_outlined,
                            label: 'Email address',
                            value: email,
                          ),
                          const _TileDivider(),
                          _DetailTile(
                            icon: Icons.phone_outlined,
                            label: 'Phone number',
                            value: phone?.isNotEmpty == true
                                ? phone!
                                : 'Not added yet',
                          ),
                          const _TileDivider(),
                          _DetailTile(
                            icon: Icons.currency_exchange_rounded,
                            label: 'Default currency',
                            value: currency,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => _editProfileSettings(
                        context,
                        dashboardController,
                        name,
                        phone,
                      ),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit profile'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        foregroundColor: green,
                      ),
                    ),
                    const SizedBox(height: 24),
                    const _SectionTitle(
                      title: 'Security',
                      subtitle: 'Keep your account safe',
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFE8EFEB)),
                      ),
                      child: Row(
                        children: [
                          const _IconBadge(
                            icon: Icons.lock_outline_rounded,
                            color: Color(0xFF5666C2),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Password',
                                  style: TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  canResetPassword
                                      ? 'Send a reset link to your email'
                                      : 'Managed by your sign-in provider',
                                  style: const TextStyle(
                                    color: Colors.black54,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (canResetPassword)
                            TextButton(
                              onPressed: () =>
                                  _sendPasswordReset(context, user.email!),
                              child: const Text('Reset'),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    OutlinedButton.icon(
                      onPressed: () => _confirmSignOut(context),
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Log out'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFCA4D4D),
                        side: const BorderSide(color: Color(0xFFE8CACA)),
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _editProfileSettings(
    BuildContext context,
    DashboardController controller,
    String displayName,
    String? phoneNumber,
  ) async {
    final nameController = TextEditingController(text: displayName);
    final phoneController = TextEditingController(text: phoneNumber ?? '');
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit profile'),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Display name'),
                  validator: (value) => value?.trim().isNotEmpty == true
                      ? null
                      : 'Enter your name.',
                ),
                TextFormField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone number (optional)',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              try {
                await controller.updateUserSettings(
                  displayName: nameController.text,
                  phoneNumber: phoneController.text,
                );
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext, true);
                }
              } catch (error) {
                if (!dialogContext.mounted) return;
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  SnackBar(content: Text('Could not update profile: $error')),
                );
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    nameController.dispose();
    phoneController.dispose();
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile updated')));
    }
  }

  Widget _profileHeader({
    required String name,
    required String email,
    required String? photoUrl,
    required String initials,
    required String memberSince,
  }) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF079F78), Color(0xFF08745F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: green.withValues(alpha: 0.18),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.65)),
            ),
            child: ClipOval(
              child: photoUrl != null && photoUrl.isNotEmpty
                  ? Image.network(
                      photoUrl,
                      width: 76,
                      height: 76,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          _avatarFallback(initials),
                    )
                  : _avatarFallback(initials),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.84),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(
                    memberSince,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _avatarFallback(String initials) {
    return Container(
      width: 76,
      height: 76,
      alignment: Alignment.center,
      color: const Color(0xFFD8F4E9),
      child: Text(
        initials,
        style: const TextStyle(
          color: Color(0xFF08745F),
          fontSize: 23,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _messageCard({required IconData icon, required String message}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E8),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF9A6B20), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Color(0xFF76541C), fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _sendPasswordReset(BuildContext context, String email) async {
    try {
      await Get.find<AuthController>().sendPasswordResetEmail(email);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password reset email sent.')),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not send reset email: $error')),
      );
    }
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final shouldSignOut = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You can sign back in to access your account.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (shouldSignOut != true) return;

    try {
      await Get.find<AuthController>().logout();
      Get.offAllNamed('/onboarding');
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not log out: $error')));
    }
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: ProfileScreen.ink,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: const TextStyle(color: Colors.black54, fontSize: 12),
        ),
      ],
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    required this.label,
    required this.amount,
    required this.icon,
    required this.color,
  });

  final String label;
  final String amount;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE8EFEB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _IconBadge(icon: icon, color: color),
              const Spacer(),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                color: Color(0xFFB6C5BF),
                size: 13,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            label,
            style: const TextStyle(
              color: Colors.black54,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              amount,
              style: const TextStyle(
                color: ProfileScreen.ink,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailTile extends StatelessWidget {
  const _DetailTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          _IconBadge(icon: icon, color: ProfileScreen.green),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Colors.black54, fontSize: 11),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ProfileScreen.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TileDivider extends StatelessWidget {
  const _TileDivider();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(left: 64),
      child: Divider(height: 1, color: Color(0xFFEEF2F0)),
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: 19),
    );
  }
}
