import 'dart:convert';
import 'transaction.dart';

/// Budget status outcome at month end or when reviewing a monthly cycle.
enum MonthlyBudgetOutcome {
  underBudget,
  exactBudget,
  overBudget,
}

/// A deterministic monthly budget summary comparing category limits against
/// actual expenses recorded strictly within that calendar month.
class MonthlyBudgetSummary {
  final int year;
  final int month;
  final double totalBudget;
  final double actualSpending;
  final double totalMonthExpenses;
  final double totalMonthIncome;
  final double difference;
  final int categoryCount;
  final bool isLastDayOfMonth;

  const MonthlyBudgetSummary({
    required this.year,
    required this.month,
    required this.totalBudget,
    required this.actualSpending,
    required this.totalMonthExpenses,
    required this.totalMonthIncome,
    required this.difference,
    required this.categoryCount,
    required this.isLastDayOfMonth,
  });

  bool get hasBudgets => categoryCount > 0 && totalBudget > 0;

  double get unbudgetedExpenses {
    final extra = totalMonthExpenses - actualSpending;
    return extra > 0.005 ? extra : 0.0;
  }

  MonthlyBudgetOutcome get outcome {
    if (difference > 0.005) return MonthlyBudgetOutcome.underBudget;
    if (difference < -0.005) return MonthlyBudgetOutcome.overBudget;
    return MonthlyBudgetOutcome.exactBudget;
  }

  /// Positive amount saved under budget (`Total Budget - Actual Spending`),
  /// strictly positive only when spending is below the budget.
  double get budgetSavings =>
      outcome == MonthlyBudgetOutcome.underBudget ? difference : 0.0;

  /// Positive amount spent over budget, strictly positive only when exceeded.
  double get overspentAmount =>
      outcome == MonthlyBudgetOutcome.overBudget ? -difference : 0.0;

  /// Remaining budget allowance (clamped at 0).
  double get remainingBudget => difference > 0 ? difference : 0.0;

  /// Monthly net cash flow from earned income minus all expenses.
  double get monthNetCashFlow => totalMonthIncome - totalMonthExpenses;

  String statusMessage({bool isCurrentMonth = true}) {
    final periodPhrase =
        isCurrentMonth ? 'this month' : 'in ${Budget.monthYearLabel(year, month)}';
    switch (outcome) {
      case MonthlyBudgetOutcome.underBudget:
        return 'Great job! You stayed within your budget and saved ${Budget.formatRupees(budgetSavings)} $periodPhrase.';
      case MonthlyBudgetOutcome.overBudget:
        return 'You exceeded your budget by ${Budget.formatRupees(overspentAmount)} $periodPhrase.';
      case MonthlyBudgetOutcome.exactBudget:
        return 'You used your full budget of ${Budget.formatRupees(totalBudget)} $periodPhrase.';
    }
  }

  factory MonthlyBudgetSummary.compute({
    required int year,
    required int month,
    required List<Budget> budgets,
    required List<Transaction> transactions,
    DateTime? currentDate,
  }) {
    final effectiveNow = currentDate ?? DateTime.now();

    // Scope strictly to active budgets in (year, month), avoiding double-counting.
    final monthBudgetsMap = <String, Budget>{};
    for (final b in budgets) {
      if (!b.isDeleted && b.year == year && b.month == month) {
        final key = Budget.normalizeCategory(b.category);
        final existing = monthBudgetsMap[key];
        if (existing == null || b.updatedAt.isAfter(existing.updatedAt)) {
          monthBudgetsMap[key] = b;
        }
      }
    }

    double totalBudget = 0.0;
    double budgetedSpent = 0.0;
    for (final b in monthBudgetsMap.values) {
      totalBudget += b.limitAmount;
      budgetedSpent += b.calculateSpent(transactions);
    }

    double monthExpenses = 0.0;
    double monthIncome = 0.0;
    for (final tx in transactions) {
      if (tx.isDeleted) continue;
      if (tx.date.year == year && tx.date.month == month) {
        if (tx.type == TransactionType.expense) {
          monthExpenses += tx.amount;
        } else if (tx.type == TransactionType.income) {
          monthIncome += tx.amount;
        }
      }
    }

    final isEnd = effectiveNow.year == year &&
        effectiveNow.month == month &&
        Budget.isLastDayOfMonth(effectiveNow);

    return MonthlyBudgetSummary(
      year: year,
      month: month,
      totalBudget: totalBudget,
      actualSpending: budgetedSpent,
      totalMonthExpenses: monthExpenses,
      totalMonthIncome: monthIncome,
      difference: totalBudget - budgetedSpent,
      categoryCount: monthBudgetsMap.length,
      isLastDayOfMonth: isEnd,
    );
  }
}

/// A category-level budget model for tracking monthly and periodic spending goals.
class Budget {
  final String id;
  final String category;
  final double limitAmount;
  final String period; // 'Monthly'
  final int year;
  final int month;
  final DateTime updatedAt;
  final bool isDeleted;

  Budget({
    required this.id,
    required this.category,
    required this.limitAmount,
    this.period = 'Monthly',
    required this.year,
    required this.month,
    DateTime? updatedAt,
    this.isDeleted = false,
  }) : updatedAt = updatedAt ?? DateTime.now();

  static const List<String> _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static String normalizeCategory(String category) =>
      category.trim().toLowerCase();

  /// Returns the exact calendar day count for [year]/[month], handling leap years.
  static int daysInMonth(int year, int month) =>
      DateTime(year, month + 1, 0).day;

  /// Returns true when [date] falls on the last calendar day of its local month.
  static bool isLastDayOfMonth(DateTime date) =>
      date.day == daysInMonth(date.year, date.month);

  /// Canonical month key (e.g. "2026-11").
  static String monthKey(int year, int month) =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  /// Comparable integer index for chronological month ordering.
  static int monthOrdinal(int year, int month) => year * 12 + month;

  /// Human-readable month name (e.g. "November").
  static String monthName(int month) {
    if (month >= 1 && month <= 12) return _monthNames[month - 1];
    return 'Month';
  }

  /// Human-readable month & year heading (e.g. "November 2026").
  static String monthYearLabel(int year, int month) =>
      '${monthName(month)} $year';

  /// Deterministic cross-device ID for auto-initialized monthly budget records.
  static String deterministicCycleId(int year, int month, String category) {
    final encodedCat = base64Url
        .encode(utf8.encode(normalizeCategory(category)))
        .replaceAll('=', '');
    return 'b_cycle_${monthKey(year, month)}_$encodedCat';
  }

  /// Format amount using Indian rupee grouping (e.g. ₹6,000, ₹1,50,000).
  static String formatRupees(double amount) {
    final isNeg = amount < -0.005;
    final absVal = amount.abs();
    final hasDecimals = (absVal - absVal.truncateToDouble()) >= 0.01 &&
        (absVal.toStringAsFixed(2) != '${absVal.truncate()}.00');
    final intPart = hasDecimals ? absVal.truncate() : absVal.round();
    final str = intPart.toString();

    String formattedInt;
    if (str.length <= 3) {
      formattedInt = str;
    } else {
      final lastThree = str.substring(str.length - 3);
      final remaining = str.substring(0, str.length - 3);
      final buffer = StringBuffer();
      for (int i = 0; i < remaining.length; i++) {
        if (i > 0 && (remaining.length - i) % 2 == 0) {
          buffer.write(',');
        }
        buffer.write(remaining[i]);
      }
      buffer.write(',');
      buffer.write(lastThree);
      formattedInt = buffer.toString();
    }

    final decPart = hasDecimals ? '.${absVal.toStringAsFixed(2).split('.')[1]}' : '';
    return '${isNeg ? '-' : ''}₹$formattedInt$decPart';
  }

  /// Creates an independent copy of this category limit for [targetYear]/[targetMonth].
  Budget carryForwardTo(
    int targetYear,
    int targetMonth, {
    String? id,
    DateTime? updatedAt,
  }) {
    return Budget(
      id: id ?? deterministicCycleId(targetYear, targetMonth, category),
      category: category,
      limitAmount: limitAmount,
      period: period,
      year: targetYear,
      month: targetMonth,
      updatedAt: updatedAt ?? DateTime.now(),
      isDeleted: false,
    );
  }

  /// Calculate the spent amount in this budget category for the given month from saved transactions.
  double calculateSpent(List<Transaction> transactions) {
    double spent = 0.0;
    final targetCat = normalizeCategory(category);
    for (final tx in transactions) {
      if (!tx.isDeleted &&
          tx.type == TransactionType.expense &&
          normalizeCategory(tx.category) == targetCat &&
          tx.date.year == year &&
          tx.date.month == month) {
        spent += tx.amount;
      }
    }
    return spent;
  }

  /// Remaining budget amount.
  double calculateRemaining(List<Transaction> transactions) {
    final remaining = limitAmount - calculateSpent(transactions);
    return remaining < 0 ? 0.0 : remaining;
  }

  /// Percentage of budget used (0.0 to 1.0+).
  double calculateRatio(List<Transaction> transactions) {
    if (limitAmount <= 0) return 0.0;
    final ratio = calculateSpent(transactions) / limitAmount;
    return ratio > 1.0 ? 1.0 : ratio;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'category': category,
      'limitAmount': limitAmount,
      'period': period,
      'year': year,
      'month': month,
      'updatedAt': updatedAt.toIso8601String(),
      'isDeleted': isDeleted,
    };
  }

  factory Budget.fromJson(Map<String, dynamic> json) {
    return Budget(
      id: json['id'] as String? ?? 'b_${DateTime.now().millisecondsSinceEpoch}',
      category: json['category'] as String? ?? 'General',
      limitAmount: (json['limitAmount'] as num?)?.toDouble() ?? 0.0,
      period: json['period'] as String? ?? 'Monthly',
      year: json['year'] as int? ?? DateTime.now().year,
      month: json['month'] as int? ?? DateTime.now().month,
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'] as String) ?? DateTime.now()
          : DateTime.now(),
      isDeleted: json['isDeleted'] as bool? ?? false,
    );
  }

  Budget copyWith({
    String? id,
    String? category,
    double? limitAmount,
    String? period,
    int? year,
    int? month,
    DateTime? updatedAt,
    bool? isDeleted,
  }) {
    return Budget(
      id: id ?? this.id,
      category: category ?? this.category,
      limitAmount: limitAmount ?? this.limitAmount,
      period: period ?? this.period,
      year: year ?? this.year,
      month: month ?? this.month,
      updatedAt: updatedAt ?? this.updatedAt,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }
}
