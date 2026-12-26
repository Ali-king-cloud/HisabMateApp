import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class SplashScreen extends StatefulWidget {
  final User? Function()? currentUserProvider;
  final Duration splashDuration;

  const SplashScreen({
    super.key,
    this.currentUserProvider,
    this.splashDuration = const Duration(seconds: 3),
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  static const _splashImages = [
    'assets/splash_screen1.png',
    'assets/splash_screen2.jpeg',
    'assets/splash_screen3.png',
  ];

  int _currentIndex = 0;
  bool _precachedImages = false;
  Timer? _cycleTimer;
  Timer? _navigationTimer;

  @override
  void initState() {
    super.initState();

    _cycleTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _currentIndex = (_currentIndex + 1) % _splashImages.length;
      });
    });

    _navigationTimer = Timer(widget.splashDuration, () {
      _cycleTimer?.cancel();
      if (!mounted) return;

      final user = _resolveCurrentUser();
      if (user == null) {
        Get.offAllNamed('/onboarding');
        return;
      }

      final isVerifiedOrOAuth =
          user.emailVerified ||
          user.providerData.any(
            (provider) => provider.providerId != 'password',
          );
      Get.offAllNamed(isVerifiedOrOAuth ? '/home' : '/login');
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precachedImages) return;
    _precachedImages = true;
    for (final path in _splashImages) {
      unawaited(precacheImage(AssetImage(path), context, onError: (_, _) {}));
    }
  }

  User? _resolveCurrentUser() {
    final provider = widget.currentUserProvider;
    if (provider != null) {
      return provider();
    }
    if (Firebase.apps.isEmpty) {
      return null;
    }
    return FirebaseAuth.instance.currentUser;
  }

  @override
  void dispose() {
    _cycleTimer?.cancel();
    _navigationTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final splashImage = _splashImages[_currentIndex];

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: Image.asset(
              splashImage,
              key: ValueKey<String>(splashImage),
              width: double.infinity,
              height: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => _buildFallback(),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 28,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_splashImages.length, (index) {
                final isActive = index == _currentIndex;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: isActive ? 24 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: isActive ? 1 : 0.4),
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFallback() {
    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF005A0A), Color(0xFF008014), Color(0xFF005A0A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(25),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(35),
              boxShadow: [
                BoxShadow(
                  color: Colors.white.withValues(alpha: 0.4),
                  blurRadius: 30,
                  spreadRadius: 5,
                ),
              ],
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(
                  Icons.account_balance_wallet,
                  size: 120,
                  color: Color(0xFF006400),
                ),
                Positioned(
                  right: -12,
                  bottom: 15,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'H',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF006400),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 35),
          const Text(
            'HisabMate',
            style: TextStyle(
              fontSize: 52,
              fontWeight: FontWeight.bold,
              color: Colors.white,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Smart Expense & Debt Manager',
            style: TextStyle(fontSize: 19, color: Colors.white),
          ),
        ],
      ),
    );
  }
}
