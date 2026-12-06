import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

class GoogleAuthModel {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  static Future<void>? _googleInitFuture;

  Future<void> _ensureGoogleSignInInitialized({
    String? clientId,
    String? serverClientId,
  }) {
    return _googleInitFuture ??= GoogleSignIn.instance
        .initialize(clientId: clientId, serverClientId: serverClientId)
        .catchError((Object error) {
          _googleInitFuture = null;
          throw error;
        });
  }

  // Google Sign-In
  Future<User?> signInWithGoogle({
    String? clientId,
    String? serverClientId,
  }) async {
    try {
      if (kIsWeb) {
        final UserCredential userCredential = await _auth.signInWithPopup(
          GoogleAuthProvider(),
        );
        return userCredential.user;
      }

      await _ensureGoogleSignInInitialized(
        clientId: clientId,
        serverClientId: serverClientId,
      );

      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw UnsupportedError(
          'Google Sign-In authenticate() is not supported on this platform.',
        );
      }

      final GoogleSignInAccount googleUser = await GoogleSignIn.instance
          .authenticate();

      final String? idToken = googleUser.authentication.idToken;
      final GoogleSignInClientAuthorization? authorization = await googleUser
          .authorizationClient
          .authorizationForScopes(const <String>['email']);
      final String? accessToken = authorization?.accessToken;

      if (idToken == null && accessToken == null) {
        throw StateError('Missing Google authentication tokens.');
      }

      final OAuthCredential credential = GoogleAuthProvider.credential(
        idToken: idToken,
        accessToken: accessToken,
      );

      final UserCredential userCredential = await _auth.signInWithCredential(
        credential,
      );

      return userCredential.user;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return null; // User canceled sign-in.
      }
      debugPrint('GoogleSignInException (${e.code}): ${e.description}');
      return null;
    } catch (e) {
      debugPrint('Google Sign-In error: $e');
      return null;
    }
  }

  // Sign-Out
  Future<void> signOut() async {
    if (!kIsWeb) {
      try {
        await _ensureGoogleSignInInitialized();
        await GoogleSignIn.instance.signOut();
      } catch (e) {
        debugPrint('Google sign-out skipped: $e');
      }
    }
    await _auth.signOut();
  }

  // Current user
  User? get currentUser => _auth.currentUser;

  // Auth state stream
  Stream<User?> get authStateChanges => _auth.authStateChanges();
}
