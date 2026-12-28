import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
// GetMaterialApp's theme parameter requires Flutter's ThemeData type.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' as mui;

import 'controllers/borrowed_items_controller.dart';
import 'controllers/auth_controller.dart';
import 'controllers/dashboard_controller.dart';
import 'controllers/debt_controller.dart';
import 'controllers/friends_controller.dart';
import 'database/firestore_database.dart';
import 'database/assistant_repository.dart';
import 'database/sqflite_initializer.dart';
import 'database/sync_service.dart'; 
import 'firebase_options.dart';
import 'screens/demo_mode_screen.dart';
import 'screens/forgot_password_screen.dart';
import 'screens/friends_screen.dart';
import 'screens/login_screen.dart';
import 'screens/main_shell_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/signup_screen.dart';
import 'screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeSqflite();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Initialize Firebase Authentication and restore any persisted user session.
  await FirebaseAuth.instance.authStateChanges().first.timeout(
    const Duration(seconds: 5),
    onTimeout: () => FirebaseAuth.instance.currentUser,
  );
  runApp(const HisabMateApp());
}

class HisabMateApp extends StatelessWidget {
  const HisabMateApp({super.key});

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'HisabMate',
      initialBinding: BindingsBuilder(() {
        final database = FirestoreDatabase();
        Get.put<FirestoreDatabase>(database);
        Get.create<AssistantRepository>(() => AssistantRepository(database));
        final syncService = SyncService(firestoreDatabase: database);
        Get.put<SyncService>(syncService);
        unawaited(syncService.start());
        Get.put(AuthController(database: database));
        Get.put(DebtController(database: database));
        Get.put(FriendsController(database: database));
        Get.put(BorrowedItemsController(database: database));
        Get.put(DashboardController(database: database));
      }),
      theme: ThemeData(primarySwatch: Colors.green),
      localizationsDelegates: const [mui.DefaultMaterialLocalizations.delegate],
      builder: (context, child) {
        return mui.Theme(
          data: mui.ThemeData(primarySwatch: mui.Colors.green),
          child: mui.ScaffoldMessenger(
            child: child ?? const mui.SizedBox.shrink(),
          ),
        );
      },
      home: const SplashScreen(),
      getPages: [
        GetPage(name: '/onboarding', page: () => const OnboardingScreen()),
        GetPage(name: '/login', page: () => const LoginScreen()),
        GetPage(name: '/demo', page: () => const DemoModeScreen()),
        GetPage(name: '/friends', page: () => const FriendsScreen()),
        GetPage(name: '/profile', page: () => const ProfileScreen()),
        GetPage(name: '/signup', page: () => const SignUpScreen()),
        GetPage(
          name: '/forgot-password',
          page: () => const ForgotPasswordScreen(),
        ),
        GetPage(name: '/home', page: () => const MainShellScreen()),
      ],
    );
  }
}
