import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:hisabmateapp/controllers/auth_controller.dart';
import 'package:hisabmateapp/models/google_auth_model.dart';
import 'package:hisabmateapp/screens/login_screen.dart';
import 'package:hisabmateapp/screens/signup_screen.dart';
import 'package:hisabmateapp/screens/splash_screen.dart';
import 'package:material_ui/material_ui.dart' as mui;

class _FakeAuthController extends GetxController implements AuthController {
  @override
  final RxBool isLoading = false.obs;

  Future<bool> Function()? onLoginWithGoogle;

  @override
  Future<void> register({
    required String fullName,
    required String email,
    required String password,
  }) async {}

  @override
  Future<bool> login({required String email, required String password}) async {
    return false;
  }

  @override
  Future<bool> loginWithGoogle() async {
    if (onLoginWithGoogle != null) {
      return onLoginWithGoogle!();
    }
    return false;
  }

  @override
  Future<void> logout() async {}

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUserInfo implements UserInfo {
  @override
  final String providerId;

  _FakeUserInfo(this.providerId);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUser implements User {
  @override
  final bool emailVerified;

  @override
  final List<UserInfo> providerData;

  _FakeUser({required this.emailVerified, required this.providerData});

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

mui.Widget _wrapWithGetApp({
  required mui.Widget home,
  List<GetPage<dynamic>>? getPages,
}) {
  return GetMaterialApp(
    localizationsDelegates: const [mui.DefaultMaterialLocalizations.delegate],
    builder: (context, child) {
      return mui.Theme(
        data: mui.ThemeData(primarySwatch: mui.Colors.green),
        child: mui.ScaffoldMessenger(
          child: child ?? const mui.SizedBox.shrink(),
        ),
      );
    },
    getPages:
        getPages ??
        [
          GetPage(
            name: '/onboarding',
            page: () => const mui.Scaffold(body: mui.Text('Onboarding Route')),
          ),
          GetPage(
            name: '/login',
            page: () => const mui.Scaffold(body: mui.Text('Login Route')),
          ),
          GetPage(
            name: '/home',
            page: () => const mui.Scaffold(body: mui.Text('Home Route')),
          ),
        ],
    home: home,
  );
}

void main() {
  testWidgets('registration rejects passwords that do not match', (
    tester,
  ) async {
    Get.testMode = true;
    Get.put<AuthController>(_FakeAuthController());
    addTearDown(Get.reset);

    await tester.pumpWidget(
      const mui.MaterialApp(
        localizationsDelegates: [mui.DefaultMaterialLocalizations.delegate],
        home: SignUpScreen(),
      ),
    );

    final fields = find.byType(mui.TextFormField);
    await tester.enterText(fields.at(0), 'Student Name');
    await tester.enterText(fields.at(1), 'student@example.com');
    await tester.enterText(fields.at(2), 'password123');
    await tester.enterText(fields.at(3), 'different123');
    await tester.tap(find.text('Create Account'));
    await tester.pump();

    expect(find.text('Passwords do not match'), findsOneWidget);
  });

  testWidgets('splash screen navigates to onboarding when signed out', (
    tester,
  ) async {
    Get.testMode = true;
    addTearDown(Get.reset);

    await tester.pumpWidget(
      _wrapWithGetApp(
        home: SplashScreen(
          currentUserProvider: () => null,
          splashDuration: const Duration(milliseconds: 50),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Onboarding Route'), findsOneWidget);
  });

  testWidgets('splash screen sends unverified password user to login', (
    tester,
  ) async {
    Get.testMode = true;
    addTearDown(Get.reset);

    await tester.pumpWidget(
      _wrapWithGetApp(
        home: SplashScreen(
          currentUserProvider: () => _FakeUser(
            emailVerified: false,
            providerData: [_FakeUserInfo('password')],
          ),
          splashDuration: const Duration(milliseconds: 50),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(find.text('Login Route'), findsOneWidget);
  });

  testWidgets('splash screen sends Google-authenticated user to home', (
    tester,
  ) async {
    Get.testMode = true;
    addTearDown(Get.reset);

    await tester.pumpWidget(
      _wrapWithGetApp(
        home: SplashScreen(
          currentUserProvider: () => _FakeUser(
            emailVerified: false,
            providerData: [_FakeUserInfo('google.com')],
          ),
          splashDuration: const Duration(milliseconds: 50),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(find.text('Home Route'), findsOneWidget);
  });

  testWidgets('login screen surfaces Google Sign-In failure messages', (
    tester,
  ) async {
    Get.testMode = true;
    final fakeAuth = _FakeAuthController()
      ..onLoginWithGoogle = () async {
        throw const GoogleSignInFailureException(
          'Google Sign-In configuration missing SHA-1.',
          code: 'clientConfigurationError',
        );
      };
    Get.put<AuthController>(fakeAuth);
    addTearDown(Get.reset);

    await tester.pumpWidget(_wrapWithGetApp(home: const LoginScreen()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();

    expect(
      find.text('Google Sign-In configuration missing SHA-1.'),
      findsOneWidget,
    );
  });

  testWidgets('login screen navigates home on successful Google Sign-In', (
    tester,
  ) async {
    Get.testMode = true;
    final fakeAuth = _FakeAuthController()
      ..onLoginWithGoogle = () async => true;
    Get.put<AuthController>(fakeAuth);
    addTearDown(Get.reset);

    await tester.pumpWidget(_wrapWithGetApp(home: const LoginScreen()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('Home Route'), findsOneWidget);
  });

  test('GoogleAuthModel maps configuration errors and resolves serverClientId', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    expect(
      GoogleAuthModel.resolveServerClientId(null),
      GoogleAuthModel.defaultServerClientId,
    );
    expect(
      GoogleAuthModel.mapGoogleSignInExceptionMessage(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.clientConfigurationError,
        ),
      ),
      contains('SHA-1'),
    );
  });
}
