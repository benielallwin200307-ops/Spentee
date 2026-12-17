import '../utils/app_currency.dart';

/// The 20 core financial motivation themes covered by Spentee.
enum MotivationTheme {
  spendingDiscipline,
  savingHabits,
  financialConsistency,
  impulseControl,
  smartSpending,
  budgetDiscipline,
  financialIndependence,
  positiveReinforcement,
  mindfulPurchasing,
  longTermGoals,
  financialProgress,
  overspendingRecovery,
  betterMoneyHabits,
  avoidingUnnecessary,
  responsibleSpending,
  understandingPatterns,
  financialAwareness,
  healthyRoutines,
  celebratingDecisions,
  sustainableGrowth,
}

/// Stylistic tone variations so notifications feel fresh and non-repetitive.
enum MotivationTone {
  encouraging,
  reflective,
  actionable,
  celebratory,
  grounding,
}

/// Verified account context buckets used to match motivation messages truthfully.
enum MotivationContextType {
  general,
  spendingDecreased,
  withinBudget,
  frequentDiscretionary,
  budgetImprovement,
  overspendingRecovery,
  consistentTracking,
  savingsProgress,
  zeroTodaySpend,
}

/// Structured localized definition for a spending motivation notification.
class MotivationDefinition {
  final String id;
  final MotivationTheme theme;
  final MotivationTone tone;
  final MotivationContextType contextType;
  final String emoji;
  final Map<String, String> translations;

  const MotivationDefinition({
    required this.id,
    required this.theme,
    required this.tone,
    required this.contextType,
    required this.emoji,
    required this.translations,
  });

  MotivationItem toMotivationItem(String language) {
    final text = translations[language] ?? translations['English'] ?? '';
    return MotivationItem(
      id: id,
      language: language,
      text: text,
      theme: theme,
      tone: tone,
      contextType: contextType,
      emoji: emoji,
    );
  }
}

/// A resolved motivation message ready for lock-screen display.
class MotivationItem {
  final String id;
  final String language;
  final String text;
  final MotivationTheme theme;
  final MotivationTone tone;
  final MotivationContextType contextType;
  final String emoji;

  const MotivationItem({
    required this.id,
    required this.language,
    required this.text,
    required this.theme,
    required this.tone,
    required this.contextType,
    this.emoji = '💚',
  });

  static final RegExp _placeholderPattern = RegExp(r'\{[a-zA-Z_]+\}');

  bool hasAllPlaceholdersFor(Map<String, String> placeholders) {
    for (final match in _placeholderPattern.allMatches(text)) {
      final rawToken = match.group(0)!;
      final key = rawToken.substring(1, rawToken.length - 1);
      if (!placeholders.containsKey(key)) return false;
    }
    return true;
  }

  MotivationItem populate(Map<String, String> placeholders, {String? currencySymbol}) {
    String formatted = text;
    placeholders.forEach((key, val) {
      formatted = formatted.replaceAll('{$key}', val);
    });
    formatted = AppCurrencies.applyCurrencySymbolToText(
      formatted.replaceAll('%%', '%'),
      symbolOverride: currencySymbol,
    );
    return MotivationItem(
      id: id,
      language: language,
      text: formatted,
      theme: theme,
      tone: tone,
      contextType: contextType,
      emoji: emoji,
    );
  }
}
