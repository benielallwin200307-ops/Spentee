import '../models/budget.dart';
import '../models/savings_goal.dart';
import '../models/transaction.dart';
import 'financial_calculator.dart';
import 'roast_engine.dart';
import 'roast_library.dart';
import 'sensitive_spending_classifier.dart';
import '../utils/app_currency.dart';

/// Privacy-safe category breakdown entry for weekly summary notifications.
class WeeklyCategorySpend {
  final String category;
  final double amount;
  final bool isSensitiveMasked;

  const WeeklyCategorySpend({
    required this.category,
    required this.amount,
    this.isSensitiveMasked = false,
  });
}

/// Verified weekly spending summary for Sunday 11:00 AM reporting.
///
/// Reporting period: Monday 00:00:00 of the current week through Sunday 11:00:00 AM
/// local time, strictly excluding transactions after the 11:00 AM cutoff as well
/// as income, transfers, investments, debt movements, and deleted entries.
class WeeklySpendingSummaryReport {
  final DateTime periodStart;
  final DateTime periodEnd;
  final double totalExpense;
  final List<WeeklyCategorySpend> topCategories;
  final int eligibleExpenseCount;
  final bool hasAnyAccountActivity;

  const WeeklySpendingSummaryReport({
    required this.periodStart,
    required this.periodEnd,
    required this.totalExpense,
    required this.topCategories,
    required this.eligibleExpenseCount,
    required this.hasAnyAccountActivity,
  });

  bool get hasSpending => totalExpense > 0.005;

  String get title => '📊 Your Weekly Spending Summary';

  /// Builds a concise, truthful, lock-screen-safe notification body identifying
  /// the Mon–Sun 11 AM reporting period and selected currency formatted totals.
  String buildBody({String language = 'English', AppCurrency? currency}) {
    final canon = RoastLibrary.normalizeLanguage(language);
    final activeCurrency = currency ?? AppCurrencies.activeCurrency;
    if (!hasSpending) {
      final zeroStr = Budget.formatRupees(0, currency: activeCurrency);
      return switch (canon) {
        'Tamil' =>
          'Mon–Sun 11 AM varaikum eligible selavu $zeroStr. Unga cash flow paaka Spentee open pannunga.',
        'Hindi' =>
          'Mon–Sun 11 AM tak koi eligible kharch nahi ($zeroStr). Apna cash flow Spentee mein dekhein.',
        'Telugu' =>
          'Mon–Sun 11 AM varaku eligible kharchu $zeroStr. Mee cash flow kosam Spentee chudandi.',
        'Malayalam' =>
          'Mon–Sun 11 AM vare eligible chelavu $zeroStr. Cash flow kaanaan Spentee thurakku.',
        'Kannada' =>
          'Mon–Sun 11 AM varege eligible kharchu $zeroStr. Cash flow nodalu Spentee open madi.',
        _ =>
          'No eligible expenses recorded from Mon to Sun 11 AM ($zeroStr spent). Open Spentee to review your cash flow.',
      };
    }

    final totalStr = Budget.formatRupees(totalExpense, currency: activeCurrency);
    if (topCategories.isEmpty) {
      return 'You spent $totalStr this week (Mon–Sun 11 AM). See where your money went!';
    }

    final parts = topCategories
        .take(3)
        .map(
          (c) =>
              '${c.category} ${Budget.formatRupees(c.amount, currency: activeCurrency)}',
        )
        .toList();

    final String breakdown;
    if (parts.length == 1) {
      breakdown = '${parts[0]} led your spending';
    } else if (parts.length == 2) {
      breakdown = '${parts[0]} and ${parts[1]} led your spending';
    } else {
      breakdown = '${parts[0]}, ${parts[1]}, and ${parts[2]}';
    }

    return switch (canon) {
      'Tamil' =>
        'Indha vaaram (Mon–Sun 11 AM) $totalStr selavu: $breakdown. Spentee-la full details paarunga!',
      'Hindi' =>
        'Is hafte (Mon–Sun 11 AM) aapne $totalStr kharch kiye: $breakdown. Poori detail dekhein!',
      'Telugu' =>
        'Ee vaaram (Mon–Sun 11 AM) $totalStr kharchu: $breakdown. Spentee lo details chudandi!',
      'Malayalam' =>
        'Ee aazhcha (Mon–Sun 11 AM) $totalStr chelavu: $breakdown. Spentee-il details kaanu!',
      'Kannada' =>
        'Ee vaara (Mon–Sun 11 AM) $totalStr kharchu: $breakdown. Spentee nalli details nodi!',
      _ => parts.length >= 3
          ? 'You spent $totalStr this week (Mon–Sun 11 AM). Top categories: $breakdown. See where your money went!'
          : 'You spent $totalStr this week (Mon–Sun 11 AM): $breakdown. See where your money went!',
    };
  }
}

/// Shared behavioral insights snapshot derived strictly from verified calculations.
class FinancialPatternSnapshot {
  final DateTime referenceDate;
  final RoastCalculationData calc;
  final bool hasValidTransactionContext;
  final int foodTxCountWeek;
  final int shoppingTxCountWeek;
  final int entertainmentTxCountWeek;
  final int subscriptionTxCountMonth;
  final double weekendExpense;
  final double weekdayExpense;
  final int weekendTxCount;
  final bool isWeekendSplurge;
  final bool isSpendingIncreasing;
  final double spendingIncreasePercent;
  final double spendingIncreaseAmount;
  final bool isSpendingDecreasing;
  final List<String> repeatedOverspentCategories;
  final bool hasImpulseDiscretionary;
  final bool hasFrequentDiscretionary;
  final bool isRecoveringFromOverspending;
  final bool hasConsistentTracking;

  const FinancialPatternSnapshot({
    required this.referenceDate,
    required this.calc,
    required this.hasValidTransactionContext,
    required this.foodTxCountWeek,
    required this.shoppingTxCountWeek,
    required this.entertainmentTxCountWeek,
    required this.subscriptionTxCountMonth,
    required this.weekendExpense,
    required this.weekdayExpense,
    required this.weekendTxCount,
    required this.isWeekendSplurge,
    required this.isSpendingIncreasing,
    required this.spendingIncreasePercent,
    required this.spendingIncreaseAmount,
    required this.isSpendingDecreasing,
    required this.repeatedOverspentCategories,
    required this.hasImpulseDiscretionary,
    required this.hasFrequentDiscretionary,
    required this.isRecoveringFromOverspending,
    required this.hasConsistentTracking,
  });
}

/// Shared Financial Insights Engine powering Weekly Summary, AI Roast, and
/// Spending Motivation notifications without duplicating financial calculations.
class NotificationInsightsEngine {
  NotificationInsightsEngine._();

  /// Computes the [WeeklySpendingSummaryReport] for the Sunday at [sundayCutoff]
  /// (`Monday 00:00:00` through `Sunday 11:00:00` local time).
  static WeeklySpendingSummaryReport computeWeeklySummary({
    required List<Transaction> transactions,
    required DateTime sundayCutoff,
  }) {
    final normalizedCutoff = DateTime(
      sundayCutoff.year,
      sundayCutoff.month,
      sundayCutoff.day,
      11,
      0,
      0,
    );
    // Walk back to Monday of the same week (`weekday`: Mon=1 .. Sun=7).
    final daysSinceMonday = normalizedCutoff.weekday - DateTime.monday;
    final mondayDate = normalizedCutoff.subtract(Duration(days: daysSinceMonday));
    final periodStart = DateTime(
      mondayDate.year,
      mondayDate.month,
      mondayDate.day,
      0,
      0,
      0,
    );

    final weeklyCalc = FinancialCalculator.compute(
      transactions: transactions,
      startDate: periodStart,
      endDate: normalizedCutoff,
    );
    final allCalc = FinancialCalculator.compute(transactions: transactions);

    // Roll sensitive category names into a privacy-safe 'Essentials' group
    // so lock-screen previews do not expose medical/loan/rent specifics.
    final Map<String, double> displaySums = {};
    final Map<String, bool> maskedFlags = {};

    weeklyCalc.categoryExpenses.forEach((cat, amount) {
      if (amount <= 0.005) return;
      final isSensitive = SensitiveSpendingClassifier.isSensitiveCategory(
        cat,
        transactions: transactions,
      );
      final label = isSensitive ? 'Essentials' : cat;
      displaySums[label] = (displaySums[label] ?? 0.0) + amount;
      if (isSensitive) {
        maskedFlags[label] = true;
      }
    });

    final sortedEntries = displaySums.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final topCategories = sortedEntries
        .take(3)
        .map(
          (e) => WeeklyCategorySpend(
            category: e.key,
            amount: e.value,
            isSensitiveMasked: maskedFlags[e.key] ?? false,
          ),
        )
        .toList();

    return WeeklySpendingSummaryReport(
      periodStart: periodStart,
      periodEnd: normalizedCutoff,
      totalExpense: weeklyCalc.totalExpense,
      topCategories: topCategories,
      eligibleExpenseCount: weeklyCalc.validExpenseCount,
      hasAnyAccountActivity: allCalc.activeTransactionCount > 0,
    );
  }

  /// Computes a unified [FinancialPatternSnapshot] reusing [RoastCalculationData]
  /// and [FinancialCalculator] rules.
  static FinancialPatternSnapshot analyzePatterns({
    required List<Transaction> transactions,
    List<Budget> budgets = const [],
    List<SavingsGoal> savingsGoals = const [],
    DateTime? referenceDate,
  }) {
    final now = referenceDate ?? DateTime.now();
    final calc = RoastCalculationData.compute(
      transactions: transactions,
      budgets: budgets,
      savingsGoals: savingsGoals,
      referenceDate: now,
    );
    final hasContext =
        calc.activeTransactionCount >= 3 && calc.validExpenseCount > 0;

    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStart = todayStart.subtract(const Duration(days: 6));
    final cutoffEnd = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);

    int foodWeek = 0;
    int shoppingWeek = 0;
    int entertainmentWeek = 0;
    int subsMonth = 0;
    double weekendSpend = 0.0;
    double weekdaySpend = 0.0;
    int weekendTxs = 0;
    final Set<String> activeDays = {};

    for (final tx in transactions) {
      if (!FinancialCalculator.isConsumptionExpense(tx)) continue;
      if (tx.date.isAfter(cutoffEnd)) continue;

      final dayKey =
          '${tx.date.year}-${tx.date.month}-${tx.date.day}';
      activeDays.add(dayKey);

      final isSensitive = SensitiveSpendingClassifier.isSensitiveCategory(
        tx.category,
        transactions: [tx],
      );
      if (isSensitive) continue;

      final cat = tx.category.toLowerCase();
      final inWeek = !tx.date.isBefore(weekStart);

      if (inWeek) {
        if (cat.contains('food') ||
            cat.contains('dining') ||
            cat.contains('restaurant') ||
            cat.contains('swiggy') ||
            cat.contains('zomato') ||
            cat.contains('cafe')) {
          foodWeek++;
        }
        if (cat.contains('shop') ||
            cat.contains('cloth') ||
            cat.contains('fashion') ||
            cat.contains('retail') ||
            cat.contains('amazon') ||
            cat.contains('flipkart') ||
            cat.contains('myntra') ||
            cat.contains('online')) {
          shoppingWeek++;
        }
        if (cat.contains('entert') ||
            cat.contains('movie') ||
            cat.contains('game') ||
            cat.contains('cinema') ||
            cat.contains('concert')) {
          entertainmentWeek++;
        }
        if (tx.date.weekday == DateTime.saturday ||
            tx.date.weekday == DateTime.sunday) {
          weekendSpend += tx.amount;
          weekendTxs++;
        } else {
          weekdaySpend += tx.amount;
        }
      }

      if (tx.date.year == now.year && tx.date.month == now.month) {
        if (cat.contains('subscript') ||
            cat.contains('stream') ||
            cat.contains('netflix') ||
            cat.contains('prime') ||
            cat.contains('hotstar') ||
            cat.contains('spotify')) {
          subsMonth++;
        }
      }
    }

    final totalWeekDiscretionary = weekendSpend + weekdaySpend;
    final isWeekendSplurge = weekendTxs >= 2 &&
        weekendSpend >= 500 &&
        totalWeekDiscretionary > 0 &&
        (weekendSpend / totalWeekDiscretionary) >= 0.55;

    final double incDiff = calc.thisWeekExpense - calc.prevWeekExpense;
    final bool isIncreasing = calc.prevWeekExpense >= 200 &&
        incDiff >= 300 &&
        (incDiff / calc.prevWeekExpense) >= 0.20;
    final double incPct = isIncreasing
        ? ((incDiff / calc.prevWeekExpense) * 100.0)
        : 0.0;

    final bool isDecreasing = calc.prevWeekExpense >= 200 &&
        calc.thisWeekExpense < calc.prevWeekExpense &&
        (calc.prevWeekExpense - calc.thisWeekExpense) >= 100;

    // Detect categories overrun in BOTH current month and previous month.
    final prevMonth = now.month == 1 ? 12 : now.month - 1;
    final prevYear = now.month == 1 ? now.year - 1 : now.year;
    final prevMonthCalc =
        FinancialCalculator.forMonth(transactions, prevYear, prevMonth);

    final repeatedOverrun = <String>[];
    for (final b in budgets) {
      if (b.isDeleted || b.year != now.year || b.month != now.month || b.limitAmount <= 0) {
        continue;
      }
      if (!SensitiveSpendingClassifier.isRoastSafeCategory(
        b.category,
        transactions: transactions,
      )) {
        continue;
      }
      final normCat = Budget.normalizeCategory(b.category);
      final currSpent = calc.categorySumsMonth.entries
          .where((e) => Budget.normalizeCategory(e.key) == normCat)
          .fold<double>(0.0, (sum, e) => sum + e.value);
      if (currSpent <= b.limitAmount) continue;

      final prevBudgetMatch = budgets.where((pb) =>
          !pb.isDeleted &&
          pb.year == prevYear &&
          pb.month == prevMonth &&
          pb.limitAmount > 0 &&
          Budget.normalizeCategory(pb.category) == normCat);
      if (prevBudgetMatch.isNotEmpty) {
        final prevSpent = prevMonthCalc.categoryExpenses.entries
            .where((e) => Budget.normalizeCategory(e.key) == normCat)
            .fold<double>(0.0, (sum, e) => sum + e.value);
        if (prevSpent > prevBudgetMatch.first.limitAmount) {
          repeatedOverrun.add(b.category);
        }
      }
    }

    // Only claim impulse spending when backed by significant non-sensitive purchase.
    final bool hasImpulse = calc.largestImpulseAmount >= 2500 &&
        calc.thisMonthExpense > 0 &&
        (calc.largestImpulseAmount / calc.thisMonthExpense >= 0.25 ||
            calc.largestImpulseAmount >= 5000);

    final bool hasFrequentDisc = calc.smallPurchasesCount >= 3 ||
        shoppingWeek >= 3 ||
        foodWeek >= 4 ||
        entertainmentWeek >= 3;

    // Recovering from overspending: previously overran budgets or spent more last week,
    // and now either reduced weekly spending or stayed within current budgets.
    final bool hadPrevOverrun = budgets.any((pb) {
      if (pb.isDeleted || pb.year != prevYear || pb.month != prevMonth || pb.limitAmount <= 0) {
        return false;
      }
      final normCat = Budget.normalizeCategory(pb.category);
      final prevSpent = prevMonthCalc.categoryExpenses.entries
          .where((e) => Budget.normalizeCategory(e.key) == normCat)
          .fold<double>(0.0, (sum, e) => sum + e.value);
      return prevSpent > pb.limitAmount;
    });
    final bool recovering = (hadPrevOverrun && calc.allBudgetsRespected) ||
        (isDecreasing && calc.thisWeekExpense > 0);

    return FinancialPatternSnapshot(
      referenceDate: now,
      calc: calc,
      hasValidTransactionContext: hasContext,
      foodTxCountWeek: foodWeek,
      shoppingTxCountWeek: shoppingWeek,
      entertainmentTxCountWeek: entertainmentWeek,
      subscriptionTxCountMonth: subsMonth,
      weekendExpense: weekendSpend,
      weekdayExpense: weekdaySpend,
      weekendTxCount: weekendTxs,
      isWeekendSplurge: isWeekendSplurge,
      isSpendingIncreasing: isIncreasing,
      spendingIncreasePercent: incPct,
      spendingIncreaseAmount: isIncreasing ? incDiff : 0.0,
      isSpendingDecreasing: isDecreasing,
      repeatedOverspentCategories: repeatedOverrun,
      hasImpulseDiscretionary: hasImpulse,
      hasFrequentDiscretionary: hasFrequentDisc,
      isRecoveringFromOverspending: recovering,
      hasConsistentTracking: activeDays.length >= 4,
    );
  }
}
