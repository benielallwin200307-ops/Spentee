import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/config/app_config.dart';
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/roast.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/services/ai_chat_service.dart';
import 'package:spentee/services/roast_engine.dart';
import 'package:spentee/services/roast_library.dart';
import 'package:spentee/utils/storage_directory_resolver.dart';

void main() {
  group('Batch 6 Audit Fixes Verification', () {
    const supportedLanguages = [
      'English',
      'Tamil',
      'Hindi',
      'Telugu',
      'Malayalam',
      'Kannada',
    ];

    test('Dynamic data-driven roast templates are genuinely localized across all 6 languages and 3 intensities', () {
      final now = DateTime(2026, 12, 2, 12, 0);
      final txs = [
        Transaction(
          id: 'tx_1',
          title: 'Biryani',
          amount: 1200.0,
          type: TransactionType.expense,
          category: 'Food & Dining',
          icon: Icons.restaurant,
          categoryColor: Colors.orange,
          date: now,
        ),
        Transaction(
          id: 'tx_2',
          title: 'Dinner',
          amount: 1500.0,
          type: TransactionType.expense,
          category: 'Food & Dining',
          icon: Icons.restaurant,
          categoryColor: Colors.orange,
          date: now,
        ),
        Transaction(
          id: 'tx_3',
          title: 'Lunch',
          amount: 800.0,
          type: TransactionType.expense,
          category: 'Food & Dining',
          icon: Icons.restaurant,
          categoryColor: Colors.orange,
          date: now,
        ),
      ];
      final budgets = [
        Budget(
          id: 'b_food',
          category: 'Food & Dining',
          limitAmount: 2000.0,
          year: now.year,
          month: now.month,
        ),
      ];

      final englishByIntensity = <RoastIntensity, String>{};
      for (final intensity in RoastIntensity.values) {
        final eng = DynamicRoastEngine.generateRoast(
          transactions: txs,
          budgets: budgets,
          language: 'English',
          intensity: intensity,
          referenceDate: now,
        );
        englishByIntensity[intensity] = eng.text;
        expect(eng.text.contains('{amount}'), isFalse);
        expect(eng.text.contains('{category}'), isFalse);
        expect(eng.text.contains('{budget}'), isFalse);
      }

      for (final lang in supportedLanguages.where((l) => l != 'English')) {
        for (final intensity in RoastIntensity.values) {
          final templates = RoastLibrary.getDataDrivenTemplates(
            lang,
            intensity: intensity,
          );
          expect(templates, isNotEmpty);
          for (final t in templates) {
            expect(t.language, lang);
            expect(t.intensity, intensity);
            final englishEquiv = RoastLibrary.getDataDrivenTemplates(
              'English',
              intensity: intensity,
            ).where((e) => e.id == t.id).firstOrNull;
            if (englishEquiv != null) {
              expect(
                t.text,
                isNot(equals(englishEquiv.text)),
                reason: 'Template ${t.id} for $lang should not duplicate English text',
              );
            }
          }

          final generated = DynamicRoastEngine.generateRoast(
            transactions: txs,
            budgets: budgets,
            language: lang,
            intensity: intensity,
            referenceDate: now,
          );
          expect(generated.language, lang);
          expect(generated.text.trim(), isNotEmpty);
          expect(generated.text, isNot(equals(englishByIntensity[intensity])));
          expect(generated.text.contains('{amount}'), isFalse);
          expect(generated.text.contains('{budget}'), isFalse);
        }
      }
    });

    test('AppConfig default version and buildNumber align with pubspec version 1.0.1+10', () {
      expect(AppConfig.version, '1.0.1');
      expect(AppConfig.buildNumber, '10');
    });

    test('StorageDirectoryResolver and AiChatService persist and delete isolated chat history', () async {
      final tempDir = await Directory.systemTemp.createTemp('spentee_batch6_');
      try {
        final resolved = await StorageDirectoryResolver.resolve(overrideDir: tempDir);
        expect(resolved, isNotNull);
        expect(resolved!.path, tempDir.path);

        AiChatService.instance.testStorageDirOverride = tempDir;
        final session = ChatSession(
          id: 's_batch6',
          title: 'Audit Chat',
          createdAt: DateTime(2026, 12, 2, 10, 0),
          updatedAt: DateTime(2026, 12, 2, 10, 0),
          messages: [
            ChatMessage(
              id: 'm1',
              text: 'Test question',
              isUser: true,
              timestamp: DateTime(2026, 12, 2, 10, 0),
            ),
          ],
        );

        await AiChatService.instance.saveSessions([session], uid: 'user_b6');
        final loaded = await AiChatService.instance.loadSessions(uid: 'user_b6');
        expect(loaded.length, 1);
        expect(loaded.first.id, 's_batch6');

        await AiChatService.instance.deleteChatHistoryFiles(uid: 'user_b6');
        final afterDelete = await AiChatService.instance.loadSessions(uid: 'user_b6');
        expect(afterDelete, isEmpty);
      } finally {
        AiChatService.instance.testStorageDirOverride = null;
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test('AndroidManifest declares mailto scheme query for Email Support launcher', () {
      final manifestFile = File('android/app/src/main/AndroidManifest.xml');
      expect(manifestFile.existsSync(), isTrue);
      final xml = manifestFile.readAsStringSync();
      expect(xml, contains('android.intent.action.SENDTO'));
      expect(xml, contains('android:scheme="mailto"'));
    });
  });
}
