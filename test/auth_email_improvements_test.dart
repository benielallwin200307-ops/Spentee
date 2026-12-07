import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/config/app_config.dart';
import 'package:spentee/config/backend_config.dart';
import 'package:spentee/screens/auth_screens.dart';
import 'package:spentee/screens/email_verification_screen.dart';
import 'package:spentee/screens/main_shell.dart';
import 'package:spentee/services/auth_service.dart';
import 'package:spentee/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Authentication & Email Improvements Tests', () {
    tearDown(() {
      AuthService.instance.testBrandedEmailHandler = null;
      BackendConfig.customAuthEmailUrl = null;
    });

    test('AppConfig sender branding defaults and expired/invalid link error mapping', () {
      expect(AppConfig.emailSenderName, 'Spentee Support');
      expect(AppConfig.emailSenderAddress, 'support@spentee.com');
      expect(AppConfig.supportEmail, 'support@spentee.com');

      expect(
        AuthService.getErrorMessage(FirebaseAuthException(code: 'expired-action-code')),
        contains('expired'),
      );
      expect(
        AuthService.getErrorMessage(FirebaseAuthException(code: 'invalid-action-code')),
        contains('invalid or already used'),
      );
    });

    test('AppState.setUserProfile defers offline data promotion while emailVerificationPending is true', () async {
      final tempDir = await Directory.systemTemp.createTemp('spentee_auth_verify_');
      try {
        final state = AppState();
        state.setStorageDirOverrideForTesting(tempDir);

        // Local mode opening balance created before signing up
        await state.setOpeningBalance(4500.0);
        expect(state.availableBalance, 4500.0);

        // Signing in with an unverified account keeps verification pending & blocks promotion
        await state.setUserProfile(
          name: 'New User',
          email: 'newuser@example.com',
          uid: 'unverified_uid_1',
          emailVerificationPending: true,
        );

        expect(state.requiresEmailVerification, isTrue);
        expect(state.userUid, 'unverified_uid_1');
        // Opening balance for unverified UID remains unpromoted (0) until verified
        expect(state.openingBalance, 0.0);
      } finally {
        for (int i = 0; i < 5; i++) {
          try {
            if (await tempDir.exists()) {
              await tempDir.delete(recursive: true);
            }
            break;
          } catch (_) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }
      }
    });

    testWidgets('EmailVerificationScreen shows expired-link help, initialSendFailed warning, cooldown, and auto-unlocks on app resume', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = AppState();
      state.setEmailVerificationPendingForTesting(true);
      bool isVerified = false;
      int checkCalls = 0;
      int resendCalls = 0;

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            home: EmailVerificationScreen(
              initialSendFailed: true,
              onCheckVerifiedOverride: () async {
                checkCalls++;
                return isVerified;
              },
              onResendOverride: () async {
                resendCalls++;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Warning banner & helpful spam/expired-link instructions
      expect(find.textContaining('Could not confirm initial email delivery'), findsOneWidget);
      expect(find.textContaining('Link expired or missing?'), findsOneWidget);
      expect(find.textContaining(AppConfig.supportEmail), findsOneWidget);

      // Resending succeeds -> clears warning banner and activates 30s cooldown
      await tester.tap(find.text('Resend Verification Email'));
      await tester.pump();
      expect(resendCalls, 1);
      expect(find.textContaining('Could not confirm initial email delivery'), findsNothing);
      expect(find.textContaining('Resend Email (30s)'), findsOneWidget);

      // Resuming while unverified stays on EmailVerificationScreen silently
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(checkCalls, 1);
      expect(find.byType(EmailVerificationScreen), findsOneWidget);

      // Once user clicks email link and resumes app, automatically unlocks MainShell
      isVerified = true;
      state.setEmailVerificationPendingForTesting(false);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(checkCalls, 2);
      expect(find.byType(MainShell), findsOneWidget);
    });

    testWidgets('EmailVerificationScreen enforces initial cooldown when signup send succeeded', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = AppState();
      int resendCalls = 0;

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            home: EmailVerificationScreen(
              initialCooldownSeconds: 30,
              onResendOverride: () async {
                resendCalls++;
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Resend Email (30s)'), findsOneWidget);
      await tester.tap(find.text('Resend Email (30s)'));
      await tester.pump();
      expect(resendCalls, 0);
    });

    testWidgets('LoginScreen Forgot Password shows validation errors inline inside modal sheet', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = AppState();
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Forgot Password?'));
      await tester.pumpAndSettle();

      expect(find.text('Reset Password'), findsOneWidget);
      expect(find.textContaining('Google Sign-In users should tap Continue with Google'), findsOneWidget);

      await tester.tap(find.text('Send Reset Link'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter your email address.'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Enter your account email'), 'not-an-email');
      await tester.tap(find.text('Send Reset Link'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter a valid email address.'), findsOneWidget);
    });

    test('AuthService.sendPasswordReset uses custom branded handler when active', () async {
      final calls = <Map<String, dynamic>>[];
      AuthService.instance.testBrandedEmailHandler = ({
        required String type,
        required String email,
        String? displayName,
        String? idToken,
      }) async {
        calls.add({'type': type, 'email': email});
        return true;
      };

      await AuthService.instance.sendPasswordReset('User@Example.COM ');
      expect(calls.length, 1);
      expect(calls.first['type'], 'password_reset');
      expect(calls.first['email'], 'user@example.com');
    });
  });
}
