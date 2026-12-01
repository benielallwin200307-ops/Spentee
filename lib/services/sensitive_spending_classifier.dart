import 'package:flutter/material.dart';
import '../models/category_model.dart';
import '../models/transaction.dart';

/// Classifies spending categories and transaction groups to ensure essential,
/// family-support, medical, housing, utility-bill, and debt-obligation spending
/// is never mocked, roasted, or targeted with insensitive cut advice.
class SensitiveSpendingClassifier {
  SensitiveSpendingClassifier._();

  // Multi-word or long substring stems safe for substring checks
  static const List<String> _sensitiveStems = [
    'family',
    'parent',
    'mother',
    'father',
    'dependent',
    'elder',
    'remittance',
    'health',
    'medical',
    'medicine',
    'hospital',
    'doctor',
    'clinic',
    'pharmacy',
    'chemist',
    'dental',
    'therapy',
    'diagnostic',
    'surgery',
    'wellness',
    'apartment',
    'housing',
    'hostel',
    'landlord',
    'mortgage',
    'utilit',
    'electric',
    'broadband',
    'water bill',
    'gas bill',
    'phone bill',
    'internet bill',
    'repayment',
    'installment',
    'instalment',
    'insurance',
    'tuition',
    'school fee',
    'college fee',
    'education',
  ];

  // Short terms checked with strict word boundaries so "restaurant" != "rent"
  static const List<String> _sensitiveWordTokens = [
    'mom',
    'mum',
    'dad',
    'rent',
    'lease',
    'bill',
    'bills',
    'emi',
    'emis',
    'loan',
    'loans',
    'care',
    'tax',
    'taxes',
    'wifi',
    'maintenance',
    'home',
  ];

  static final Set<int> _sensitiveIconCodePoints = {
    Icons.medical_services_rounded.codePoint,
    Icons.health_and_safety_rounded.codePoint,
    Icons.local_hospital_rounded.codePoint,
    Icons.medication_rounded.codePoint,
    Icons.home_rounded.codePoint,
    Icons.house_rounded.codePoint,
    Icons.apartment_rounded.codePoint,
    Icons.family_restroom_rounded.codePoint,
    Icons.elderly_rounded.codePoint,
    Icons.child_care_rounded.codePoint,
    Icons.receipt_long_rounded.codePoint,
    Icons.bolt_rounded.codePoint,
    Icons.water_drop_rounded.codePoint,
    Icons.account_balance_rounded.codePoint,
    Icons.school_rounded.codePoint,
  };

  static const List<String> _discretionaryStems = [
    'food',
    'dining',
    'restaurant',
    'swiggy',
    'zomato',
    'cafe',
    'coffee',
    'snack',
    'drink',
    'shop',
    'cloth',
    'fashion',
    'apparel',
    'retail',
    'electronic',
    'gadget',
    'amazon',
    'flipkart',
    'myntra',
    'online',
    'entertain',
    'movie',
    'cinema',
    'concert',
    'game',
    'gaming',
    'subscript',
    'netflix',
    'spotify',
    'hotstar',
    'prime',
    'stream',
    'travel',
    'vacation',
    'trip',
    'salon',
    'beauty',
    'luxury',
    'lifestyle',
    'impulse',
    'hobby',
    'party',
    'transport',
    'commute',
    'grocer',
    'supermarket',
  ];

  static const List<String> _discretionaryWordTokens = [
    'tea',
    'bar',
    'pub',
    'spa',
    'cab',
    'ola',
    'uber',
    'fuel',
    'metro',
    'gift',
    'gifts',
  ];

  static final List<RegExp> _sensitiveTokenRegexes = _sensitiveWordTokens
      .map((w) => RegExp('\\b${RegExp.escape(w)}\\b'))
      .toList();

  static final List<RegExp> _discretionaryTokenRegexes = _discretionaryWordTokens
      .map((w) => RegExp('\\b${RegExp.escape(w)}\\b'))
      .toList();

  static bool _textMatchesSensitive(String rawText) {
    final lower = rawText.trim().toLowerCase();
    if (lower.isEmpty) return false;
    for (final stem in _sensitiveStems) {
      if (lower.contains(stem)) return true;
    }
    for (final rx in _sensitiveTokenRegexes) {
      if (rx.hasMatch(lower)) return true;
    }
    return false;
  }

  static bool _textMatchesDiscretionary(String rawText) {
    final lower = rawText.trim().toLowerCase();
    if (lower.isEmpty) return false;
    for (final stem in _discretionaryStems) {
      if (lower.contains(stem)) return true;
    }
    for (final rx in _discretionaryTokenRegexes) {
      if (rx.hasMatch(lower)) return true;
    }
    return false;
  }

  /// Returns true if [category] (or its custom icon / transactions within that category)
  /// represents sensitive family, parental, healthcare, housing, essential utility, or debt spending.
  static bool isSensitiveCategory(
    String category, {
    CategoryItem? categoryItem,
    Iterable<Transaction> transactions = const [],
  }) {
    if (_textMatchesSensitive(category)) {
      return true;
    }
    if (categoryItem != null &&
        _sensitiveIconCodePoints.contains(categoryItem.icon.codePoint)) {
      return true;
    }
    // Well-known discretionary categories (e.g. Food & Dining, Shopping, Entertainment)
    // should not be misclassified as family support over casual titles like "Family Dinner".
    if (_textMatchesDiscretionary(category)) {
      return false;
    }

    final normTarget = _normalize(category);
    for (final tx in transactions) {
      if (tx.isDeleted) continue;
      if (_normalize(tx.category) != normTarget) continue;
      if (_textMatchesSensitive(tx.title) || _textMatchesSensitive(tx.note)) {
        return true;
      }
      if (_sensitiveIconCodePoints.contains(tx.icon.codePoint)) {
        return true;
      }
    }
    return false;
  }

  /// Returns true ONLY when a category is definitely discretionary/roast-safe and
  /// NOT sensitive or ambiguous/unclassified.
  /// Any uncertain custom category safely returns false so users are never mocked
  /// over unidentified personal obligations.
  static bool isRoastSafeCategory(
    String category, {
    CategoryItem? categoryItem,
    Iterable<Transaction> transactions = const [],
  }) {
    if (isSensitiveCategory(
      category,
      categoryItem: categoryItem,
      transactions: transactions,
    )) {
      return false;
    }
    return _textMatchesDiscretionary(category);
  }

  /// Returns true when a category is safe to suggest discretionary trimming
  /// (explicitly excludes Transport/Groceries/Fuel as well as all sensitive/ambiguous categories).
  static bool isDiscretionaryTrimCandidate(
    String category, {
    CategoryItem? categoryItem,
    Iterable<Transaction> transactions = const [],
  }) {
    if (isSensitiveCategory(
      category,
      categoryItem: categoryItem,
      transactions: transactions,
    )) {
      return false;
    }
    final lower = category.trim().toLowerCase();
    // Essential staples shouldn't receive blunt "trim 15%" cut prompts unless clearly wants
    if (lower.contains('grocer') ||
        lower.contains('supermarket') ||
        lower.contains('commute') ||
        lower.contains('transport') ||
        RegExp(r'\bfuel\b').hasMatch(lower)) {
      return false;
    }
    return _textMatchesDiscretionary(lower);
  }

  /// Selects the top discretionary spending category safe for savings-trim advice,
  /// returning null if all significant expenses are essential/sensitive/ambiguous.
  static MapEntry<String, double>? findTopTrimCandidate(
    Map<String, double> categoryExpenses, {
    Iterable<Transaction> transactions = const [],
    List<CategoryItem> customCategories = const [],
  }) {
    final sorted = categoryExpenses.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final entry in sorted) {
      if (entry.value <= 0) continue;
      final item = _findCategoryItem(entry.key, customCategories);
      if (isDiscretionaryTrimCandidate(
        entry.key,
        categoryItem: item,
        transactions: transactions,
      )) {
        return entry;
      }
    }
    return null;
  }

  static CategoryItem? _findCategoryItem(
    String name,
    List<CategoryItem> categories,
  ) {
    final norm = _normalize(name);
    for (final c in categories) {
      if (_normalize(c.name) == norm) return c;
    }
    return null;
  }

  static String _normalize(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
