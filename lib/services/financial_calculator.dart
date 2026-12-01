import 'dart:math' as math;
import '../models/transaction.dart';

/// Canonical financial classification of a transaction for analytics, budgeting,
/// Home totals, Roast calculations, and Spentee AI responses.
enum FinancialTxKind {
  deleted,
  transfer,
  lent,
  borrowed,
  repaymentReceived,
  repaymentMade,
  refund,
  income,
  expense,
}

/// Baseline comparison result between a current period and its immediately
/// preceding baseline period (day, week, month, or year).
class PeriodComparison {
  final double current;
  final double previous;
  final double delta;
  final int? roundedPercent;
  final double? exactPercent;

  const PeriodComparison({
    required this.current,
    required this.previous,
    required this.delta,
    required this.roundedPercent,
    required this.exactPercent,
  });

  bool get hasZeroBaseline => previous <= 0.0;
  bool get isBothZero => previous <= 0.0 && current <= 0.0;
  bool get isNewActivity => previous <= 0.0 && current > 0.0;
  bool get isFullDrop => previous > 0.0 && current <= 0.0;
}

/// Verified, reconciled financial totals for an arbitrary date range.
class FinancialCalculationResult {
  final DateTime? startDate;
  final DateTime? endDate;
  final double grossExpense;
  final double totalRefunds;
  final double totalExpense;
  final double totalIncome;
  final double netSavings;
  final double totalTransfers;
  final double totalInvestments;
  final double totalMoneyLent;
  final double totalMoneyBorrowed;
  final double totalRepaymentsReceived;
  final double totalRepaymentsMade;

  /// Net category expense totals (reconciled so their sum equals [totalExpense]
  /// when gross expenses exceed refunds, or 0 otherwise).
  final Map<String, double> categoryExpenses;

  /// Canonical display names keyed by normalized category key.
  final Map<String, String> categoryDisplayNames;

  /// First active expense transaction per normalized category key (for icon/color fallback).
  final Map<String, Transaction> categorySampleTxs;

  /// Gross category expense totals before refund deduction (used for budget tracking).
  final Map<String, double> grossCategoryExpenses;

  /// Earned income totals by display category.
  final Map<String, double> categoryIncome;

  final String topCategory;
  final double topCategoryAmount;
  final int activeTransactionCount;
  final int validExpenseCount;

  const FinancialCalculationResult({
    this.startDate,
    this.endDate,
    required this.grossExpense,
    required this.totalRefunds,
    required this.totalExpense,
    required this.totalIncome,
    required this.netSavings,
    required this.totalTransfers,
    required this.totalInvestments,
    required this.totalMoneyLent,
    required this.totalMoneyBorrowed,
    required this.totalRepaymentsReceived,
    required this.totalRepaymentsMade,
    required this.categoryExpenses,
    required this.categoryDisplayNames,
    required this.categorySampleTxs,
    required this.grossCategoryExpenses,
    required this.categoryIncome,
    required this.topCategory,
    required this.topCategoryAmount,
    required this.activeTransactionCount,
    required this.validExpenseCount,
  });
}

/// Shared, deterministic financial calculation layer across Spentee.
///
/// Centralizes active/deleted filtering, transaction type classification,
/// period-scoped refund netting, category reconciliation, largest-remainder
/// percentage rounding, and zero-baseline period comparisons so Home, Insights,
/// Analytics, Roast, and Spentee AI never disagree.
class FinancialCalculator {
  FinancialCalculator._();

  static const Set<String> _legacyTransferCategories = {
    'bank transfer',
    'transfer',
    'internal transfer',
    'wallet transfer',
    'own account transfer',
    'savings vault',
    'vault',
  };

  static const Set<String> _legacyLentCategories = {
    'money lent',
    'lent',
    'loan given',
    'loans',
  };

  static const Set<String> _legacyBorrowedCategories = {
    'money borrowed',
    'borrowed',
    'loan taken',
  };

  static const Set<String> _legacyRepaymentCategories = {
    'repayment',
    'repayment received',
    'repayment made',
  };

  static final RegExp _refundPattern = RegExp(
    r'\b(refund|refunds|refunded|reimbursement|reimbursements|reimburse|reimbursed|cashback)\b',
  );

  static final RegExp _repaymentPattern = RegExp(
    r'\b(repaid|repayment|returned money)\b',
  );

  static final RegExp _lentPattern = RegExp(
    r'\b(lent|loan given)\b',
  );

  static final RegExp _borrowedPattern = RegExp(
    r'\b(borrowed|loan taken)\b',
  );

  static bool _hasRefundKeyword(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('non-refund') || lower.contains('nonrefund')) {
      return false;
    }
    return _refundPattern.hasMatch(lower);
  }

  /// Classifies [tx] deterministically without mutating legacy records and
  /// without misclassifying ordinary expenses whose titles contain words like
  /// "transfer" or "lend".
  static FinancialTxKind classify(Transaction tx) {
    if (tx.isDeleted) return FinancialTxKind.deleted;

    // 1. Explicit first-class ledger types always win.
    switch (tx.type) {
      case TransactionType.transfer:
        return FinancialTxKind.transfer;
      case TransactionType.lent:
        return FinancialTxKind.lent;
      case TransactionType.borrowed:
        return FinancialTxKind.borrowed;
      case TransactionType.repaymentReceived:
        return FinancialTxKind.repaymentReceived;
      case TransactionType.repaymentMade:
        return FinancialTxKind.repaymentMade;
      case TransactionType.income:
      case TransactionType.expense:
        break;
    }

    final cat = tx.category.trim().toLowerCase();
    final title = tx.title.toLowerCase().trim();
    final note = tx.note.toLowerCase().trim();

    // 2. Legacy repayments stored under debt/transfer categories.
    if (_legacyRepaymentCategories.contains(cat) ||
        ((_legacyTransferCategories.contains(cat) ||
                cat == 'sent to friend' ||
                _legacyLentCategories.contains(cat) ||
                _legacyBorrowedCategories.contains(cat)) &&
            (_repaymentPattern.hasMatch(title) ||
                _repaymentPattern.hasMatch(note)))) {
      return tx.type == TransactionType.income
          ? FinancialTxKind.repaymentReceived
          : FinancialTxKind.repaymentMade;
    }

    // 3. Refunds & reimbursements (credit inflows offsetting spending, or explicit 'Refund' category).
    if (tx.type == TransactionType.income &&
        (cat == 'refund' ||
            cat == 'cashback' ||
            cat == 'reimbursement' ||
            _hasRefundKeyword(title) ||
            _hasRefundKeyword(note))) {
      return FinancialTxKind.refund;
    }

    // 4. Legacy debt inflows/outflows (never triggered solely by ordinary expense titles).
    if (tx.type == TransactionType.expense) {
      if (_legacyLentCategories.contains(cat) ||
          (cat == 'sent to friend' &&
              (_lentPattern.hasMatch(title) || _lentPattern.hasMatch(note)))) {
        return FinancialTxKind.lent;
      }
      if (_legacyTransferCategories.contains(cat) || cat == 'sent to friend') {
        return FinancialTxKind.transfer;
      }
      return FinancialTxKind.expense;
    }

    // Remaining case: tx.type == TransactionType.income
    if (_legacyBorrowedCategories.contains(cat) ||
        (cat == 'loans' &&
            (_borrowedPattern.hasMatch(title) ||
                _borrowedPattern.hasMatch(note)))) {
      return FinancialTxKind.borrowed;
    }
    if (_legacyTransferCategories.contains(cat) || cat == 'sent to friend') {
      return FinancialTxKind.transfer;
    }
    return FinancialTxKind.income;
  }

  static bool isTransfer(Transaction tx) =>
      classify(tx) == FinancialTxKind.transfer;

  static bool isRefund(Transaction tx) =>
      classify(tx) == FinancialTxKind.refund;

  static bool isMoneyLent(Transaction tx) =>
      classify(tx) == FinancialTxKind.lent;

  static bool isMoneyBorrowed(Transaction tx) =>
      classify(tx) == FinancialTxKind.borrowed;

  static bool isRepayment(Transaction tx) {
    final kind = classify(tx);
    return kind == FinancialTxKind.repaymentReceived ||
        kind == FinancialTxKind.repaymentMade;
  }

  static bool isConsumptionExpense(Transaction tx) =>
      classify(tx) == FinancialTxKind.expense;

  static bool isEarnedIncome(Transaction tx) =>
      classify(tx) == FinancialTxKind.income;

  /// Computes reconciled metrics over [transactions], optionally bounded to
  /// `[startDate, endDate]` inclusive.
  static FinancialCalculationResult compute({
    required List<Transaction> transactions,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    double grossExpense = 0.0;
    double totalRefunds = 0.0;
    double totalIncome = 0.0;
    double totalTransfers = 0.0;
    double totalInvestments = 0.0;
    double totalMoneyLent = 0.0;
    double totalMoneyBorrowed = 0.0;
    double totalRepaymentsReceived = 0.0;
    double totalRepaymentsMade = 0.0;

    final Map<String, double> grossCatMap = {};
    final Map<String, double> netByNormCat = {};
    final Map<String, String> catDisplayNames = {};
    final Map<String, Transaction> catSamples = {};
    final Map<String, double> refundsByNormCat = {};
    final Map<String, double> incomeByNormCat = {};
    final Map<String, String> incomeDisplayNames = {};

    int activeCount = 0;
    int validExpenseCount = 0;

    for (final tx in transactions) {
      if (tx.isDeleted) continue;
      if (startDate != null && tx.date.isBefore(startDate)) continue;
      if (endDate != null && tx.date.isAfter(endDate)) continue;

      activeCount++;
      final kind = classify(tx);

      switch (kind) {
        case FinancialTxKind.deleted:
          break;
        case FinancialTxKind.refund:
          totalRefunds += tx.amount;
          final rawCat =
              tx.category.trim().isEmpty ? 'Refund' : tx.category.trim();
          final normCat = rawCat.trim().toLowerCase();
          refundsByNormCat[normCat] =
              (refundsByNormCat[normCat] ?? 0.0) + tx.amount;
          break;
        case FinancialTxKind.transfer:
          totalTransfers += tx.amount;
          if (tx.isInvestment) {
            totalInvestments += tx.amount;
          }
          break;
        case FinancialTxKind.lent:
          totalMoneyLent += tx.amount;
          break;
        case FinancialTxKind.borrowed:
          totalMoneyBorrowed += tx.amount;
          break;
        case FinancialTxKind.repaymentReceived:
          totalRepaymentsReceived += tx.amount;
          break;
        case FinancialTxKind.repaymentMade:
          totalRepaymentsMade += tx.amount;
          break;
        case FinancialTxKind.income:
          totalIncome += tx.amount;
          final rawIncCat =
              tx.category.trim().isEmpty ? 'Other Income' : tx.category.trim();
          final normIncCat = rawIncCat.trim().toLowerCase();
          incomeByNormCat[normIncCat] =
              (incomeByNormCat[normIncCat] ?? 0.0) + tx.amount;
          incomeDisplayNames.putIfAbsent(normIncCat, () => rawIncCat);
          break;
        case FinancialTxKind.expense:
          validExpenseCount++;
          grossExpense += tx.amount;
          final rawCat =
              tx.category.trim().isEmpty ? 'General' : tx.category.trim();
          final normCat = rawCat.trim().toLowerCase();
          grossCatMap[rawCat] = (grossCatMap[rawCat] ?? 0.0) + tx.amount;
          netByNormCat[normCat] = (netByNormCat[normCat] ?? 0.0) + tx.amount;
          catDisplayNames.putIfAbsent(normCat, () => rawCat);
          catSamples.putIfAbsent(normCat, () => tx);
          break;
      }
    }

    final netExpense = math.max(0.0, grossExpense - totalRefunds);

    // Reconcile category breakdown with netExpense:
    // 1. Offset refunds against matching category first (e.g., Shopping refund -> Shopping spend).
    // 2. Proportionally distribute any remaining unallocated refunds across positive categories
    //    so sum(categoryExpenses) == netExpense exactly.
    if (netExpense <= 0.000001) {
      netByNormCat.clear();
    } else if (totalRefunds > 0.0) {
      double unallocatedRefund = 0.0;
      refundsByNormCat.forEach((normCat, refundAmt) {
        final existing = netByNormCat[normCat] ?? 0.0;
        if (existing > 0.0) {
          final deducted = math.min(existing, refundAmt);
          netByNormCat[normCat] = existing - deducted;
          unallocatedRefund += (refundAmt - deducted);
        } else {
          unallocatedRefund += refundAmt;
        }
      });

      if (unallocatedRefund > 0.000001) {
        final currentSum =
            netByNormCat.values.fold<double>(0.0, (s, v) => s + v);
        if (currentSum > 0.000001) {
          final targetSum = math.max(0.0, currentSum - unallocatedRefund);
          final factor = targetSum / currentSum;
          for (final key in netByNormCat.keys.toList()) {
            netByNormCat[key] = (netByNormCat[key] ?? 0.0) * factor;
          }
        }
      }
      netByNormCat.removeWhere((_, v) => v <= 0.000001);
    }

    final Map<String, double> categoryExpenses = {};
    netByNormCat.forEach((normKey, amt) {
      final display = catDisplayNames[normKey] ?? normKey;
      categoryExpenses[display] = amt;
    });

    final Map<String, double> categoryIncome = {};
    incomeByNormCat.forEach((normKey, amt) {
      final display = incomeDisplayNames[normKey] ?? normKey;
      categoryIncome[display] = amt;
    });

    String topCat = 'None';
    double topAmt = 0.0;
    categoryExpenses.forEach((cat, amt) {
      if (amt > topAmt) {
        topAmt = amt;
        topCat = cat;
      }
    });

    return FinancialCalculationResult(
      startDate: startDate,
      endDate: endDate,
      grossExpense: grossExpense,
      totalRefunds: totalRefunds,
      totalExpense: netExpense,
      totalIncome: totalIncome,
      netSavings: totalIncome - netExpense,
      totalTransfers: totalTransfers,
      totalInvestments: totalInvestments,
      totalMoneyLent: totalMoneyLent,
      totalMoneyBorrowed: totalMoneyBorrowed,
      totalRepaymentsReceived: totalRepaymentsReceived,
      totalRepaymentsMade: totalRepaymentsMade,
      categoryExpenses: categoryExpenses,
      categoryDisplayNames: catDisplayNames,
      categorySampleTxs: catSamples,
      grossCategoryExpenses: grossCatMap,
      categoryIncome: categoryIncome,
      topCategory: topCat,
      topCategoryAmount: topAmt,
      activeTransactionCount: activeCount,
      validExpenseCount: validExpenseCount,
    );
  }

  /// Convenience calculator for a specific local calendar day.
  static FinancialCalculationResult forDay(
    List<Transaction> transactions,
    DateTime day,
  ) {
    final start = DateTime(day.year, day.month, day.day, 0, 0, 0);
    final end = DateTime(day.year, day.month, day.day, 23, 59, 59, 999);
    return compute(transactions: transactions, startDate: start, endDate: end);
  }

  /// Convenience calculator for a specific calendar month.
  static FinancialCalculationResult forMonth(
    List<Transaction> transactions,
    int year,
    int month,
  ) {
    final start = DateTime(year, month, 1, 0, 0, 0);
    final end = DateTime(year, month + 1, 0, 23, 59, 59, 999);
    return compute(transactions: transactions, startDate: start, endDate: end);
  }

  /// Convenience calculator for a specific calendar year.
  static FinancialCalculationResult forYear(
    List<Transaction> transactions,
    int year,
  ) {
    final start = DateTime(year, 1, 1, 0, 0, 0);
    final end = DateTime(year, 12, 31, 23, 59, 59, 999);
    return compute(transactions: transactions, startDate: start, endDate: end);
  }

  /// Computes largest-remainder integer percentages for [amounts] so the
  /// returned percentages always sum strictly to 100 when total > 0.
  static List<int> allocateWholePercentages(List<double> amounts) {
    if (amounts.isEmpty) return const [];
    final total = amounts.fold<double>(0.0, (sum, v) => sum + math.max(0.0, v));
    if (total <= 0.0) {
      return List<int>.filled(amounts.length, 0);
    }

    final floors = List<int>.filled(amounts.length, 0);
    final remainders = <int, double>{};
    int floorSum = 0;

    for (int i = 0; i < amounts.length; i++) {
      final safeAmt = math.max(0.0, amounts[i]);
      final exact = (safeAmt / total) * 100.0;
      final fl = exact.floor();
      floors[i] = fl;
      floorSum += fl;
      remainders[i] = exact - fl;
    }

    int remaining = 100 - floorSum;
    if (remaining > 0) {
      final indices = List<int>.generate(amounts.length, (i) => i)
        ..sort((a, b) {
          final remCmp = remainders[b]!.compareTo(remainders[a]!);
          if (remCmp != 0) return remCmp;
          final amtCmp = amounts[b].compareTo(amounts[a]);
          if (amtCmp != 0) return amtCmp;
          return a.compareTo(b);
        });
      for (int k = 0; k < remaining && k < indices.length; k++) {
        floors[indices[k]]++;
      }
    }
    return floors;
  }

  /// Safe period comparison that handles zero baselines accurately.
  static PeriodComparison comparePeriods({
    required double current,
    required double previous,
  }) {
    final safeCur = current < 0 ? 0.0 : current;
    final safePrev = previous < 0 ? 0.0 : previous;
    final delta = safeCur - safePrev;

    if (safePrev <= 0.0 && safeCur <= 0.0) {
      return const PeriodComparison(
        current: 0.0,
        previous: 0.0,
        delta: 0.0,
        roundedPercent: 0,
        exactPercent: 0.0,
      );
    }

    if (safePrev <= 0.0 && safeCur > 0.0) {
      return PeriodComparison(
        current: safeCur,
        previous: 0.0,
        delta: delta,
        roundedPercent: null,
        exactPercent: null,
      );
    }

    if (safePrev > 0.0 && safeCur <= 0.0) {
      return PeriodComparison(
        current: 0.0,
        previous: safePrev,
        delta: -safePrev,
        roundedPercent: -100,
        exactPercent: -100.0,
      );
    }

    final exact = (delta / safePrev) * 100.0;
    return PeriodComparison(
      current: safeCur,
      previous: safePrev,
      delta: delta,
      roundedPercent: exact.round(),
      exactPercent: exact,
    );
  }

  /// Formats a human-readable comparison string that never prints `+0%` or
  /// `N/A%` when the baseline period had ₹0 activity while current activity > 0.
  static String formatPeriodTrendText({
    required PeriodComparison comparison,
    required String baselineLabel,
    required String zeroBothText,
    required String newActivityText,
    String prefix = 'from',
  }) {
    if (comparison.isBothZero) {
      return zeroBothText;
    }
    if (comparison.isNewActivity) {
      return newActivityText;
    }
    final pct = comparison.roundedPercent ?? 0;
    final sign = pct > 0 ? '+' : '';
    return '$sign$pct% $prefix $baselineLabel';
  }
}
