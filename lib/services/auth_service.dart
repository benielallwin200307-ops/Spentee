import 'dart:convert';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../config/backend_config.dart';

/// Normalized authentication session outcome for UI and state transitions.
class AuthSessionResult {
  final String uid;
  final String displayName;
  final String email;
  final bool isAnonymous;
  final bool emailVerificationPending;

  const AuthSessionResult({
    required this.uid,
    this.displayName = '',
    this.email = '',
    this.isAnonymous = false,
    this.emailVerificationPending = false,
  });

  factory AuthSessionResult.fromFirebaseUser(
    User user, {
    String fallbackName = '',
    String fallbackEmail = '',
  }) {
    final cleanFallbackName = fallbackName.trim();
    final resolvedName = user.displayName?.isNotEmpty == true
        ? user.displayName!
        : (cleanFallbackName.isNotEmpty
            ? cleanFallbackName
            : (user.isAnonymous
                ? 'Guest'
                : (user.email?.split('@').first ?? 'Spentee User')));
    return AuthSessionResult(
      uid: user.uid,
      displayName: resolvedName,
      email: user.email ?? fallbackEmail,
      isAnonymous: user.isAnonymous,
      emailVerificationPending:
          AuthService.shouldEnforceVerificationForUser(user),
    );
  }
}

/// Result returned when linking a Google credential to an anonymous guest user.
class GuestGoogleLinkResult {
  final UserCredential? userCredential;
  final AuthSessionResult? linkedSession;
  final OAuthCredential? conflictCredential;
  final String? conflictEmail;
  final Future<AuthSessionResult> Function()? testConflictSignIn;

  const GuestGoogleLinkResult({
    this.userCredential,
    this.linkedSession,
    this.conflictCredential,
    this.conflictEmail,
    this.testConflictSignIn,
  });

  bool get hasConflict =>
      conflictCredential != null || testConflictSignIn != null;
}

/// Centralized Firebase Authentication and Google Sign-In service
/// utilizing Android Credential Manager.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  FirebaseAuth get _auth => FirebaseAuth.instance;

  /// Web OAuth Client ID from google-services.json for Firebase ID token verification.
  static const String serverClientId =
      '46636408233-epfqboouuh20ucfnnfppm8ih45q0oem0.apps.googleusercontent.com';

  bool _initialized = false;
  bool _lastInitialVerificationEmailFailed = false;

  /// True if the most recent email/password sign-up failed to dispatch its
  /// initial verification email so the UI can warn the user to tap Resend.
  bool get lastInitialVerificationEmailFailed =>
      _lastInitialVerificationEmailFailed;

  @visibleForTesting
  Future<bool> Function({
    required String type,
    required String email,
    String? displayName,
    String? idToken,
  })? testBrandedEmailHandler;

  @visibleForTesting
  Future<AuthSessionResult> Function()? testSignInAsGuest;

  @visibleForTesting
  Future<AuthSessionResult> Function({
    required String email,
    required String password,
    required String fullName,
  })? testLinkGuestWithEmail;

  @visibleForTesting
  Future<GuestGoogleLinkResult?> Function()? testLinkGuestWithGoogle;

  @visibleForTesting
  Future<AuthSessionResult> Function({
    required String email,
    required String password,
  })? testSignInWithEmail;

  @visibleForTesting
  Future<AuthSessionResult?> Function()? testSignInWithGoogleForLogin;

  @visibleForTesting
  void resetTestingHooks() {
    testBrandedEmailHandler = null;
    testSignInAsGuest = null;
    testLinkGuestWithEmail = null;
    testLinkGuestWithGoogle = null;
    testSignInWithEmail = null;
    testSignInWithGoogleForLogin = null;
  }

  Future<bool> _trySendBrandedAuthEmail({
    required String type,
    required String email,
    String? displayName,
    String? idToken,
  }) async {
    if (testBrandedEmailHandler != null) {
      return await testBrandedEmailHandler!(
        type: type,
        email: email,
        displayName: displayName,
        idToken: idToken,
      );
    }

    final url = BackendConfig.getConfiguredAuthEmailUrl();
    if (url.isEmpty || !BackendConfig.isValidForCurrentBuild(url)) {
      return false;
    }

    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final req = await client.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      if (idToken != null && idToken.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
      }
      req.write(jsonEncode({
        'type': type,
        'email': email.trim().toLowerCase(),
        if (displayName != null && displayName.trim().isNotEmpty)
          'displayName': displayName.trim(),
      }));
      final resp = await req.close().timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        return true;
      }
      if (resp.statusCode == 429) {
        throw FirebaseAuthException(
          code: 'too-many-requests',
          message: 'Too many verification requests. Please wait a moment and try again.',
        );
      }
      return false;
    } on FirebaseAuthException {
      rethrow;
    } catch (e) {
      debugPrint('Branded auth email endpoint unavailable, using Firebase fallback: $e');
      return false;
    } finally {
      client?.close();
    }
  }

  /// Initialize Google Sign-In with Android Credential Manager support.
  Future<void> init() async {
    if (_initialized) return;
    try {
      await GoogleSignIn.instance.initialize(
        serverClientId: serverClientId,
      );
      _initialized = true;
    } catch (e) {
      debugPrint('Google Sign-In initialization error: $e');
    }
  }

  Future<void> _ensureInitialized() async {
    if (!_initialized) {
      await init();
    }
  }

  FirebaseAuth get auth => _auth;
  User? get currentUser {
    try {
      return _auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  Stream<User?> get authStateChanges {
    try {
      return _auth.authStateChanges().handleError((_) {});
    } catch (_) {
      return const Stream.empty();
    }
  }

  /// Email verification enforcement cutoff so pre-existing legacy email accounts
  /// are not silently locked out without an opportunity to verify.
  static final DateTime emailVerificationRolloutDate = DateTime.utc(2026, 12, 1);

  /// Returns true when [password] meets minimum security standards for sign-up.
  static String? validateSignUpPassword(String password) {
    if (password.isEmpty) {
      return 'Please enter a password.';
    }
    if (password.length < 6) {
      return 'Password must be at least 6 characters.';
    }
    if (password.length < 8) {
      return 'Password must be at least 8 characters and include letters and numbers.';
    }
    final hasLetter = RegExp(r'[A-Za-z]').hasMatch(password);
    final hasDigit = RegExp(r'[0-9]').hasMatch(password);
    if (!hasLetter || !hasDigit) {
      return 'Password must be at least 8 characters and include letters and numbers.';
    }
    return null;
  }

  /// Determines whether an email/password user must verify their email before
  /// accessing protected cloud sync and app features.
  /// Anonymous guest accounts, Google Sign-In users, and legacy pre-rollout
  /// email accounts are exempted.
  static bool shouldEnforceVerificationForUser(User user) {
    if (user.isAnonymous) return false;
    if (user.emailVerified) return false;
    final providers = user.providerData.map((p) => p.providerId).toList();
    if (providers.contains('google.com')) return false;
    if (!providers.contains('password')) return false;
    final createdAt = user.metadata.creationTime;
    if (createdAt != null && createdAt.isBefore(emailVerificationRolloutDate)) {
      return false;
    }
    return true;
  }

  bool get isCurrentUserVerificationPending {
    final user = currentUser;
    if (user == null) return false;
    return shouldEnforceVerificationForUser(user);
  }

  /// Sign in as an anonymous Firebase guest user.
  Future<UserCredential> signInAsGuest() async {
    return await _auth.signInAnonymously();
  }

  /// Session-normalized wrapper for Firebase Anonymous guest sign-in.
  Future<AuthSessionResult> performGuestSignIn() async {
    if (testSignInAsGuest != null) {
      return await testSignInAsGuest!();
    }
    final cred = await signInAsGuest();
    return AuthSessionResult.fromFirebaseUser(
      cred.user!,
      fallbackName: 'Guest',
    );
  }

  /// Session-normalized wrapper for linking email/password onto a guest UID.
  Future<AuthSessionResult> performGuestLinkWithEmail({
    required String email,
    required String password,
    required String fullName,
  }) async {
    if (testLinkGuestWithEmail != null) {
      return await testLinkGuestWithEmail!(
        email: email,
        password: password,
        fullName: fullName,
      );
    }
    final cred = await linkGuestWithEmail(
      email: email,
      password: password,
      fullName: fullName,
    );
    final user = _auth.currentUser ?? cred.user!;
    return AuthSessionResult.fromFirebaseUser(
      user,
      fallbackName: fullName,
      fallbackEmail: email.trim().toLowerCase(),
    );
  }

  /// Session-normalized wrapper for linking Google onto a guest UID.
  Future<GuestGoogleLinkResult?> performGuestLinkWithGoogle() async {
    if (testLinkGuestWithGoogle != null) {
      return await testLinkGuestWithGoogle!();
    }
    final res = await linkGuestWithGoogle();
    if (res == null || res.hasConflict) return res;
    final user = _auth.currentUser ?? res.userCredential?.user;
    if (user == null) return res;
    return GuestGoogleLinkResult(
      userCredential: res.userCredential,
      linkedSession: AuthSessionResult.fromFirebaseUser(user),
    );
  }

  /// Session-normalized sign-in after resolving a Google guest-link conflict.
  Future<AuthSessionResult> performResolveGoogleConflictSignIn(
    GuestGoogleLinkResult conflict,
  ) async {
    if (conflict.testConflictSignIn != null) {
      return await conflict.testConflictSignIn!();
    }
    final cred = await signInWithOAuthCredential(conflict.conflictCredential!);
    return AuthSessionResult.fromFirebaseUser(cred.user!);
  }

  /// Session-normalized wrapper for email/password sign-in.
  Future<AuthSessionResult> performSignInWithEmail({
    required String email,
    required String password,
  }) async {
    if (testSignInWithEmail != null) {
      return await testSignInWithEmail!(email: email, password: password);
    }
    final cred = await signInWithEmail(email: email, password: password);
    return AuthSessionResult.fromFirebaseUser(
      cred.user!,
      fallbackEmail: email.trim().toLowerCase(),
    );
  }

  /// Session-normalized wrapper for Google existing-account sign-in.
  Future<AuthSessionResult?> performSignInWithGoogleForLogin() async {
    if (testSignInWithGoogleForLogin != null) {
      return await testSignInWithGoogleForLogin!();
    }
    final cred = await signInWithGoogleForLogin();
    if (cred == null) return null;
    return AuthSessionResult.fromFirebaseUser(cred.user!);
  }

  /// Upgrade the current anonymous guest user by linking email/password
  /// credentials to the existing Firebase UID so all guest data stays intact.
  ///
  /// Throws [FirebaseAuthException] (`email-already-in-use` or
  /// `credential-already-in-use`) when that email already belongs to an
  /// existing account so callers can offer a safe sign-in or merge choice.
  Future<UserCredential> linkGuestWithEmail({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final user = currentUser;
    if (user == null || !user.isAnonymous) {
      throw FirebaseAuthException(
        code: 'no-guest-user',
        message: 'No active guest session found.',
      );
    }
    _lastInitialVerificationEmailFailed = false;
    final cleanEmail = email.trim().toLowerCase();
    final cleanName = fullName.trim();
    final emailCred = EmailAuthProvider.credential(
      email: cleanEmail,
      password: password,
    );
    final credential = await user.linkWithCredential(emailCred);
    final linkedUser = credential.user ?? _auth.currentUser;
    if (linkedUser != null) {
      if (cleanName.isNotEmpty) {
        await linkedUser.updateDisplayName(cleanName);
      }
      try {
        final token = await linkedUser.getIdToken(true);
        final sentBranded = await _trySendBrandedAuthEmail(
          type: 'verification',
          email: linkedUser.email ?? cleanEmail,
          displayName:
              cleanName.isNotEmpty ? cleanName : linkedUser.displayName,
          idToken: token,
        );
        if (!sentBranded) {
          await linkedUser.sendEmailVerification();
        }
        _lastInitialVerificationEmailFailed = false;
      } catch (e) {
        _lastInitialVerificationEmailFailed = true;
        debugPrint('Initial verification email send warning on link: $e');
      }
      try {
        await linkedUser.reload();
      } catch (_) {}
    }
    return credential;
  }

  /// Upgrade the current anonymous guest user by linking a Google account via
  /// Android Credential Manager.
  ///
  /// Returns `null` if cancelled. If the selected Google account already belongs
  /// to an existing Firebase user, returns a [GuestGoogleLinkResult] carrying
  /// [conflictCredential] and [conflictEmail] without terminating the guest
  /// session so the user can choose to sign in and/or merge safely.
  Future<GuestGoogleLinkResult?> linkGuestWithGoogle() async {
    final user = currentUser;
    if (user == null || !user.isAnonymous) {
      throw FirebaseAuthException(
        code: 'no-guest-user',
        message: 'No active guest session found.',
      );
    }
    await _ensureInitialized();
    try {
      final GoogleSignInAccount googleUser =
          await GoogleSignIn.instance.authenticate();
      final GoogleSignInAuthentication googleAuth = googleUser.authentication;
      final OAuthCredential credential = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
      );
      try {
        final linked = await user.linkWithCredential(credential);
        return GuestGoogleLinkResult(userCredential: linked);
      } on FirebaseAuthException catch (e) {
        if (e.code == 'credential-already-in-use' ||
            e.code == 'email-already-in-use') {
          return GuestGoogleLinkResult(
            conflictCredential: credential,
            conflictEmail: googleUser.email,
          );
        }
        rethrow;
      }
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      rethrow;
    }
  }

  /// Sign in with an existing [OAuthCredential] (used after resolving a Google
  /// guest-link account-already-exists conflict).
  Future<UserCredential> signInWithOAuthCredential(
    OAuthCredential credential,
  ) async {
    return await _auth.signInWithCredential(credential);
  }

  /// Create a new user with email and password, setting the display name and
  /// sending an email verification link.
  Future<UserCredential> signUpWithEmail({
    required String email,
    required String password,
    required String fullName,
  }) async {
    _lastInitialVerificationEmailFailed = false;
    final cleanEmail = email.trim().toLowerCase();
    final cleanName = fullName.trim();
    final credential = await _auth.createUserWithEmailAndPassword(
      email: cleanEmail,
      password: password,
    );

    final createdUser = credential.user;
    if (createdUser != null) {
      if (cleanName.isNotEmpty) {
        await createdUser.updateDisplayName(cleanName);
      }
      try {
        final token = await createdUser.getIdToken();
        final sentBranded = await _trySendBrandedAuthEmail(
          type: 'verification',
          email: createdUser.email ?? cleanEmail,
          displayName: cleanName.isNotEmpty ? cleanName : createdUser.displayName,
          idToken: token,
        );
        if (!sentBranded) {
          await createdUser.sendEmailVerification();
        }
        _lastInitialVerificationEmailFailed = false;
      } catch (e) {
        _lastInitialVerificationEmailFailed = true;
        debugPrint('Initial verification email send warning: $e');
      }
      await createdUser.reload();
    }

    return credential;
  }

  /// Sends a verification email to the currently signed-in user.
  Future<void> sendEmailVerification() async {
    final user = currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'No signed-in account found.',
      );
    }
    final token = await user.getIdToken();
    final sentBranded = await _trySendBrandedAuthEmail(
      type: 'verification',
      email: user.email ?? '',
      displayName: user.displayName,
      idToken: token,
    );
    if (!sentBranded) {
      await user.sendEmailVerification();
    }
    _lastInitialVerificationEmailFailed = false;
  }

  /// Reloads the Firebase user profile, refreshes the ID token once verified,
  /// and returns the latest verification state.
  Future<bool> reloadAndCheckEmailVerified() async {
    final user = currentUser;
    if (user == null) return false;
    await user.reload();
    final verified = _auth.currentUser?.emailVerified ?? false;
    if (verified) {
      try {
        await _auth.currentUser?.getIdToken(true);
      } catch (e) {
        debugPrint('Token refresh after verification warning: $e');
      }
    }
    return verified;
  }

  /// Sign in existing user with email and password.
  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  }) async {
    return await _auth.signInWithEmailAndPassword(
      email: email.trim().toLowerCase(),
      password: password,
    );
  }

  /// Authenticate using Google Android Credential Manager and Firebase credentials.
  /// Used for general sign in. Returns null if user cancelled.
  Future<UserCredential?> signInWithGoogle() async {
    await _ensureInitialized();
    try {
      final GoogleSignInAccount googleUser =
          await GoogleSignIn.instance.authenticate();
      final GoogleSignInAuthentication googleAuth = googleUser.authentication;
      final OAuthCredential credential = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
      );

      return await _auth.signInWithCredential(credential);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      rethrow;
    }
  }

  /// Sign in an existing Google user from the Login screen using Android Credential Manager.
  /// If the Google account does not already exist in Firebase Authentication,
  /// the transiently created auth record is immediately purged and a
  /// `FirebaseAuthException` with code 'user-not-found' is thrown,
  /// preventing unintended automatic account registration.
  Future<UserCredential?> signInWithGoogleForLogin() async {
    await _ensureInitialized();
    try {
      final GoogleSignInAccount googleUser =
          await GoogleSignIn.instance.authenticate();
      final GoogleSignInAuthentication googleAuth = googleUser.authentication;
      final OAuthCredential credential = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
      );

      final userCredential = await _auth.signInWithCredential(credential);

      // Verify if this is an existing registered user or a brand new account
      final isNew = userCredential.additionalUserInfo?.isNewUser ?? false;
      if (isNew) {
        // User tapped Login but has never registered on Sign Up: abort and purge transient user
        try {
          await userCredential.user?.delete();
        } catch (e) {
          debugPrint('Error deleting transient Google user on login: $e');
        }
        await signOut();
        throw FirebaseAuthException(
          code: 'user-not-found',
          message: 'No account found. Please sign up first.',
        );
      }

      return userCredential;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      rethrow;
    }
  }

  /// Sign up a new user using Google credentials on the Sign Up screen using Android Credential Manager.
  /// If the account already exists, the user is signed in to their existing account.
  Future<UserCredential?> signUpWithGoogle() async {
    await _ensureInitialized();
    try {
      final GoogleSignInAccount googleUser =
          await GoogleSignIn.instance.authenticate();
      final GoogleSignInAuthentication googleAuth = googleUser.authentication;
      final OAuthCredential credential = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
      );

      return await _auth.signInWithCredential(credential);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      rethrow;
    }
  }

  /// Send password reset email (uses branded template endpoint when configured,
  /// otherwise falls back transparently to Firebase Authentication).
  Future<void> sendPasswordReset(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    final sentBranded = await _trySendBrandedAuthEmail(
      type: 'password_reset',
      email: cleanEmail,
    );
    if (!sentBranded) {
      await _auth.sendPasswordResetEmail(email: cleanEmail);
    }
  }

  /// Sign out from both Firebase and Google.
  Future<void> signOut() async {
    try {
      await GoogleSignIn.instance.signOut();
    } catch (e) {
      debugPrint('Google Sign-In sign out error: $e');
    }
    try {
      await _auth.signOut();
    } catch (e) {
      debugPrint('Firebase sign out error: $e');
    }
  }

  /// Reauthenticates the signed-in user BEFORE wiping remote Firestore data so
  /// stale sessions never fail after cloud data deletion.
  Future<void> reauthenticateForDeletion({String? passwordForReauth}) async {
    final user = currentUser;
    if (user == null) return;

    final providers = user.providerData.map((p) => p.providerId).toList();
    final lastSignIn = user.metadata.lastSignInTime;
    final sessionIsFresh = lastSignIn != null &&
        DateTime.now().difference(lastSignIn) < const Duration(minutes: 4);

    if (providers.contains('password')) {
      if (passwordForReauth != null &&
          passwordForReauth.isNotEmpty &&
          user.email != null) {
        final credential = EmailAuthProvider.credential(
          email: user.email!,
          password: passwordForReauth,
        );
        await user.reauthenticateWithCredential(credential);
        return;
      }
      if (!sessionIsFresh) {
        throw FirebaseAuthException(
          code: 'requires-recent-login',
          message: 'Please confirm your password before deleting your account.',
        );
      }
      return;
    }

    if (providers.contains('google.com') && !sessionIsFresh) {
      await _ensureInitialized();
      try {
        final GoogleSignInAccount googleUser =
            await GoogleSignIn.instance.authenticate();
        final GoogleSignInAuthentication googleAuth = googleUser.authentication;
        final OAuthCredential credential = GoogleAuthProvider.credential(
          idToken: googleAuth.idToken,
        );
        await user.reauthenticateWithCredential(credential);
      } on GoogleSignInException catch (e) {
        if (e.code == GoogleSignInExceptionCode.canceled ||
            e.code == GoogleSignInExceptionCode.interrupted) {
          throw FirebaseAuthException(
            code: 'reauth-cancelled',
            message: 'Google re-authentication was cancelled.',
          );
        }
        rethrow;
      }
    }
  }

  /// Delete the current authenticated Firebase user account.
  /// Handles reauthentication if required (`requires-recent-login`).
  Future<void> deleteAccount({String? passwordForReauth}) async {
    final user = currentUser;
    if (user == null) return;

    try {
      await user.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        final providers = user.providerData.map((p) => p.providerId).toList();

        if (providers.contains('google.com')) {
          await _ensureInitialized();
          try {
            final GoogleSignInAccount googleUser =
                await GoogleSignIn.instance.authenticate();
            final GoogleSignInAuthentication googleAuth =
                googleUser.authentication;
            final OAuthCredential credential = GoogleAuthProvider.credential(
              idToken: googleAuth.idToken,
            );
            await user.reauthenticateWithCredential(credential);
            await user.delete();
          } on GoogleSignInException catch (e) {
            if (e.code == GoogleSignInExceptionCode.canceled ||
                e.code == GoogleSignInExceptionCode.interrupted) {
              throw FirebaseAuthException(
                code: 'reauth-cancelled',
                message: 'Google re-authentication was cancelled.',
              );
            }
            rethrow;
          }
        } else if (passwordForReauth != null &&
            passwordForReauth.isNotEmpty &&
            user.email != null) {
          final credential = EmailAuthProvider.credential(
            email: user.email!,
            password: passwordForReauth,
          );
          await user.reauthenticateWithCredential(credential);
          await user.delete();
        } else {
          rethrow;
        }
      } else {
        rethrow;
      }
    }

    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  }

  /// Translate Firebase, Google Sign-In, and auth errors into user-friendly error messages.
  static String getErrorMessage(dynamic error) {
    if (error is GoogleSignInException) {
      switch (error.code) {
        case GoogleSignInExceptionCode.canceled:
        case GoogleSignInExceptionCode.interrupted:
          return 'Sign-in cancelled.';
        case GoogleSignInExceptionCode.clientConfigurationError:
        case GoogleSignInExceptionCode.providerConfigurationError:
          return 'Google Sign-In configuration error. Please ensure SHA-1 fingerprint is registered in Firebase Console.';
        case GoogleSignInExceptionCode.uiUnavailable:
          return 'Authentication UI is currently unavailable. Please try again.';
        case GoogleSignInExceptionCode.userMismatch:
          return 'Account mismatch during authentication. Please select your own account.';
        default:
          return error.description ?? 'Google authentication failed (${error.code}).';
      }
    }
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'invalid-email':
          return 'Please enter a valid email address.';
        case 'user-disabled':
          return 'This account has been disabled. Please contact support.';
        case 'user-not-found':
          return 'No account found. Please sign up first.';
        case 'wrong-password':
          return 'Incorrect password. Please try again.';
        case 'invalid-credential':
        case 'INVALID_LOGIN_CREDENTIALS':
          return 'Invalid email or password. If you registered with Google, please tap Continue with Google.';
        case 'email-already-in-use':
        case 'EMAIL_EXISTS':
          return 'An account already exists for this email. Please log in.';
        case 'credential-already-in-use':
          return 'This sign-in credential is already linked to another Spentee account.';
        case 'admin-restricted-operation':
          return 'Guest sign-in is currently unavailable because Anonymous authentication is not enabled in Firebase Console.';
        case 'operation-not-allowed':
          return 'This sign-in method is not enabled. Please contact support.';
        case 'weak-password':
          return 'The password is too weak. Please use at least 6 characters.';
        case 'network-request-failed':
          return 'Network error. Please check your internet connection.';
        case 'too-many-requests':
          return 'Too many attempts. Please try again later.';
        case 'expired-action-code':
          return 'This verification or reset link has expired. Please request a fresh email.';
        case 'invalid-action-code':
          return 'This verification or reset link is invalid or already used. Please request a fresh email.';
        case 'channel-error':
          return 'Please fill in all required fields.';
        case 'requires-recent-login':
          return 'Please verify your credentials before deleting your account.';
        case 'reauth-cancelled':
          return 'Re-authentication was cancelled.';
        default:
          return error.message ?? 'Authentication error (${error.code}).';
      }
    }
    final str = error?.toString() ?? '';
    if (str.contains('INVALID_LOGIN_CREDENTIALS') || str.contains('invalid-credential')) {
      return 'Invalid email or password. If you registered with Google, please tap Continue with Google.';
    }
    if (str.contains('EMAIL_EXISTS') || str.contains('email-already-in-use')) {
      return 'An account already exists for this email. Please log in.';
    }
    if (str.contains('INVALID_EMAIL') || str.contains('invalid-email')) {
      return 'Please enter a valid email address.';
    }
    if (str.contains('WEAK_PASSWORD') || str.contains('weak-password')) {
      return 'The password is too weak. Please use at least 6 characters.';
    }
    if (str.contains('network_error') || str.contains('network-request-failed') || str.contains('ApiException: 7')) {
      return 'Network error. Please check your internet connection.';
    }
    if (str.contains('sign_in_failed') || str.contains('ApiException: 10')) {
      return 'Google Sign-In failed (code 10). Please ensure SHA-1 fingerprint is registered in Firebase Console.';
    }
    return 'Authentication failed. Please try again.';
  }
}
