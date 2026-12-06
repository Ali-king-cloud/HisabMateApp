import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hisabmateapp/controllers/auth_controller.dart';
import 'package:hisabmateapp/screens/signup_screen.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAuthController extends GetxController implements AuthController {
  @override
  final RxBool isLoading = false.obs;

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
    return false;
  }

  @override
  Future<void> logout() async {}

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('registration rejects passwords that do not match', (
    tester,
  ) async {
    Get.testMode = true;
    Get.put<AuthController>(_FakeAuthController());
    addTearDown(Get.reset);

    await tester.pumpWidget(const MaterialApp(home: SignUpScreen()));

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Student Name');
    await tester.enterText(fields.at(1), 'student@example.com');
    await tester.enterText(fields.at(2), 'password123');
    await tester.enterText(fields.at(3), 'different123');
    await tester.tap(find.text('Create Account'));
    await tester.pump();

    expect(find.text('Passwords do not match'), findsOneWidget);
  });
}
