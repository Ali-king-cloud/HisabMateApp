import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

class GoogleSignInFailureException implements Exception {
  final String message;
  final String? code;

  const GoogleSignInFailureException(this.message, {this.code});

  @override
  String toString() => message;
}

class GoogleAuthModel {
  /// Web OAuth 2.0 Client ID (client_type: 3 in android/app/google-services.json),
  /// required by google_sign_in v7 on Android to obtain an ID token for Firebase.
  static const String defaultServerClientId =
      '23671186104-ggg6kn11s6kgehm1klkfi739p3iu8c5h.apps.googleusercontent.com';

  final FirebaseAuth _auth;
  static Future<void>? _googleInitFuture;
  static String? _initializedServerClientId;

  GoogleAuthModel({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  static String? resolveServerClientId(String? explicitServerClientId) {
    if (explicitServerClientId != null &&
        explicitServerClientId.trim().isNotEmpty) {
      return explicitServerClientId.trim();
    }
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      return defaultServerClientId;
    }
    return null;
  }

  @visibleForTesting
  static String mapGoogleSignInExceptionMessage(GoogleSignInException e) {
    switch (e.code) {
      case GoogleSignInExceptionCode.clientConfigurationError:
        return 'Google Sign-In is not configured for this build. Add your Android SHA-1 fingerprint in Firebase Console and refresh google-services.json.';
      case GoogleSignInExceptionCode.providerConfigurationError:
        return 'Google Play Services or Credential Manager is unavailable or outdated on this device.';
      case GoogleSignInExceptionCode.uiUnavailable:
        return 'Google Sign-In UI could not be opened right now. Please try again.';
      case GoogleSignInExceptionCode.interrupted:
        return 'Google Sign-In was interrupted. Please try again.';
      case GoogleSignInExceptionCode.userMismatch:
        return 'The selected Google account does not match the active session. Try again.';
      case GoogleSignInExceptionCode.unknownError:
        return e.description?.trim().isNotEmpty == true
            ? e.description!.trim()
            : 'Google Sign-In failed due to an unknown configuration or network error.';
      case GoogleSignInExceptionCode.canceled:
        return 'Google Sign-In was canceled.';
    }
  }

  Future<void> _ensureGoogleSignInInitialized({
    String? clientId,
    String? serverClientId,
  }) {
    final effectiveServerClientId = resolveServerClientId(serverClientId);
    if (_googleInitFuture != null &&
        effectiveServerClientId != null &&
        _initializedServerClientId != effectiveServerClientId) {
      _googleInitFuture = null;
    }
    _initializedServerClientId ??= effectiveServerClientId;
    return _googleInitFuture ??= GoogleSignIn.instance
        .initialize(clientId: clientId, serverClientId: effectiveServerClientId)
        .catchError((Object error) {
          _googleInitFuture = null;
          _initializedServerClientId = null;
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
        throw GoogleSignInFailureException(
          'Google Sign-In is not supported on ${defaultTargetPlatform.name}. Please sign in with email and password or run on Android/Web.',
          code: 'unsupported-platform',
        );
      }

      final GoogleSignInAccount googleUser = await GoogleSignIn.instance
          .authenticate();

      final String? idToken = googleUser.authentication.idToken;
      String? accessToken;
      if (idToken == null) {
        final GoogleSignInClientAuthorization? authorization = await googleUser
            .authorizationClient
            .authorizationForScopes(const <String>['email']);
        accessToken = authorization?.accessToken;
      }

      if (idToken == null && accessToken == null) {
        throw const GoogleSignInFailureException(
          'Google did not return an authentication token. Verify your Firebase Web Client ID and Android SHA-1 fingerprint.',
          code: 'missing-token',
        );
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
      throw GoogleSignInFailureException(
        mapGoogleSignInExceptionMessage(e),
        code: e.code.name,
      );
    } on FirebaseAuthException catch (e) {
      if (kIsWeb &&
          (e.code == 'popup-closed-by-user' || e.code == 'user-cancelled')) {
        return null;
      }
      rethrow;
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
