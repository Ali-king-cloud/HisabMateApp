import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:get/get.dart';

import '../database/firestore_database.dart';
import '../models/auth_model.dart';
import '../models/google_auth_model.dart';

class AuthController extends GetxController {
  final AuthModel _authModel;
  final GoogleAuthModel _googleAuthModel;
  final FirestoreDatabase _database;

  AuthController({
    AuthModel? authModel,
    GoogleAuthModel? googleAuthModel,
    FirestoreDatabase? database,
  }) : _authModel = authModel ?? AuthModel(),
       _googleAuthModel = googleAuthModel ?? GoogleAuthModel(),
       _database = database ?? FirestoreDatabase();

  final RxBool isLoading = false.obs;

  Future<void> register({
    required String fullName,
    required String email,
    required String password,
  }) async {
    isLoading.value = true;
    try {
      final credential = await _authModel.register(
        fullName: fullName,
        email: email,
        password: password,
      );
      final user = credential.user;

      if (user == null) {
        throw StateError('Firebase did not return the registered user.');
      }

      try {
        await _database.saveUserProfile(<String, dynamic>{
          'uid': user.uid,
          'displayName': fullName,
          'email': user.email ?? email,
          'photoUrl': user.photoURL,
          'phoneNumber': user.phoneNumber,
          'authProviders': <String>['password'],
          'defaultCurrency': 'PKR',
          'summary': <String, dynamic>{
            'toReceive': 0,
            'toPay': 0,
            'netBalance': 0,
            'activeBorrowedItemsCount': 0,
          },
          'notificationPrefs': <String, dynamic>{
            'debtReminders': true,
            'itemReturnReminders': true,
            'expenseAlerts': true,
          },
          'fcmTokens': <String>[],
          'createdAt': FieldValue.serverTimestamp(),
        });
      } finally {
        await _authModel.signOut();
      }
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> login({required String email, required String password}) async {
    isLoading.value = true;
    try {
      final credential = await _authModel.login(
        email: email,
        password: password,
      );
      final user = credential.user;

      if (user == null) {
        throw StateError('Firebase did not return the logged-in user.');
      }

      await user.reload();
      final refreshedUser = _authModel.currentUser;
      if (refreshedUser == null) {
        throw StateError('The Firebase session ended during login.');
      }

      if (!refreshedUser.emailVerified) {
        try {
          await refreshedUser.sendEmailVerification();
        } finally {
          await _authModel.signOut();
        }
        return false;
      }

      await _database.saveUserProfile(<String, dynamic>{
        'uid': refreshedUser.uid,
        'displayName': refreshedUser.displayName ?? '',
        'email': refreshedUser.email ?? email,
        'photoUrl': refreshedUser.photoURL,
        'authProviders': refreshedUser.providerData
            .map((provider) => provider.providerId)
            .toList(),
      });

      return true;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    isLoading.value = true;
    try {
      await _authModel.sendPasswordResetEmail(email);
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> loginWithGoogle() async {
    isLoading.value = true;
    try {
      final user = await _googleAuthModel.signInWithGoogle();
      if (user == null) {
        return false;
      }

      await _database.saveUserProfile(<String, dynamic>{
        'uid': user.uid,
        'displayName': user.displayName ?? '',
        'email': user.email,
        'photoUrl': user.photoURL,
        'authProviders': user.providerData
            .map((provider) => provider.providerId)
            .toList(),
      });
      return true;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> logout() async {
    isLoading.value = true;
    try {
      await _googleAuthModel.signOut();
    } finally {
      isLoading.value = false;
    }
  }
}
