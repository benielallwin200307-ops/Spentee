import 'dart:convert';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../config/backend_config.dart';
import '../models/budget.dart';
import '../models/lent_borrowed_record.dart';
import '../models/roast.dart';
import '../models/savings_goal.dart';
import '../models/transaction.dart';
import '../utils/app_currency.dart';
import '../utils/storage_directory_resolver.dart';
import 'financial_intelligence_engine.dart';

/// Service managing Spentee AI responses, local storage of chat sessions,
/// deterministic financial intelligence, and connection to the secure backend proxy.
class AiChatService {
  AiChatService._();
  static final AiChatService instance = AiChatService._();

  /// Optional test hook for providing a mock Firebase ID token in unit tests.
  @visibleForTesting
  Future<String?> Function()? testIdTokenProvider;

  /// Optional test hook supporting force-refresh verification on 401 responses.
  @visibleForTesting
  Future<String?> Function({bool forceRefresh})? testIdTokenRefreshProvider;

  /// Optional test hook for overriding local chat history directory.
  @visibleForTesting
  Directory? testStorageDirOverride;

  String _chatHistoryFilename(String? uid) {
    final safeUid = (uid ?? '').trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    if (safeUid.isEmpty) {
      return 'spentee_chat_history.json';
    }
    return 'spentee_chat_history_$safeUid.json';
  }

  Future<Directory?> _resolveStorageDirectory() {
    return StorageDirectoryResolver.resolve(
      overrideDir: testStorageDirOverride,
    );
  }

  // Storage file helper for local chat history partitioned per account UID.
  Future<File?> _getHistoryFile({String? uid}) async {
    final dir = await _resolveStorageDirectory();
    if (dir == null) return null;
    return File('${dir.path}/${_chatHistoryFilename(uid)}');
  }

  /// Load all saved sessions from local disk.
  Future<List<ChatSession>> loadSessions({String? uid}) async {
    try {
      final file = await _getHistoryFile(uid: uid);
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final List<dynamic> list = jsonDecode(content);
          return list
              .map((item) => ChatSession.fromJson(item as Map<String, dynamic>))
              .toList();
        }
      }
    } catch (e) {
      debugPrint('Failed to load chat sessions: $e');
    }
    return [];
  }

  /// Save all sessions to local disk.
  Future<void> saveSessions(List<ChatSession> sessions, {String? uid}) async {
    try {
      final file = await _getHistoryFile(uid: uid);
      if (file == null) return;
      final data = sessions.map((s) => s.toJson()).toList();
      await file.writeAsString(jsonEncode(data));
    } catch (e) {
      debugPrint('Failed to save chat sessions: $e');
    }
  }

  /// Deletes persisted local chat history files for [uid] and legacy unpartitioned history.
  Future<void> deleteChatHistoryFiles({String? uid}) async {
    try {
      final dir = await _resolveStorageDirectory();
      if (dir == null) return;
      final targets = <File>[
        File('${dir.path}/spentee_chat_history.json'),
        if (uid != null && uid.trim().isNotEmpty)
          File('${dir.path}/${_chatHistoryFilename(uid)}'),
      ];
      for (final f in targets) {
        if (await f.exists()) {
          await f.delete();
        }
      }
    } catch (e) {
      debugPrint('Failed to delete chat history files: $e');
    }
  }

  /// Central resolved backend URL for Spentee AI.
  String getBackendUrl([String? urlOverride]) {
    return BackendConfig.getDefaultBackendUrl(urlOverride);
  }

  /// Asynchronously resolves definitive backend URL based on device environment.
  Future<String> resolveBackendUrl([String? urlOverride]) async {
    return await BackendConfig.getResolvedBackendUrl(urlOverride);
  }

  /// Backward-compatible list of candidate URLs containing only the central resolved URL.
  List<String> getCandidateBackendUrls([String? urlOverride]) {
    return [BackendConfig.getDefaultBackendUrl(urlOverride)];
  }

  /// Check backend health status against the central resolved URL.
  Future<Map<String, dynamic>> checkBackendHealth([String? urlOverride]) async {
    final baseUrl = await BackendConfig.getResolvedBackendUrl(urlOverride);
    if (!BackendConfig.isValidForCurrentBuild(baseUrl)) {
      return {
        'status': 'invalid_configuration',
        'isOnline': false,
      };
    }
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
      final normalized = baseUrl.endsWith('/')
          ? baseUrl.substring(0, baseUrl.length - 1)
          : baseUrl;
      final healthUri = normalized.endsWith('/spenteeAiChat')
          ? Uri.parse(normalized)
          : Uri.parse('$normalized/health');
      final request = await client.getUrl(healthUri);
      final response =
          await request.close().timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 5));
        final decoded = body.isNotEmpty ? jsonDecode(body) : {};
        if (decoded is Map<String, dynamic>) {
          final data = Map<String, dynamic>.from(decoded);
          data['isOnline'] = true;
          return data;
        }
      }
      return {
        'status': 'error',
        'isOnline': false,
        'statusCode': response.statusCode,
      };
    } catch (_) {
      return {
        'status': 'offline',
        'isOnline': false,
      };
    } finally {
      client?.close();
    }
  }

  Future<_TokenResolution> _resolveAuthToken({bool forceRefresh = false}) async {
    if (testIdTokenRefreshProvider != null) {
      final token = await testIdTokenRefreshProvider!(forceRefresh: forceRefresh);
      return _TokenResolution(token: token, authEnforced: true);
    }
    if (testIdTokenProvider != null) {
      final token = await testIdTokenProvider!();
      return _TokenResolution(token: token, authEnforced: true);
    }
    try {
      if (Firebase.apps.isNotEmpty) {
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) {
          return const _TokenResolution(token: null, authEnforced: true);
        }
        final token = await user.getIdToken(forceRefresh);
        return _TokenResolution(token: token, authEnforced: true);
      }
    } catch (_) {
      return const _TokenResolution(token: null, authEnforced: true);
    }
    return const _TokenResolution(token: null, authEnforced: false);
  }

  Uri _buildChatEndpointUri(String baseUrl) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/spenteeAiChat') || trimmed.endsWith('/api/chat')) {
      return Uri.parse(trimmed);
    }
    return Uri.parse('$trimmed/api/chat');
  }

  /// Strips financial summaries and numbers from history turns when the user has not
  /// consented to personal data sharing with the AI backend.
  static bool _containsFinancialNumbers(String text) {
    final hasCurrency = text.contains('₹') ||
        text.contains('\$') ||
        text.contains('£') ||
        text.contains('€') ||
        text.contains('د.إ') ||
        RegExp(r'\b(INR|USD|GBP|EUR|AED|CAD|AUD|SGD)\b').hasMatch(text);
    final hasFinancialTerms = RegExp(
      r'\b(spent|spending|income|budget|savings rate|deficit|net savings|outflow)\b',
      caseSensitive: false,
    ).hasMatch(text);
    return hasCurrency && hasFinancialTerms;
  }

  /// Generate a contextual response from Spentee AI.
  /// 1. Tries deterministic personal finance calculation first (100% accurate, local).
  /// 2. If unrelated question, blocks locally with friendly guidance (no backend call).
  /// 3. If general financial question, connects to secure proxy backend with Firebase auth.
  /// 4. If backend is offline or unauthenticated, returns safe guidance without exposing secrets.
  Future<ChatMessage> generateResponse({
    required String query,
    required List<Transaction> transactions,
    List<Budget> budgets = const [],
    List<SavingsGoal> savingsGoals = const [],
    List<LentBorrowedRecord> debts = const [],
    double? availableBalance,
    List<String> recentRoastIds = const [],
    String language = 'English',
    RoastIntensity roastIntensity = RoastIntensity.savage,
    void Function(String roastId)? onRoastGenerated,
    DateTime? referenceDate,
    required bool userConsentedToDataAnalysis,
    required String userMascot,
    List<ChatMessage> conversationHistory = const [],
    String? backendUrlOverride,
    AppCurrency? currency,
  }) async {
    final now = referenceDate ?? DateTime.now();
    final activeCurrency = currency ?? AppCurrencies.activeCurrency;
    final savePromptButton = AppCurrencies.applyCurrencySymbolToText(
      'How can I save ₹800 this month?',
      currency: activeCurrency,
    );

    // Extract most recent roast response text so follow-up roast requests do not repeat back-to-back.
    String? previousRoastText;
    const roastPrefix = '🔥 **Spentee Roast:**';
    for (int i = conversationHistory.length - 1; i >= 0; i--) {
      final msg = conversationHistory[i];
      if (!msg.isUser && msg.text.startsWith(roastPrefix)) {
        previousRoastText =
            msg.text.substring(roastPrefix.length).trim();
        break;
      }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Phase 1: Local Deterministic Financial Engine
    // ─────────────────────────────────────────────────────────────────────────
    final engineResult = FinancialIntelligenceEngine.instance.evaluateQuery(
      query: query,
      transactions: transactions,
      budgets: budgets,
      savingsGoals: savingsGoals,
      debts: debts,
      availableBalance: availableBalance,
      recentRoastIds: recentRoastIds,
      language: language,
      roastIntensity: roastIntensity,
      previousRoastText: previousRoastText,
      referenceDate: now,
      userConsented: userConsentedToDataAnalysis,
      currency: activeCurrency,
    );

    if (engineResult != null) {
      if (engineResult.generatedRoastId != null &&
          engineResult.generatedRoastId!.isNotEmpty) {
        onRoastGenerated?.call(engineResult.generatedRoastId!);
      }
      return ChatMessage(
        id: 'ai_${now.millisecondsSinceEpoch}',
        isUser: false,
        timestamp: now,
        text: engineResult.text,
        actionButtons: engineResult.actionButtons,
        hasPlanCard: engineResult.hasPlanCard,
        planData: engineResult.planData,
      );
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Phase 1.5: Pre-Screening: Block Unrelated Questions Locally
    // ─────────────────────────────────────────────────────────────────────────
    if (!FinancialIntelligenceEngine.isFinancialQuery(query)) {
      return ChatMessage(
        id: 'ai_${now.millisecondsSinceEpoch}',
        isUser: false,
        timestamp: now,
        text:
            "I'm Spentee AI 💚 I can help you understand your money, analyse your spending, track budgets, explain financial concepts, and roast your spending habits. Ask me something finance-related!",
        actionButtons: const [
          'How much did I spend this month?',
          'Where did most of my money go?',
          'How much budget do I have left?',
          'What is an SIP?',
        ],
      );
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Phase 2: Authenticated Secure Backend Proxy for General-Purpose AI
    // ─────────────────────────────────────────────────────────────────────────
    final tokenResolution = await _resolveAuthToken();
    if (tokenResolution.authEnforced &&
        (tokenResolution.token == null || tokenResolution.token!.isEmpty)) {
      return ChatMessage(
        id: 'ai_${now.millisecondsSinceEpoch}',
        isUser: false,
        timestamp: now,
        isError: true,
        text:
            '🔒 **Sign In Required for Cloud AI**\n\n'
            'Please sign in with a verified Spentee account to use general conversational AI.\n\n'
            '💡 *Your local financial calculations, budgets, and savings insights continue to work offline!*',
        actionButtons: const [
          'How much did I spend today?',
          'Where did most of my money go?',
          'How much budget do I have left?',
        ],
      );
    }

    final backendUrl =
        await BackendConfig.getResolvedBackendUrl(backendUrlOverride);
    if (!BackendConfig.isValidForCurrentBuild(backendUrl)) {
      return ChatMessage(
        id: 'ai_${now.millisecondsSinceEpoch}',
        isUser: false,
        timestamp: now,
        isError: true,
        text:
            '⚠️ **AI Backend Service Unavailable**\n\n'
            'Spentee AI cloud service requires a secure HTTPS backend connection.\n\n'
            '💡 *Your local financial calculations, budgets, and savings goals continue to work offline.*',
        actionButtons: const [
          'How much did I spend today?',
          'Where did most of my money go?',
          'How much budget do I have left?',
        ],
      );
    }

    // Build payload with strict privacy guarantees
    final isPersonalFinancialQuery = _isPersonalFinancialQuery(query);
    final Map<String, dynamic> summaryPayload;
    if (userConsentedToDataAnalysis && isPersonalFinancialQuery) {
      summaryPayload = FinancialIntelligenceEngine.buildMinimalSummary(
        transactions: transactions,
        budgets: budgets,
        userConsented: true,
      )..['include_in_prompt'] = true;
    } else {
      summaryPayload = {
        'consent': false,
        'include_in_prompt': false,
      };
    }

    // Drop trailing duplicate query
    final effectiveHistory = conversationHistory.isNotEmpty &&
            conversationHistory.last.isUser &&
            conversationHistory.last.text.trim().toLowerCase() ==
                query.trim().toLowerCase()
        ? conversationHistory.sublist(0, conversationHistory.length - 1)
        : conversationHistory;

    final historyPayload = effectiveHistory
        .where((m) => m.text.isNotEmpty && !m.isError)
        .where((m) =>
            userConsentedToDataAnalysis || !_containsFinancialNumbers(m.text))
        .map((m) => {
              'role': m.isUser ? 'user' : 'model',
              'text': m.text.length > 1500 ? m.text.substring(0, 1500) : m.text,
            })
        .toList();

    final trimmedQuery = query.trim();
    final boundedQuery =
        trimmedQuery.length > 1500 ? trimmedQuery.substring(0, 1500) : trimmedQuery;

    final bodyData = jsonEncode({
      'message': boundedQuery,
      'summary': summaryPayload,
      'history': historyPayload,
    });

    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
      final requestUri = _buildChatEndpointUri(backendUrl);

      Future<(int statusCode, String body)> sendRequest(String? token) async {
        final request = await client!.postUrl(requestUri);
        request.headers.contentType = ContentType.json;
        if (token != null && token.isNotEmpty) {
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $token',
          );
        }
        request.write(bodyData);
        final response =
            await request.close().timeout(const Duration(seconds: 25));
        final responseBody = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 25));
        return (response.statusCode, responseBody);
      }

      var activeToken = tokenResolution.token;
      var (statusCode, responseBody) = await sendRequest(activeToken);

      // Silently force-refresh expired ID tokens once on 401 before failing.
      if (statusCode == 401 && tokenResolution.authEnforced) {
        final refreshed = await _resolveAuthToken(forceRefresh: true);
        if (refreshed.token != null &&
            refreshed.token!.isNotEmpty &&
            refreshed.token != activeToken) {
          activeToken = refreshed.token;
          (statusCode, responseBody) = await sendRequest(activeToken);
        }
      }

      Map<String, dynamic> jsonResponse = {};
      bool validJsonObject = false;
      if (responseBody.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(responseBody);
          if (decoded is Map<String, dynamic>) {
            jsonResponse = decoded;
            validJsonObject = true;
          } else if (decoded is Map) {
            jsonResponse = Map<String, dynamic>.from(decoded);
            validJsonObject = true;
          }
        } catch (_) {
          validJsonObject = false;
        }
      } else {
        validJsonObject = true;
      }

      if (statusCode == 200) {
        final rawReply = validJsonObject ? jsonResponse['reply'] : null;
        if (rawReply is String && rawReply.trim().isNotEmpty) {
          return ChatMessage(
            id: 'ai_${now.millisecondsSinceEpoch}',
            isUser: false,
            timestamp: now,
            text: rawReply.trim(),
            actionButtons: [
              savePromptButton,
              'Where did most of my money go?',
              'How much budget do I have left?',
            ],
          );
        }
        return ChatMessage(
          id: 'ai_${now.millisecondsSinceEpoch}',
          isUser: false,
          timestamp: now,
          isError: true,
          text:
              '⚠️ **Unexpected AI Response**\n\n'
              'The AI service returned an empty or invalid response. Please tap **Retry Connection** or ask about your local spending.',
          actionButtons: const [
            'Retry Connection',
            'How much did I spend today?',
            'Where did most of my money go?',
          ],
        );
      }

      if (statusCode == 401 || statusCode == 403) {
        return ChatMessage(
          id: 'ai_${now.millisecondsSinceEpoch}',
          isUser: false,
          timestamp: now,
          isError: true,
          text:
              '🔒 **Authentication Required**\n\n'
              'Your session could not be verified for Spentee AI cloud requests. Please sign in again and retry.',
          actionButtons: const [
            'Retry Connection',
            'How much did I spend today?',
            'How much budget do I have left?',
          ],
        );
      }

      // Backend running but unconfigured (503)
      if (statusCode == 503 ||
          jsonResponse['error'] == 'Backend Unconfigured' ||
          jsonResponse['error'] == 'Service Unavailable') {
        return ChatMessage(
          id: 'ai_${now.millisecondsSinceEpoch}',
          isUser: false,
          timestamp: now,
          isError: true,
          text:
              '⚙️ **Spentee AI Service Unavailable**\n\n'
              'The Spentee AI cloud service is currently unconfigured or temporarily unavailable. Please try again later.\n\n'
              '💡 *Your local financial calculations, budgets, and savings goals continue to work offline!*',
          actionButtons: const [
            'Retry Connection',
            'How much did I spend today?',
            'Where did most of my money go?',
            'How much budget do I have left?',
          ],
        );
      }

      // Rate limit (429)
      if (statusCode == 429) {
        return ChatMessage(
          id: 'ai_${now.millisecondsSinceEpoch}',
          isUser: false,
          timestamp: now,
          text:
              '⏳ **AI Provider Rate Limit Reached**\n\n'
              'You have sent several requests in a short period. Please wait a few moments and tap Retry.',
          isError: true,
          actionButtons: const [
            'Retry Connection',
            'How much did I spend today?',
            'How much budget do I have left?',
          ],
        );
      }

      // Upstream Gateway Timeout (504)
      if (statusCode == 504 ||
          jsonResponse['error'] == 'Gateway Timeout') {
        return ChatMessage(
          id: 'ai_${now.millisecondsSinceEpoch}',
          isUser: false,
          timestamp: now,
          text:
              '⏱️ **AI Response Timed Out**\n\n'
              'The AI service took too long to generate a response. Please tap Retry to try again.',
          isError: true,
          actionButtons: const [
            'Retry Connection',
            'How much did I spend today?',
            'Where did most of my money go?',
          ],
        );
      }

      // Other backend error (sanitized)
      return ChatMessage(
        id: 'ai_${now.millisecondsSinceEpoch}',
        isUser: false,
        timestamp: now,
        text:
            '⚠️ **AI Backend Service Error**\n\nCould not complete your AI request right now. You can retry your query or inspect your local financial totals.',
        isError: true,
        actionButtons: const [
          'Retry Connection',
          'How much did I spend today?',
          'Where did most of my money go?',
        ],
      );
    } catch (_) {
      return ChatMessage(
        id: 'ai_${now.millisecondsSinceEpoch}',
        isUser: false,
        timestamp: now,
        isError: true,
        text:
            '🔌 **Spentee AI Backend Offline**\n\n'
            'Unable to reach the Spentee AI service right now. Check your internet connection and tap **Retry Connection** below.\n\n'
            '💡 **Your financial data stays available:** all spending totals, budgets, and savings goals continue to calculate deterministically offline.',
        actionButtons: const [
          'Retry Connection',
          'How much did I spend today?',
          'How much did I earn this month?',
          'Where did most of my money go?',
          'How much budget do I have left?',
        ],
      );
    } finally {
      client?.close();
    }
  }

  /// Determines whether a user prompt explicitly requests personal financial advice,
  /// review, or analysis regarding their own accounts, budgets, or spending.
  static bool _isPersonalFinancialQuery(String query) {
    final lower = query.toLowerCase();
    final personalTriggers = [
      'my spend',
      'my budget',
      'my expense',
      'my income',
      'my money',
      'my transaction',
      'my finance',
      'my saving',
      'can i afford',
      'should i buy',
      'did i spend',
      'how much did i',
      'how much do i have',
      'review my',
      'analyze my',
      'break down my',
    ];
    return personalTriggers.any((trigger) => lower.contains(trigger));
  }
}

class _TokenResolution {
  final String? token;
  final bool authEnforced;

  const _TokenResolution({
    required this.token,
    required this.authEnforced,
  });
}
