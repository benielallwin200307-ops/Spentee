import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/add_transaction_screen.dart';
import 'package:spentee/screens/profile_screen.dart';
import 'package:spentee/services/transaction_sound_service.dart';
import 'package:spentee/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<String> playedAssets = [];

  setUp(() {
    playedAssets.clear();
    TransactionSoundService.instance.testPlayer = (assetPath) async {
      playedAssets.add(assetPath);
    };
  });

  tearDown(() {
    TransactionSoundService.instance.testPlayer = null;
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> pumpFrames(WidgetTester tester, {int count = 6}) async {
    for (int i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> deleteTempDirSafely(Directory? dir) async {
    if (dir == null) return;
    for (int i = 0; i < 6; i++) {
      try {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  group('Bundled assets & TransactionSoundService', () {
    test('Local income and expense WAV assets exist and are valid RIFF/WAVE files', () {
      for (final relPath in [
        TransactionSoundService.incomeAssetPath,
        TransactionSoundService.expenseAssetPath,
      ]) {
        final file = File(relPath);
        expect(file.existsSync(), isTrue, reason: '$relPath must exist');
        final bytes = file.readAsBytesSync();
        expect(bytes.length, greaterThan(44));
        expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
        expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
      }
    });

    test('Invokes Android sound channel only when enabled and only for income/expense', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      TransactionSoundService.instance.testPlayer = null;

      final calls = <MethodCall>[];
      const channel = MethodChannel('com.spentee.spentee/sound_effects');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      await TransactionSoundService.instance.playForSavedTransaction(
        TransactionType.income,
        enabled: true,
      );
      await TransactionSoundService.instance.playForSavedTransaction(
        TransactionType.expense,
        enabled: true,
      );
      await TransactionSoundService.instance.playForSavedTransaction(
        TransactionType.transfer,
        enabled: true,
      );
      await TransactionSoundService.instance.playForSavedTransaction(
        TransactionType.income,
        enabled: false,
      );

      expect(calls.length, 2);
      expect(calls[0].method, 'playSoundAsset');
      expect(
        calls[0].arguments,
        {'assetPath': TransactionSoundService.incomeAssetPath},
      );
      expect(calls[1].method, 'playSoundAsset');
      expect(
        calls[1].arguments,
        {'assetPath': TransactionSoundService.expenseAssetPath},
      );
    });
  });

  group('Transaction sounds persistence, Profile toggle & save UI flow', () {
    test('Persists transactionSoundsEnabled per user across restarts and isolates accounts', () async {
      final tempDir =
          await Directory.systemTemp.createTemp('spentee_sounds_pref_');
      try {
        final state = AppState();
        state.setStorageDirOverrideForTesting(tempDir);
        state.setNowProviderForTesting(() => DateTime(2026, 6, 15, 12, 0));

        await state.setUserProfile(
          name: 'User One',
          email: 'one@spentee.test',
          uid: 'uid_snd_1',
        );
        expect(state.transactionSoundsEnabled, isTrue);

        await state.setTransactionSoundsEnabled(false);
        expect(state.transactionSoundsEnabled, isFalse);

        final reloaded = AppState();
        reloaded.setStorageDirOverrideForTesting(tempDir);
        reloaded.setNowProviderForTesting(() => DateTime(2026, 6, 15, 12, 0));
        await reloaded.initFromStorage();
        expect(reloaded.userUid, 'uid_snd_1');
        expect(reloaded.transactionSoundsEnabled, isFalse);

        // Second user starts with default true
        await reloaded.setUserProfile(
          name: 'User Two',
          email: 'two@spentee.test',
          uid: 'uid_snd_2',
        );
        expect(reloaded.transactionSoundsEnabled, isTrue);

        // Switching back restores User One's disabled preference
        await reloaded.setUserProfile(
          name: 'User One',
          email: 'one@spentee.test',
          uid: 'uid_snd_1',
        );
        expect(reloaded.transactionSoundsEnabled, isFalse);
      } finally {
        await deleteTempDirSafely(tempDir);
      }
    });

    testWidgets('Plays income/expense sounds only after successful save and respects Profile toggle', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final tempDir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('spentee_sounds_ui_'),
      );
      try {
        final appState = AppState();
        appState.setStorageDirOverrideForTesting(tempDir);
        await tester.runAsync(() async {
          await appState.setUserProfile(
            name: 'Alex',
            email: 'alex@spentee.test',
            uid: 'uid_snd_ui',
          );
          await appState.setOpeningBalance(500);
        });

        Future<void> flushAsyncUi() async {
          for (int i = 0; i < 12; i++) {
            await tester.pump(const Duration(milliseconds: 30));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
          }
          await pumpFrames(tester, count: 6);
        }

        // 1. Profile displays Transaction sounds setting ON by default
        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: ProfileScreen()),
          ),
        );
        await pumpFrames(tester);

        expect(find.text('Transaction sounds'), findsOneWidget);
        final initialSwitch = tester.widget<Switch>(
          find.byKey(const ValueKey('profile_transaction_sounds_switch')),
        );
        expect(initialSwitch.value, isTrue);

        // Helper launcher so Navigator.pop returns to host Scaffold smoothly
        Widget buildHost({required TransactionType type}) {
          return AppStateScope(
            state: appState,
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(ctx).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                AddTransactionScreen(initialType: type),
                          ),
                        );
                      },
                      child: const Text('Open Add'),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        // 2. Typing and validation failures play NO sound
        await tester.pumpWidget(buildHost(type: TransactionType.expense));
        await pumpFrames(tester);
        await tester.tap(find.text('Open Add'));
        await pumpFrames(tester, count: 10);

        // Tap Save with 0 -> fails validation -> no sound
        await tester.ensureVisible(find.text('Save'));
        await tester.tap(find.text('Save'));
        await pumpFrames(tester);
        expect(playedAssets, isEmpty);
        ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
            .clearSnackBars();
        await pumpFrames(tester);

        // Type '9', '0', '0' (exceeds ₹500 opening balance) -> insufficient balance -> no sound
        await tester.tap(find.widgetWithText(InkWell, '9'));
        await tester.tap(find.widgetWithText(InkWell, '0'));
        await tester.tap(find.widgetWithText(InkWell, '0'));
        await pumpFrames(tester);
        expect(playedAssets, isEmpty);

        await tester.ensureVisible(find.text('Save'));
        await tester.tap(find.text('Save'));
        await pumpFrames(tester, count: 8);
        expect(find.text('Insufficient Balance'), findsOneWidget);
        expect(playedAssets, isEmpty);
        await tester.tap(find.text('Got it'));
        await pumpFrames(tester);

        // Back out without saving -> no sound
        await tester.tap(find.byIcon(Icons.chevron_left_rounded));
        await pumpFrames(tester, count: 10);
        expect(playedAssets, isEmpty);

        // 3. Save valid Expense (₹200) -> plays expense_save.wav once
        await tester.tap(find.text('Open Add'));
        await pumpFrames(tester, count: 10);
        await tester.tap(find.widgetWithText(InkWell, '2'));
        await tester.pump();
        await tester.tap(find.widgetWithText(InkWell, '0'));
        await tester.pump();
        await tester.tap(find.widgetWithText(InkWell, '0'));
        await pumpFrames(tester);
        expect(find.text('200'), findsOneWidget);
        expect(playedAssets, isEmpty);

        await tester.ensureVisible(find.text('Save'));
        await tester.tap(find.text('Save'));
        await flushAsyncUi();
        expect(appState.transactions.length, 1);
        expect(playedAssets, [TransactionSoundService.expenseAssetPath]);
        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.textContaining('Saved ₹200 Expense!'), findsOneWidget);
        playedAssets.clear();
        ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
            .clearSnackBars();

        // 4. Save valid Income (₹400) -> plays income_save.wav once
        await tester.pumpWidget(buildHost(type: TransactionType.income));
        await pumpFrames(tester);
        await tester.tap(find.text('Open Add'));
        await pumpFrames(tester, count: 10);
        await tester.tap(find.widgetWithText(InkWell, '4'));
        await tester.pump();
        await tester.tap(find.widgetWithText(InkWell, '0'));
        await tester.pump();
        await tester.tap(find.widgetWithText(InkWell, '0'));
        await pumpFrames(tester);
        expect(find.text('400'), findsOneWidget);

        await tester.ensureVisible(find.text('Save'));
        await tester.tap(find.text('Save'));
        await flushAsyncUi();
        expect(playedAssets, [TransactionSoundService.incomeAssetPath]);
        expect(find.textContaining('Saved ₹400 Income!'), findsOneWidget);
        playedAssets.clear();
        ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
            .clearSnackBars();

        // 5. Turn Transaction sounds OFF in Profile -> no sound plays, normal SnackBar still appears
        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: ProfileScreen()),
          ),
        );
        await pumpFrames(tester);
        await tester.ensureVisible(
          find.byKey(const ValueKey('profile_transaction_sounds_switch')),
        );
        await tester.tap(
          find.byKey(const ValueKey('profile_transaction_sounds_switch')),
        );
        await flushAsyncUi();
        expect(appState.transactionSoundsEnabled, isFalse);

        await tester.pumpWidget(buildHost(type: TransactionType.income));
        await pumpFrames(tester);
        await tester.tap(find.text('Open Add'));
        await pumpFrames(tester, count: 10);
        await tester.tap(find.widgetWithText(InkWell, '1'));
        await tester.pump();
        await tester.tap(find.widgetWithText(InkWell, '0'));
        await tester.pump();
        await tester.tap(find.widgetWithText(InkWell, '0'));
        await pumpFrames(tester);
        expect(find.text('100'), findsOneWidget);

        await tester.ensureVisible(find.text('Save'));
        await tester.tap(find.text('Save'));
        await flushAsyncUi();
        expect(playedAssets, isEmpty);
        expect(find.textContaining('Saved ₹100 Income!'), findsOneWidget);
      } finally {
        await tester.runAsync(() => deleteTempDirSafely(tempDir));
      }
    });
  });
}
