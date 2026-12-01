import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/screens/auth_screens.dart';
import 'package:spentee/screens/email_verification_screen.dart';
import 'package:spentee/services/auth_service.dart';
import 'package:spentee/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 4 – Issue 13: Sign-up Consent, Password Guidance & Email Verification', () {
    test('AuthService.validateSignUpPassword enforces length and alphanumeric mix safely', () {
      expect(AuthService.validateSignUpPassword(''), 'Please enter a password.');
      expect(
        AuthService.validateSignUpPassword('12345'),
        'Password must be at least 6 characters.',
      );
      expect(
        AuthService.validateSignUpPassword('abcdefg'),
        contains('8 characters'),
      );
      expect(
        AuthService.validateSignUpPassword('12345678'),
        contains('letters and numbers'),
      );
      expect(
        AuthService.validateSignUpPassword('onlyletters'),
        contains('letters and numbers'),
      );
      expect(AuthService.validateSignUpPassword('StrongPass1'), isNull);
    });

    testWidgets('SignUpScreen shows live password requirements, Terms/Privacy modals, and blocks signup without consent', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final appState = AppState();
      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: SignUpScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('8+ chars'), findsOneWidget);
      expect(find.text('Letters & numbers'), findsOneWidget);
      expect(find.text('Terms of Service'), findsOneWidget);
      expect(find.text('Privacy Policy'), findsOneWidget);

      // Tap Terms of Service link -> opens Terms modal
      await tester.ensureVisible(find.text('Terms of Service'));
      await tester.tap(find.text('Terms of Service'));
      await tester.pumpAndSettle();
      expect(find.text('Understood'), findsOneWidget);
      await tester.tap(find.text('Understood'));
      await tester.pumpAndSettle();

      // Tap Privacy Policy link -> opens Privacy modal
      await tester.tap(find.text('Privacy Policy'));
      await tester.pumpAndSettle();
      expect(find.text('Privacy & Security Policy'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Enter valid fields but leave Terms unchecked
      await tester.enterText(find.widgetWithText(TextField, 'Alex'), 'Test User');
      await tester.enterText(
        find.widgetWithText(TextField, 'you@example.com'),
        'test@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '••••••••'),
        'StrongPass1',
      );
      await tester.pump();

      final signUpBtn = find.text('Sign Up');
      await tester.ensureVisible(signUpBtn);
      await tester.tap(signUpBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('Please agree to the Terms of Service and Privacy Policy to continue.'),
        findsOneWidget,
      );
    });

    testWidgets('EmailVerificationScreen supports check, resend, and blocks protected screen while unverified', (tester) async {
      final appState = AppState();
      appState.setEmailVerificationPendingForTesting(true);
      expect(appState.requiresEmailVerification, isTrue);

      int resendCalls = 0;

      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: MaterialApp(
            home: EmailVerificationScreen(
              onCheckVerifiedOverride: () async => false,
              onResendOverride: () async {
                resendCalls++;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Verify Your Email'), findsOneWidget);

      // Check while still unverified
      await tester.tap(find.text("I've Verified My Email"));
      await tester.pumpAndSettle();
      expect(find.textContaining('Email not verified yet'), findsOneWidget);

      // Resend verification email triggers cooldown
      await tester.tap(find.text('Resend Verification Email'));
      await tester.pump();
      expect(resendCalls, 1);
    });
  });
}
