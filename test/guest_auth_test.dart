import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' hide AppState;
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/category_model.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/auth_screens.dart';
import 'package:spentee/screens/email_verification_screen.dart';
import 'package:spentee/screens/main_shell.dart';
import 'package:spentee/screens/profile_screen.dart';
import 'package:spentee/services/ad_consent_service.dart';
import 'package:spentee/services/auth_service.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/services/transaction_sound_service.dart';
import 'package:spentee/state/app_state.dart';

class _NoOpAdConsentBackend implements AdConsentBackend {
  @override
  Future<bool> canRequestAds() async => false;

  @override
  Future<PrivacyOptionsRequirementStatus>
      getPrivacyOptionsRequirementStatus() async =>
          PrivacyOptionsRequirementStatus.notRequired;

  @override
  Future<void> initializeMobileAds() async {}

  @override
  Future<FormError?> loadAndShowConsentFormIfRequired() async => null;

  @override
  Future<FormError?> requestConsentInfoUpdate(
    ConsentRequestParameters params,
  ) async =>
      null;

  @override
  Future<void> resetConsent() async {}

  @override
  Future<FormError?> showPrivacyOptionsForm() async => null;
}

Future<void> _drainAsyncStorageAndPump(
  WidgetTester tester, {
  bool Function()? until,
}) async {
  for (int i = 0; i < 160; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump();
    if (until != null && until()) {
      break;
    }
  }
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Guest Sign-In, Persistence, Upgrade & Safe Merge', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('spentee_guest_test_');
      AuthService.instance.resetTestingHooks();
      NotificationService.instance.resetForTesting();
      TransactionSoundService.instance.testPlayer = (_) async {};
      AdConsentService.instance.setBackendForTesting(_NoOpAdConsentBackend());
    });

    tearDown(() async {
      AuthService.instance.resetTestingHooks();
      NotificationService.instance.resetForTesting();
      TransactionSoundService.instance.testPlayer = null;
      await AdConsentService.instance.resetForTesting();
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    });

    testWidgets(
      'LoginScreen displays Continue as guest in top-right and signs in as anonymous guest',
      (tester) async {
        tester.view.physicalSize = const Size(540, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        int guestCalls = 0;
        AuthService.instance.testSignInAsGuest = () async {
          guestCalls++;
          return const AuthSessionResult(
            uid: 'anon_guest_001',
            displayName: 'Guest',
            email: '',
            isAnonymous: true,
            emailVerificationPending: false,
          );
        };

        final appState = AppState();
        appState.setStorageDirOverrideForTesting(tempDir);

        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: LoginScreen()),
          ),
        );
        await tester.pump();

        final guestFinder = find.byKey(const ValueKey('continue_as_guest_button'));
        expect(guestFinder, findsOneWidget);
        expect(find.text('Continue as guest'), findsOneWidget);
        expect(find.text('Login'), findsOneWidget);
        expect(find.text('Continue with Google'), findsOneWidget);

        // Verify top-right placement on small screen
        final guestRect = tester.getRect(guestFinder);
        expect(guestRect.right, greaterThan(220));
        expect(guestRect.top, lessThan(80));
        expect(guestRect.height, greaterThanOrEqualTo(40));

        await tester.tap(guestFinder);
        await tester.pump();
        await _drainAsyncStorageAndPump(
          tester,
          until: () =>
              appState.userUid == 'anon_guest_001' &&
              find.byType(MainShell).evaluate().isNotEmpty,
        );

        expect(guestCalls, 1);
        expect(appState.isAuthenticated, isTrue);
        expect(appState.isGuest, isTrue);
        expect(appState.userUid, 'anon_guest_001');
        expect(find.byType(MainShell), findsOneWidget);
        expect(find.byType(EmailVerificationScreen), findsNothing);
      },
    );

    test('Guest session and financial data persist across app restart without creating a second guest account', () async {
      final firstRun = AppState();
      firstRun.setStorageDirOverrideForTesting(tempDir);

      await firstRun.setUserProfile(
        name: 'Guest',
        email: '',
        uid: 'anon_persist_42',
        isGuest: true,
        onboardingCompleted: true,
      );
      await firstRun.setOpeningBalance(5000);
      await firstRun.addTransaction(
        Transaction(
          id: 'tx_guest_lunch',
          title: 'Lunch',
          amount: 450,
          type: TransactionType.expense,
          category: 'Food & Dining',
          icon: Icons.fastfood_rounded,
          categoryColor: Colors.orange,
          date: DateTime.now(),
        ),
      );
      final now = DateTime.now();
      await firstRun.addBudget(
        Budget(
          id: 'b_guest_food',
          category: 'Food & Dining',
          limitAmount: 3000,
          year: now.year,
          month: now.month,
        ),
      );
      await firstRun.saveToStorage();

      // Simulate cold app restart
      final restarted = AppState();
      restarted.setStorageDirOverrideForTesting(tempDir);
      await restarted.initFromStorage();

      expect(restarted.isAuthenticated, isTrue);
      expect(restarted.isGuest, isTrue);
      expect(restarted.userUid, 'anon_persist_42');
      expect(restarted.openingBalance, 5000);
      expect(restarted.transactions.any((t) => t.id == 'tx_guest_lunch'), isTrue);
      expect(restarted.balance, 4550);
      expect(
        restarted.budgets.any((b) => b.category == 'Food & Dining' && b.limitAmount == 3000),
        isTrue,
      );
    });

    testWidgets(
      'Profile shows Guest label, explanation, Create account, and Sign in only for guests; linking Google keeps same UID and data',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final appState = AppState();
        appState.setStorageDirOverrideForTesting(tempDir);
        await tester.runAsync(() async {
          await appState.setUserProfile(
            name: 'Guest',
            email: '',
            uid: 'anon_upgrade_1',
            isGuest: true,
            onboardingCompleted: true,
          );
          await appState.addTransaction(
            Transaction(
              id: 'tx_before_link',
              title: 'Coffee',
              amount: 120,
              type: TransactionType.expense,
              category: 'Food & Dining',
              icon: Icons.coffee,
              categoryColor: Colors.brown,
              date: DateTime.now(),
            ),
          );
        });

        AuthService.instance.testLinkGuestWithGoogle = () async {
          return const GuestGoogleLinkResult(
            linkedSession: AuthSessionResult(
              uid: 'anon_upgrade_1',
              displayName: 'Alice Upgraded',
              email: 'alice@spentee.test',
              isAnonymous: false,
              emailVerificationPending: false,
            ),
          );
        };

        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: ProfileScreen()),
          ),
        );
        await tester.pump();

        expect(find.byKey(const ValueKey('guest_account_badge')), findsOneWidget);
        expect(find.byKey(const ValueKey('profile_guest_card')), findsOneWidget);
        expect(
          find.textContaining('when changing devices'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('guest_create_account_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('guest_sign_in_button')),
          findsOneWidget,
        );

        // Tap Create account -> accept terms -> tap Continue with Google
        await tester.tap(find.byKey(const ValueKey('guest_create_account_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.tap(find.byKey(const ValueKey('guest_link_terms_checkbox')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('guest_link_google_button')));
        await tester.pump();
        await _drainAsyncStorageAndPump(
          tester,
          until: () =>
              !appState.isGuest &&
              find.byKey(const ValueKey('profile_guest_card')).evaluate().isEmpty,
        );

        // Same UID kept, guest status cleared, data preserved, guest card hidden!
        expect(appState.userUid, 'anon_upgrade_1');
        expect(appState.isGuest, isFalse);
        expect(appState.userEmail, 'alice@spentee.test');
        expect(appState.transactions.any((t) => t.id == 'tx_before_link'), isTrue);
        expect(find.byKey(const ValueKey('profile_guest_card')), findsNothing);
        expect(find.byKey(const ValueKey('guest_account_badge')), findsNothing);
      },
    );

    testWidgets(
      'Existing-account conflict during guest Create account explains situation and safely merges data without duplicates',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Pre-populate existing registered account UID with an existing transaction + budget
        final existingPrep = AppState();
        existingPrep.setStorageDirOverrideForTesting(tempDir);
        final appState = AppState();
        appState.setStorageDirOverrideForTesting(tempDir);
        await tester.runAsync(() async {
          await existingPrep.setUserProfile(
            name: 'Bob Registered',
            email: 'bob@spentee.test',
            uid: 'reg_bob_99',
            isGuest: false,
            onboardingCompleted: true,
          );
          await existingPrep.setOpeningBalance(10000);
          await existingPrep.addTransaction(
            Transaction(
              id: 'tx_bob_existing',
              title: 'Rent',
              amount: 3000,
              type: TransactionType.expense,
              category: 'Housing',
              icon: Icons.home,
              categoryColor: Colors.blue,
              date: DateTime.now(),
            ),
          );
          final now = DateTime.now();
          await existingPrep.addBudget(
            Budget(
              id: 'b_bob_food',
              category: 'Food & Dining',
              limitAmount: 2000,
              year: now.year,
              month: now.month,
            ),
          );
          await existingPrep.saveToStorage();

          // Active Guest session has new tx + Food budget + custom category + opening balance
          await appState.setUserProfile(
            name: 'Guest',
            email: '',
            uid: 'anon_guest_conflict',
            isGuest: true,
            onboardingCompleted: true,
          );
          await appState.setOpeningBalance(2500);
          await appState.addTransaction(
            Transaction(
              id: 'tx_guest_groceries',
              title: 'Groceries',
              amount: 600,
              type: TransactionType.expense,
              category: 'Food & Dining',
              icon: Icons.shopping_cart,
              categoryColor: Colors.green,
              date: DateTime.now(),
            ),
          );
          await appState.addBudget(
            Budget(
              id: 'b_guest_food_2',
              category: 'Food & Dining',
              limitAmount: 1500,
              year: now.year,
              month: now.month,
            ),
          );
          await appState.addCustomCategory(
            CategoryItem(
              id: 'cat_guest_pets',
              name: 'Pets',
              icon: Icons.pets,
              color: Colors.amber,
              isExpense: true,
              isCustom: true,
              userId: 'anon_guest_conflict',
            ),
          );
        });

        AuthService.instance.testLinkGuestWithEmail = ({
          required String email,
          required String password,
          required String fullName,
        }) async {
          throw FirebaseAuthException(
            code: 'email-already-in-use',
            message: 'Email already exists.',
          );
        };
        AuthService.instance.testSignInWithEmail = ({
          required String email,
          required String password,
        }) async {
          return const AuthSessionResult(
            uid: 'reg_bob_99',
            displayName: 'Bob Registered',
            email: 'bob@spentee.test',
            isAnonymous: false,
            emailVerificationPending: false,
          );
        };

        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: ProfileScreen()),
          ),
        );
        await tester.pump();

        // Open Create account sheet and submit email belonging to existing user
        await tester.tap(find.byKey(const ValueKey('guest_create_account_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.enterText(
          find.byKey(const ValueKey('guest_link_name_field')),
          'Bob',
        );
        await tester.enterText(
          find.byKey(const ValueKey('guest_link_email_field')),
          'bob@spentee.test',
        );
        await tester.enterText(
          find.byKey(const ValueKey('guest_link_password_field')),
          'Pass12345',
        );
        await tester.tap(find.byKey(const ValueKey('guest_link_terms_checkbox')));
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('guest_link_email_submit')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Conflict dialog appears while guest session is STILL active
        expect(find.text('Account Already Exists'), findsOneWidget);
        expect(find.byKey(const ValueKey('conflict_merge_button')), findsOneWidget);
        expect(find.byKey(const ValueKey('conflict_no_merge_button')), findsOneWidget);
        expect(appState.isGuest, isTrue);

        // Choose Sign in & Merge Data
        await tester.tap(find.byKey(const ValueKey('conflict_merge_button')));
        await tester.pump();
        await _drainAsyncStorageAndPump(
          tester,
          until: () =>
              appState.userUid == 'reg_bob_99' &&
              appState.transactions.any((t) => t.id == 'tx_guest_groceries') &&
              appState.customCategories.any(
                (c) => c.name == 'Pets' && c.userId == 'reg_bob_99',
              ),
        );

        expect(appState.isGuest, isFalse);
        expect(appState.userUid, 'reg_bob_99');
        // Existing opening balance (10,000) is NOT overwritten by guest opening balance (2,500)
        expect(appState.openingBalance, 10000);
        // Both Bob's existing tx and Guest's tx exist, no duplicates
        expect(appState.transactions.any((t) => t.id == 'tx_bob_existing'), isTrue);
        expect(appState.transactions.any((t) => t.id == 'tx_guest_groceries'), isTrue);
        expect(
          appState.transactions.where((t) => t.id == 'tx_guest_groceries').length,
          1,
        );
        // Food budget collided cleanly without duplicate Food budget records
        final foodBudgets = appState.budgets
            .where((b) => !b.isDeleted && Budget.normalizeCategory(b.category) == 'food & dining')
            .toList();
        expect(foodBudgets.length, 1);
        expect(foodBudgets.first.limitAmount, 3500);
        // Guest custom category adopted by target UID
        expect(
          appState.customCategories.any((c) => c.name == 'Pets' && c.userId == 'reg_bob_99'),
          isTrue,
        );
      },
    );
  });
}
