import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/config/backend_config.dart';
import 'package:spentee/models/roast.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/services/ai_chat_service.dart';
import 'package:flutter/material.dart';

void main() {
  group('Batch 4 – Issue 16: Backend & Firebase Security', () {
    tearDown(() {
      AiChatService.instance.testIdTokenProvider = null;
      BackendConfig.customUrl = null;
    });

    test('BackendConfig enforces HTTPS vs localhost checks correctly', () {
      expect(BackendConfig.isHttpsUrl('https://asia-south1-spentee-41ec7.cloudfunctions.net/spenteeAiChat'), isTrue);
      expect(BackendConfig.isHttpsUrl('http://10.0.2.2:3000'), isFalse);
      expect(BackendConfig.isLocalDevUrl('http://localhost:3000'), isTrue);
      expect(BackendConfig.isLocalDevUrl('http://10.0.2.2:3000'), isTrue);
      expect(BackendConfig.isLocalDevUrl('https://asia-south1-spentee-41ec7.cloudfunctions.net/spenteeAiChat'), isFalse);
    });

    test('AiChatService blocks cloud AI request when authenticated token is unavailable', () async {
      AiChatService.instance.testIdTokenProvider = () async => null;

      final reply = await AiChatService.instance.generateResponse(
        query: 'What is a Mutual Fund?',
        transactions: const [],
        userConsentedToDataAnalysis: false,
        userMascot: 'mascot_main',
        backendUrlOverride: 'http://127.0.0.1:59999',
      );

      expect(reply.isError, isTrue);
      expect(reply.text, contains('Sign In Required'));
    });

    test('AiChatService sends Authorization Bearer token and strips personal financial history when unconsented', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      String? authHeader;
      Map<String, dynamic>? receivedBody;

      server.listen((req) async {
        authHeader = req.headers.value(HttpHeaders.authorizationHeader);
        final raw = await utf8.decoder.bind(req).join();
        receivedBody = jsonDecode(raw) as Map<String, dynamic>;
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'reply': 'An SIP invests a fixed sum periodically.'}));
        await req.response.close();
      });

      AiChatService.instance.testIdTokenProvider = () async => 'firebase_mock_id_token_1234567890';

      final response = await AiChatService.instance.generateResponse(
        query: 'What is an SIP?',
        transactions: [
          Transaction(
            id: 'tx_secret',
            title: 'Private Salary',
            amount: 95000,
            category: 'Salary',
            icon: Icons.wallet,
            categoryColor: Colors.green,
            date: DateTime(2026, 12, 1),
            type: TransactionType.income,
          ),
        ],
        userConsentedToDataAnalysis: false,
        userMascot: 'mascot_main',
        conversationHistory: [
          ChatMessage(
            id: 'm1',
            isUser: false,
            timestamp: DateTime(2026, 12, 1),
            text: 'Your Monthly Income is ₹95,000 and Spending is ₹12,000.',
          ),
          ChatMessage(
            id: 'm2',
            isUser: true,
            timestamp: DateTime(2026, 12, 1),
            text: 'Thanks!',
          ),
        ],
        backendUrlOverride: 'http://127.0.0.1:${server.port}',
      );

      expect(response.isError, isFalse);
      expect(response.text, contains('SIP'));
      expect(authHeader, 'Bearer firebase_mock_id_token_1234567890');
      expect(receivedBody, isNotNull);
      expect(receivedBody!['summary']['consent'], isFalse);
      expect(receivedBody!['summary']['include_in_prompt'], isFalse);
      // Personal ₹95,000 message must be filtered out when unconsented
      final sentHistoryText = jsonEncode(receivedBody!['history']);
      expect(sentHistoryText.contains('95,000'), isFalse);
    });

    test('AiChatService never exposes internal backend URLs or .env paths on errors', () async {
      AiChatService.instance.testIdTokenProvider = () async => 'firebase_mock_id_token_1234567890';

      final reply = await AiChatService.instance.generateResponse(
        query: 'Explain ETFs simply',
        transactions: const [],
        userConsentedToDataAnalysis: false,
        userMascot: 'mascot_main',
        backendUrlOverride: 'http://127.0.0.1:59998',
      );

      expect(reply.isError, isTrue);
      expect(reply.text.contains('127.0.0.1:59998'), isFalse);
      expect(reply.text.contains('backend/.env'), isFalse);
    });

    test('Firebase config, Storage deny-all rules, Cloud Functions, and AndroidManifest backup setting exist', () {
      final storageRules = File('storage.rules').readAsStringSync();
      expect(storageRules, contains('allow read, write: if false;'));

      final firebaseJson = File('firebase.json').readAsStringSync();
      expect(firebaseJson, contains('"storage"'));
      expect(firebaseJson, contains('"functions"'));

      final firebaserc = File('.firebaserc').readAsStringSync();
      expect(firebaserc, contains('spentee-41ec7'));

      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:allowBackup="false"'));
    });
  });
}
