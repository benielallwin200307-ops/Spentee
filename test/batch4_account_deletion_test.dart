import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/services/ai_chat_service.dart';
import 'package:spentee/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 4 – Issue 17: Safe Account Deletion Order, Error Preservation & Logout Cleanup', () {
    test('deleteAccount reauthenticates BEFORE deleting remote Firestore or local data', () async {
      final appState = AppState();
      const uid = 'firebase_uid_order_test';
      appState.initSyncForTesting(uid);
      final callOrder = <String>[];

      final storageDir = Directory('.spentee_storage');
      if (!await storageDir.exists()) {
        await storageDir.create(recursive: true);
      }
      final txFile = File('${storageDir.path}/spentee_transactions_$uid.json');
      final txBakFile = File('${storageDir.path}/spentee_transactions_$uid.json.bak');
      final chatFile = File('${storageDir.path}/spentee_chat_history_$uid.json');
      await txFile.writeAsString('[]');
      await txBakFile.writeAsString('[]');
      await chatFile.writeAsString('[]');

      addTearDown(() async {
        for (final f in [txFile, txBakFile, chatFile]) {
          if (await f.exists()) await f.delete();
        }
      });

      appState.testReauthHandler = (u, pwd) async {
        expect(u, uid);
        expect(pwd, 'SecretPass1');
        callOrder.add('reauth');
      };
      appState.testRemoteDataDeleteHandler = (u) async {
        expect(u, uid);
        callOrder.add('firestore_delete');
      };
      appState.testAuthDeleteHandler = (u, pwd) async {
        expect(u, uid);
        callOrder.add('auth_delete');
      };

      await appState.deleteAccount(passwordForReauth: 'SecretPass1');

      expect(callOrder, ['reauth', 'firestore_delete', 'auth_delete']);
      expect(await txFile.exists(), isFalse);
      expect(await txBakFile.exists(), isFalse);
      expect(await chatFile.exists(), isFalse);
      expect(appState.isAuthenticated, isFalse);
      expect(appState.userUid, isEmpty);
      expect(appState.userConsentedToDataAnalysis, isFalse);
      expect(appState.chatMessages, isEmpty);
      expect(appState.chatHistorySessions, isEmpty);
    });

    test('requires-recent-login aborts BEFORE deleting Firestore data or local files', () async {
      final appState = AppState();
      const uid = 'firebase_uid_reauth_fail';
      appState.initSyncForTesting(uid);

      await appState.addTransaction(Transaction(
        id: 'tx_keep_1',
        title: 'Lunch',
        amount: 200,
        date: DateTime(2026, 12, 1),
        category: 'Food & Drinks',
        icon: Icons.restaurant,
        categoryColor: Colors.pink,
        type: TransactionType.expense,
      ));

      final storageDir = Directory('.spentee_storage');
      final txFile = File('${storageDir.path}/spentee_transactions_$uid.json');
      await txFile.writeAsString('[{"id":"tx_keep_1"}]');
      addTearDown(() async {
        if (await txFile.exists()) await txFile.delete();
      });

      bool firestoreDeleteCalled = false;
      appState.testReauthHandler = (u, pwd) async {
        throw FirebaseAuthException(code: 'requires-recent-login');
      };
      appState.testRemoteDataDeleteHandler = (u) async {
        firestoreDeleteCalled = true;
      };
      appState.testAuthDeleteHandler = (u, pwd) async {};

      await expectLater(
        () => appState.deleteAccount(),
        throwsA(isA<FirebaseAuthException>()),
      );

      expect(firestoreDeleteCalled, isFalse);
      expect(await txFile.exists(), isTrue);
      expect(appState.isAuthenticated, isTrue);
      expect(appState.transactions, isNotEmpty);
    });

    test('remote Firestore failure preserves local files cleanly so retry remains safe', () async {
      final appState = AppState();
      const uid = 'firebase_uid_network_fail';
      appState.initSyncForTesting(uid);

      final storageDir = Directory('.spentee_storage');
      if (!await storageDir.exists()) {
        await storageDir.create(recursive: true);
      }
      final txFile = File('${storageDir.path}/spentee_transactions_$uid.json');
      await txFile.writeAsString('[]');
      addTearDown(() async {
        if (await txFile.exists()) await txFile.delete();
      });

      appState.testReauthHandler = (u, pwd) async {};
      appState.testRemoteDataDeleteHandler = (u) async {
        throw Exception('network-request-failed');
      };
      appState.testAuthDeleteHandler = (u, pwd) async {};

      await expectLater(
        () => appState.deleteAccount(),
        throwsException,
      );

      expect(await txFile.exists(), isTrue);
      expect(appState.isAuthenticated, isTrue);
    });

    test('logout clears chat messages, sessions, and consent state cleanly', () async {
      final appState = AppState();
      const uid = 'local_logout_test_user';
      appState.initSyncForTesting(uid);
      appState.setConsentForAnalysis(true);
      await appState.loadChatSessionsFromDisk();
      await appState.sendUserChatMessage('What did I spend today?');
      expect(appState.userConsentedToDataAnalysis, isTrue);
      expect(appState.chatMessages, isNotEmpty);

      await appState.logout();

      expect(appState.isAuthenticated, isFalse);
      expect(appState.userUid, isEmpty);
      expect(appState.userConsentedToDataAnalysis, isFalse);
      expect(appState.chatMessages, isEmpty);
      expect(appState.chatHistorySessions, isEmpty);
      await AiChatService.instance.deleteChatHistoryFiles(uid: uid);
    });
  });
}
