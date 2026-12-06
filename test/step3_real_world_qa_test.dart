import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/roast.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/add_transaction_screen.dart';
import 'package:spentee/screens/budget_management_screen.dart';
import 'package:spentee/screens/insights_screen.dart';
import 'package:spentee/screens/main_shell.dart';
import 'package:spentee/screens/roast_screen.dart';
import 'package:spentee/services/ai_chat_service.dart';
import 'package:spentee/services/financial_calculator.dart';
import 'package:spentee/services/financial_intelligence_engine.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/services/roast_engine.dart';
import 'package:spentee/services/sync_service.dart';
import 'package:spentee/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spentee_step3_qa_');
    NotificationService.instance.resetForTesting();
    NotificationService.instance.setUseFakePluginForTesting(true);
    AiChatService.instance.testStorageDirOverride = tempDir;
    AiChatService.instance.testIdTokenProvider = null;
    AiChatService.instance.testIdTokenRefreshProvider = null;
  });

  tearDown(() async {
    AiChatService.instance.testIdTokenProvider = null;
    AiChatService.instance.testIdTokenRefreshProvider = null;
    AiChatService.instance.testStorageDirOverride = null;
    NotificationService.instance.resetForTesting();
    SyncService.instance.stopListening();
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
  });

  AppState createState(DateTime now) {
    final s = AppState();
    s.setStorageDirOverrideForTesting(tempDir);
    s.setNowProviderForTesting(() => now);
    return s;
  }

  Transaction makeTx({
    required String id,
    required String title,
    required double amount,
    required String category,
    required DateTime date,
    TransactionType type = TransactionType.expense,
    bool isDeleted = false,
  }) {
    return Transaction(
      id: id,
      title: title,
      amount: amount,
      type: type,
      category: category,
      icon: type == TransactionType.income
          ? Icons.attach_money_rounded
          : Icons.receipt_long_rounded,
      categoryColor: type == TransactionType.income ? Colors.green : Colors.orange,
      date: date,
      isDeleted: isDeleted,
    );
  }

  group('Step 3 QA: Account Isolation, Consent Persistence & Session Restart', () {
    test('Isolates transactions, budgets, consent, chat history, language, intensity & roasts across accounts and restarts', () async {
      final refNow = DateTime(2026, 12, 6, 12, 0);
      final state = createState(refNow);

      // Account A signs in after choosing Tamil during onboarding
      state.setLanguage('Tamil');
      await state.setUserProfile(
        name: 'Account A',
        email: 'a@spentee.test',
        uid: 'uid_qa_a',
        onboardingCompleted: true,
      );
      state.setConsentForAnalysis(true);
      state.setRoastIntensity(RoastIntensity.brutal);
      await state.setOpeningBalance(25000.0);
      await state.addTransaction(makeTx(
        id: 'tx_a_1',
        title: 'Filter Coffee',
        amount: 350.0,
        category: 'Food & Drinks',
        date: refNow,
      ));
      await state.sendUserChatMessage('How much did I spend today?');
      expect(state.chatMessages.length, greaterThanOrEqualTo(2));
      expect(state.selectedLanguage, 'Tamil');
      expect(state.userConsentedToDataAnalysis, isTrue);

      // Switch to Account B -> nothing from Account A should remain in memory
      await state.setUserProfile(
        name: 'Account B',
        email: 'b@spentee.test',
        uid: 'uid_qa_b',
        onboardingCompleted: true,
      );
      expect(state.transactions, isEmpty);
      expect(state.chatMessages, isEmpty);
      expect(state.chatHistorySessions, isEmpty);
      expect(state.userConsentedToDataAnalysis, isFalse);
      expect(state.pendingConsentQuery, isNull);
      expect(state.selectedLanguage, 'English');
      expect(state.roastIntensity, RoastIntensity.savage);

      await state.setOpeningBalance(10000.0);
      await state.addTransaction(makeTx(
        id: 'tx_b_1',
        title: 'Metro Pass',
        amount: 120.0,
        category: 'Transport',
        date: refNow,
      ));
      await state.sendUserChatMessage('How much did I spend today?');
      expect(state.chatMessages.last.text, contains('120'));
      expect(state.chatMessages.last.text.contains('350'), isFalse);

      // Switch back to Account A -> Account A preferences, consent & chat restore cleanly
      await state.setUserProfile(
        name: 'Account A',
        email: 'a@spentee.test',
        uid: 'uid_qa_a',
        onboardingCompleted: true,
      );
      expect(state.selectedLanguage, 'Tamil');
      expect(state.roastIntensity, RoastIntensity.brutal);
      expect(state.userConsentedToDataAnalysis, isTrue);
      expect(state.chatHistorySessions, isNotEmpty);
      expect(
        state.transactions.any((t) => t.title == 'Filter Coffee'),
        isTrue,
      );
      expect(
        state.transactions.any((t) => t.title == 'Metro Pass'),
        isFalse,
      );

      // Logout wipes active account in-memory data cleanly
      await state.logout();
      expect(state.isAuthenticated, isFalse);
      expect(state.userUid, isEmpty);
      expect(state.transactions, isEmpty);
      expect(state.chatMessages, isEmpty);
      expect(state.chatHistorySessions, isEmpty);
      expect(state.userConsentedToDataAnalysis, isFalse);
      expect(state.selectedLanguage, 'English');
      state.dispose();

      // App restart simulation: normal launch calls initFromStorage() first, then user signs back in
      final restarted = createState(refNow);
      await restarted.initFromStorage();
      await restarted.setUserProfile(
        name: 'Account A',
        email: 'a@spentee.test',
        uid: 'uid_qa_a',
        onboardingCompleted: true,
      );
      expect(restarted.selectedLanguage, 'Tamil');
      expect(restarted.roastIntensity, RoastIntensity.brutal);
      expect(restarted.userConsentedToDataAnalysis, isTrue);
      expect(restarted.transactions.any((t) => t.id == 'tx_a_1'), isTrue);
      restarted.dispose();

      // App restart simulation with persisted active session (no logout before restart)
      final persistedState = createState(refNow);
      await persistedState.initFromStorage();
      await persistedState.setUserProfile(
        name: 'Account A',
        email: 'a@spentee.test',
        uid: 'uid_qa_a',
        onboardingCompleted: true,
      );
      await persistedState.saveToStorage();
      persistedState.dispose();

      final relaunched = createState(refNow);
      await relaunched.initFromStorage();
      expect(relaunched.isAuthenticated, isTrue);
      expect(relaunched.userUid, 'uid_qa_a');
      expect(relaunched.selectedLanguage, 'Tamil');
      expect(relaunched.roastIntensity, RoastIntensity.brutal);
      expect(relaunched.userConsentedToDataAnalysis, isTrue);
      relaunched.dispose();
    });
  });

  group('Step 3 QA: Gemini AI Proxy Protocol, Token Refresh & Error Reliability', () {
    test('Handles expired token refresh on 401, privacy payload filtering, malformed/empty 200s, 429/503/504, offline & duplicate requests', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async => server.close(force: true));

      final capturedPayloads = <Map<String, dynamic>>[];
      final capturedAuthHeaders = <String>[];
      int scenario = 0;

      server.listen((HttpRequest req) async {
        final rawBody = await utf8.decoder.bind(req).join();
        if (rawBody.isNotEmpty) {
          capturedPayloads.add(Map<String, dynamic>.from(jsonDecode(rawBody) as Map));
        }
        capturedAuthHeaders.add(req.headers.value(HttpHeaders.authorizationHeader) ?? '');

        if (scenario == 1) {
          // Expired token returns 401 first, refreshed token returns 200
          final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
          if (auth == 'Bearer expired_token_123') {
            req.response
              ..statusCode = 401
              ..headers.contentType = ContentType.json
              ..write(jsonEncode({'error': 'Unauthorized'}));
            await req.response.close();
            return;
          }
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'reply': 'Compounding works best over long horizons.',
              'status': 'ok',
            }));
          await req.response.close();
          return;
        }
        if (scenario == 2) {
          // Persistent 401 must stop after 1 retry (no infinite loop)
          req.response
            ..statusCode = 401
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'error': 'Unauthorized'}));
          await req.response.close();
          return;
        }
        if (scenario == 3) {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'reply': '   '}));
          await req.response.close();
          return;
        }
        if (scenario == 4) {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.text
            ..write('<html>not json</html>');
          await req.response.close();
          return;
        }
        if (scenario == 5) {
          req.response
            ..statusCode = 429
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'error': 'Rate Limit Exceeded'}));
          await req.response.close();
          return;
        }
        if (scenario == 6) {
          req.response
            ..statusCode = 503
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'error': 'Service Unavailable'}));
          await req.response.close();
          return;
        }
        if (scenario == 7) {
          req.response
            ..statusCode = 504
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'error': 'Gateway Timeout'}));
          await req.response.close();
          return;
        }

        // Default scenario 0: normal 200 OK
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'reply': 'Safe financial guidance.', 'status': 'ok'}));
        await req.response.close();
      });

      final backendUrl = 'http://127.0.0.1:${server.port}';
      final txs = [
        makeTx(
          id: 'tx_med_1',
          title: 'Hospital Checkup',
          amount: 4500,
          category: 'Medical',
          date: DateTime(2026, 12, 6),
        ),
      ];

      // 1. Expired ID token -> auto forceRefresh & single retry succeeds
      scenario = 1;
      int refreshCalls = 0;
      AiChatService.instance.testIdTokenRefreshProvider = ({bool forceRefresh = false}) async {
        if (forceRefresh) {
          refreshCalls++;
          return 'fresh_token_456';
        }
        return 'expired_token_123';
      };

      final refreshedMsg = await AiChatService.instance.generateResponse(
        query: 'How should I think about compounding in index funds?',
        transactions: txs,
        userConsentedToDataAnalysis: true,
        userMascot: 'Spentee',
        backendUrlOverride: backendUrl,
      );
      expect(refreshedMsg.isError, isFalse);
      expect(refreshedMsg.text, contains('Compounding'));
      expect(refreshCalls, 1);
      expect(capturedAuthHeaders.last, 'Bearer fresh_token_456');

      // 2. Consent & sensitive category masking on personal cloud-routed advice query
      scenario = 0;
      capturedPayloads.clear();
      await AiChatService.instance.generateResponse(
        query: 'Should I buy an expensive new phone given my spending?',
        transactions: txs,
        userConsentedToDataAnalysis: true,
        userMascot: 'Spentee',
        backendUrlOverride: backendUrl,
      );
      final personalSummary = capturedPayloads.last['summary'] as Map<String, dynamic>;
      expect(personalSummary['consent'], isTrue);
      expect(personalSummary['include_in_prompt'], isTrue);
      expect(personalSummary['highest_category'], 'Essentials');
      expect(jsonEncode(personalSummary).contains('Medical'), isFalse);

      // 3. Persistent 401 fails cleanly without infinite retry
      scenario = 2;
      int persistentRefreshCalls = 0;
      AiChatService.instance.testIdTokenRefreshProvider = ({bool forceRefresh = false}) async {
        if (forceRefresh) {
          persistentRefreshCalls++;
          return 'still_invalid_$persistentRefreshCalls';
        }
        return 'initial_invalid';
      };
      final authErrMsg = await AiChatService.instance.generateResponse(
        query: 'What is inflation risk?',
        transactions: txs,
        userConsentedToDataAnalysis: false,
        userMascot: 'Spentee',
        backendUrlOverride: backendUrl,
      );
      expect(authErrMsg.isError, isTrue);
      expect(authErrMsg.text, contains('Authentication Required'));
      expect(persistentRefreshCalls, 1);

      // 4. Empty reply, malformed HTML/non-JSON, 429, 503, 504
      AiChatService.instance.testIdTokenRefreshProvider = ({bool forceRefresh = false}) async => 'valid_tok';

      scenario = 3;
      final emptyMsg = await AiChatService.instance.generateResponse(
        query: 'How should I rebalance an equity portfolio?',
        transactions: txs,
        userConsentedToDataAnalysis: false,
        userMascot: 'Spentee',
        backendUrlOverride: backendUrl,
      );
      expect(emptyMsg.isError, isTrue);
      expect(emptyMsg.text, contains('Unexpected AI Response'));

      scenario = 4;
      final malformedMsg = await AiChatService.instance.generateResponse(
        query: 'Explain equity volatility?',
        transactions: txs,
        userConsentedToDataAnalysis: false,
        userMascot: 'Spentee',
        backendUrlOverride: backendUrl,
      );
      expect(malformedMsg.isError, isTrue);
      expect(malformedMsg.text, contains('Unexpected AI Response'));

      scenario = 5;
      final rateMsg = await AiChatService.instance.generateResponse(
        query: 'How do dividend etfs work?',
        transactions: txs,
        userConsentedToDataAnalysis: false,
        userMascot: 'Spentee',
        backendUrlOverride: backendUrl,
      );
      expect(rateMsg.isError, isTrue);
      expect(rateMsg.text, contains('Rate Limit'));

      scenario = 6;
      final unavailMsg = await AiChatService.instance.generateResponse(
        query: 'What is asset allocation?',
        transactions: txs,
        userConsentedToDataAnalysis: false,
        userMascot: 'Spentee',
        backendUrlOverride: backendUrl,
      );
      expect(unavailMsg.isError, isTrue);
      expect(unavailMsg.text, contains('Service Unavailable'));

      scenario = 7;
      final timeoutMsg = await AiChatService.instance.generateResponse(
        query: 'How does compound interest grow stocks over decades?',
        transactions: txs,
        userConsentedToDataAnalysis: false,
        userMascot: 'Spentee',
        backendUrlOverride: backendUrl,
      );
      expect(timeoutMsg.isError, isTrue);
      expect(timeoutMsg.text, contains('Timed Out'));

      // 5. Unreachable server returns sanitized offline fallback
      final offlineMsg = await AiChatService.instance.generateResponse(
        query: 'How do dividend stocks compare to etfs?',
        transactions: txs,
        userConsentedToDataAnalysis: false,
        userMascot: 'Spentee',
        backendUrlOverride: 'http://127.0.0.1:1',
      );
      expect(offlineMsg.isError, isTrue);
      expect(offlineMsg.text, contains('Offline'));

      // 6. Duplicate concurrent request guard in AppState
      final qaState = createState(DateTime(2026, 12, 6, 12, 0));
      final f1 = qaState.sendUserChatMessage('How much did I spend today?');
      final f2 = qaState.sendUserChatMessage('What is an SIP?');
      await Future.wait([f1, f2]);
      expect(qaState.isAiResponding, isFalse);
      // Second call ignored while first is in flight
      expect(qaState.chatMessages.where((m) => m.isUser).length, 1);
      qaState.dispose();
      }, _DirectHttpOverrides());
    });
  });

  group('Step 3 QA: Financial Matrix, Budget Alerts, Month Boundaries & Languages', () {
    test('Verifies FinancialCalculator parity, budget alert thresholds without duplicates, refunds & month rollover', () async {
      final nov30 = DateTime(2026, 11, 30, 21, 0);
      var currentNow = nov30;
      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);
      state.setNowProviderForTesting(() => currentNow);

      await state.setUserProfile(name: 'QA Fin', email: 'fin@test.local', uid: 'uid_fin');
      await state.setOpeningBalance(50000.0);

      final triggeredAlerts = <(String, int)>[];
      NotificationService.instance.onBudgetAlertForTesting = (cat, pct) {
        triggeredAlerts.add((cat, pct));
      };

      // Empty state checks
      expect(FinancialCalculator.forMonth(state.transactions, 2026, 11).totalExpense, 0.0);

      // Set November Food budget = 1000
      await state.addBudget(Budget(
        id: 'b_nov_food',
        category: 'Food & Drinks',
        limitAmount: 1000.0,
        year: 2026,
        month: 11,
      ));

      // Under 80% (700 / 1000 = 70%) -> no alert
      await state.addTransaction(makeTx(
        id: 'tx_f_70',
        title: 'Groceries',
        amount: 700.0,
        category: 'Food & Drinks',
        date: nov30,
      ));
      expect(triggeredAlerts, isEmpty);

      // Crosses 80% (700 + 150 = 850 / 1000 = 85%) -> single 80% alert
      await state.addTransaction(makeTx(
        id: 'tx_f_85',
        title: 'Snacks',
        amount: 150.0,
        category: 'Food & Drinks',
        date: nov30,
      ));
      expect(triggeredAlerts, [('Food & Drinks', 80)]);

      // Crosses 100% (850 + 200 = 1050 / 1000 = 105%) -> 100% alert
      await state.addTransaction(makeTx(
        id: 'tx_f_105',
        title: 'Dinner',
        amount: 200.0,
        category: 'Food & Drinks',
        date: nov30,
      ));
      expect(triggeredAlerts, [('Food & Drinks', 80), ('Food & Drinks', 100)]);

      // Additional expense while already >= 100% -> NO duplicate 100% alert
      await state.addTransaction(makeTx(
        id: 'tx_f_115',
        title: 'Dessert',
        amount: 100.0,
        category: 'Food & Drinks',
        date: nov30,
      ));
      expect(triggeredAlerts.length, 2);

      // Soft-deleted and refund transactions excluded/netted cleanly in FinancialCalculator
      await state.addTransaction(makeTx(
        id: 'tx_del',
        title: 'Deleted Item',
        amount: 999.0,
        category: 'Shopping',
        date: nov30,
        isDeleted: true,
      ));
      await state.addTransaction(makeTx(
        id: 'tx_ref',
        title: 'Store Refund',
        amount: 200.0,
        category: 'Refund',
        date: nov30,
        type: TransactionType.income,
      ));
      final novCalc = FinancialCalculator.forMonth(state.transactions, 2026, 11);
      expect(novCalc.totalRefunds, 200.0);
      expect(novCalc.totalExpense, 950.0);

      // Deterministic query parity
      final novResp = FinancialIntelligenceEngine.instance.evaluateQuery(
        query: 'How much did I spend this month?',
        transactions: state.transactions,
        budgets: state.budgets,
        savingsGoals: const [],
        userConsented: true,
        referenceDate: currentNow,
      );
      expect(novResp, isNotNull);
      expect(novResp!.text, contains('950'));

      // Month boundary transition: Dec 1 resets current-month spend to ₹0
      currentNow = DateTime(2026, 12, 1, 9, 0);
      await state.checkForNewMonthOnResume();
      final decCalc = FinancialCalculator.forMonth(state.transactions, 2026, 12);
      expect(decCalc.totalExpense, 0.0);

      // Check all 6 languages & 3 intensities on November context produce non-empty localized roasts
      for (final lang in ['English', 'Tamil', 'Telugu', 'Hindi', 'Malayalam', 'Kannada']) {
        for (final intensity in RoastIntensity.values) {
          final roast = DynamicRoastEngine.generateRoast(
            transactions: state.transactions,
            budgets: state.budgets,
            language: lang,
            intensity: intensity,
            referenceDate: nov30,
          );
          expect(roast.text.trim(), isNotEmpty);
          expect(roast.intensity, intensity);
        }
      }

      state.dispose();
    });
  });

  group('Step 3 QA: Notification Privacy, DST Boundaries & Tap Navigation', () {
    test('Verifies DST scheduling across America/New_York spring-forward and MainShell tap navigation routes', () {
      tz.setLocalLocation(tz.getLocation('America/New_York'));
      // 2026-03-08 01:30 EST -> next 11:00 AM EDT is spring-forward DST day
      final dstPre = tz.TZDateTime(tz.local, 2026, 3, 8, 1, 30);
      final next11Am = NotificationService.instance.nextInstanceOf(11, 0, dstPre);
      expect(next11Am.year, 2026);
      expect(next11Am.month, 3);
      expect(next11Am.day, 8);
      expect(next11Am.hour, 11);
      expect(next11Am.timeZoneName, 'EDT');
      tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    });

    testWidgets('MainShell routes notification tap payloads cleanly to Roast, AddTransaction, and BudgetManagement screens', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const adsChannel = MethodChannel('plugins.flutter.io/google_mobile_ads');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(adsChannel, (_) async => null);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(adsChannel, null);
      });

      final state = createState(DateTime(2026, 12, 6, 10, 0));
      await tester.runAsync(() async {
        await state.setUserProfile(
          name: 'Nav Tester',
          email: 'nav@spentee.test',
          uid: 'uid_nav_qa',
          onboardingCompleted: true,
        );
        state.completeAppTour();
      });

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: MainShell()),
        ),
      );
      await tester.pumpAndSettle();

      // Route: insights
      NotificationService.instance.simulateNotificationTapForTesting('route:insights');
      await tester.pumpAndSettle();
      expect(find.byType(InsightsScreen), findsOneWidget);

      // Route: roast -> pushes RoastScreen
      NotificationService.instance.simulateNotificationTapForTesting('route:roast');
      await tester.pumpAndSettle();
      expect(find.byType(RoastScreen), findsOneWidget);
      Navigator.of(tester.element(find.byType(RoastScreen))).pop();
      await tester.pumpAndSettle();

      // Route: add_transaction -> pushes AddTransactionScreen
      NotificationService.instance
          .simulateNotificationTapForTesting('route:add_transaction');
      await tester.pumpAndSettle();
      expect(find.byType(AddTransactionScreen), findsOneWidget);
      Navigator.of(tester.element(find.byType(AddTransactionScreen))).pop();
      await tester.pumpAndSettle();

      // Route: budgets -> pushes BudgetManagementScreen
      NotificationService.instance.simulateNotificationTapForTesting('route:budgets');
      await tester.pumpAndSettle();
      expect(find.byType(BudgetManagementScreen), findsOneWidget);
    });
  });
}

class _DirectHttpOverrides extends HttpOverrides {}
