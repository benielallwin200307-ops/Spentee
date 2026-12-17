import '../models/budget.dart';
import '../models/motivation.dart';
import '../models/savings_goal.dart';
import '../models/transaction.dart';
import 'motivation_library.dart';
import 'notification_history_store.dart';
import 'notification_insights_engine.dart';
import 'roast_library.dart';
import '../utils/app_currency.dart';

/// Result of selecting a Spending Motivation notification, including
/// metadata for repetition-prevention history.
class MotivationSelectionResult {
  final MotivationItem item;
  final String observationKey;

  const MotivationSelectionResult({
    required this.item,
    required this.observationKey,
  });
}

/// Generates account-aware Spending Motivation notifications backed by
/// [NotificationInsightsEngine] and [NotificationHistoryStore].
class DynamicMotivationEngine {
  DynamicMotivationEngine._();

  static MotivationSelectionResult generateNotificationMotivation({
    required List<Transaction> transactions,
    List<Budget> budgets = const [],
    List<SavingsGoal> savingsGoals = const [],
    String language = 'English',
    String? currencySymbol,
    List<NotificationHistoryEntry> history = const [],
    DateTime? referenceDate,
    NotificationRepetitionPolicy policy = NotificationRepetitionPolicy.standard,
  }) {
    final now = referenceDate ?? DateTime.now();
    final canonLang = RoastLibrary.normalizeLanguage(language);
    final sym = currencySymbol ?? AppCurrencies.activeCurrency.symbol;
    final snapshot = NotificationInsightsEngine.analyzePatterns(
      transactions: transactions,
      budgets: budgets,
      savingsGoals: savingsGoals,
      referenceDate: now,
    );

    MotivationItem localizeCurrency(MotivationItem item) {
      return MotivationItem(
        id: item.id,
        language: item.language,
        text: AppCurrencies.applyCurrencySymbolToText(
          item.text,
          symbolOverride: sym,
        ),
        theme: item.theme,
        tone: item.tone,
        contextType: item.contextType,
        emoji: item.emoji,
      );
    }

    // If the account has insufficient transaction history, NEVER pretend to
    // know spending improvements or budget habits—select strictly general items.
    if (!snapshot.hasValidTransactionContext) {
      final generalPool = MotivationLibrary.getGeneralMotivations(canonLang);
      final chosen = NotificationHistoryStore.selectWithCooldown<MotivationItem>(
        candidates: generalPool,
        kind: 'motivation',
        history: history,
        referenceDate: now,
        idOf: (m) => m.id,
        themeOf: (m) => m.theme.name,
        observationOf: (m) => m.contextType.name,
        policy: policy,
      );
      return MotivationSelectionResult(
        item: localizeCurrency(chosen),
        observationKey: 'general_no_context',
      );
    }

    final allowedContexts = <MotivationContextType>{
      MotivationContextType.general,
    };

    final calc = snapshot.calc;
    final bool hasNetMonthSpend = calc.thisMonthExpense > 0.005;

    if (snapshot.isSpendingDecreasing) {
      allowedContexts.add(MotivationContextType.spendingDecreased);
    }
    if (calc.allBudgetsRespected && hasNetMonthSpend) {
      allowedContexts.add(MotivationContextType.withinBudget);
      allowedContexts.add(MotivationContextType.budgetImprovement);
    }
    if (snapshot.isRecoveringFromOverspending) {
      allowedContexts.add(MotivationContextType.overspendingRecovery);
      allowedContexts.add(MotivationContextType.budgetImprovement);
    }
    if (snapshot.hasFrequentDiscretionary && hasNetMonthSpend) {
      allowedContexts.add(MotivationContextType.frequentDiscretionary);
    }
    if (snapshot.hasConsistentTracking) {
      allowedContexts.add(MotivationContextType.consistentTracking);
    }
    if (calc.hasGoalReached ||
        (calc.thisMonthIncome > 0 &&
            calc.thisMonthExpense > 0 &&
            calc.thisMonthIncome > calc.thisMonthExpense)) {
      allowedContexts.add(MotivationContextType.savingsProgress);
    }
    if (calc.todayExpense <= 0.005 && hasNetMonthSpend) {
      allowedContexts.add(MotivationContextType.zeroTodaySpend);
    }

    // Order matched specific contexts by signal strength so high-value
    // behavioral insights surface ahead of passive zero-today observations.
    const contextPriority = [
      MotivationContextType.spendingDecreased,
      MotivationContextType.overspendingRecovery,
      MotivationContextType.withinBudget,
      MotivationContextType.frequentDiscretionary,
      MotivationContextType.budgetImprovement,
      MotivationContextType.savingsProgress,
      MotivationContextType.consistentTracking,
      MotivationContextType.zeroTodaySpend,
    ];

    final matchedSpecific = <MotivationItem>[];
    for (final ctx in contextPriority) {
      if (!allowedContexts.contains(ctx)) continue;
      matchedSpecific.addAll(
        MotivationLibrary.getForContexts(
          language: canonLang,
          allowedContexts: {ctx},
        ),
      );
    }
    final generalPool = MotivationLibrary.getGeneralMotivations(canonLang);

    // Combine matched specific items first, followed by general library for rich
    // diversity and cooldown compliance.
    final combinedCandidates = <MotivationItem>[
      ...matchedSpecific,
      ...generalPool,
    ];

    final chosen = NotificationHistoryStore.selectWithCooldown<MotivationItem>(
      candidates: combinedCandidates,
      kind: 'motivation',
      history: history,
      referenceDate: now,
      idOf: (m) => m.id,
      themeOf: (m) => m.theme.name,
      observationOf: (m) => m.contextType.name,
      policy: policy,
    );

    return MotivationSelectionResult(
      item: localizeCurrency(chosen),
      observationKey: chosen.contextType.name,
    );
  }
}
