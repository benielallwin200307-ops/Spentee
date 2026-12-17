import 'package:flutter/material.dart';
import '../models/budget.dart';
import '../theme/app_theme.dart';

/// Displays the month-end (or historical month) budget savings summary.
///
/// Explicitly distinguishes budget savings (`Total Budget - Actual Spending`)
/// from actual bank-account savings / available balance.
class MonthlyBudgetSummaryCard extends StatelessWidget {
  final MonthlyBudgetSummary summary;
  final double availableBalance;
  final bool isCurrentMonth;
  final VoidCallback? onTap;

  const MonthlyBudgetSummaryCard({
    super.key,
    required this.summary,
    required this.availableBalance,
    this.isCurrentMonth = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final outcome = summary.outcome;
    final Color accentColor;
    final List<Color> gradientColors;
    final IconData iconData;
    final String statusMetricLabel;
    final String statusMetricValue;

    switch (outcome) {
      case MonthlyBudgetOutcome.underBudget:
        accentColor = AppTheme.primaryMint;
        gradientColors = const [Color(0xFF0A2721), Color(0xFF061614)];
        iconData = Icons.savings_rounded;
        statusMetricLabel = 'Amount saved under budget';
        statusMetricValue = Budget.formatRupees(summary.budgetSavings);
        break;
      case MonthlyBudgetOutcome.overBudget:
        accentColor = AppTheme.accentPink;
        gradientColors = const [Color(0xFF2B101D), Color(0xFF14090F)];
        iconData = Icons.warning_amber_rounded;
        statusMetricLabel = 'Amount overspent';
        statusMetricValue = Budget.formatRupees(summary.overspentAmount);
        break;
      case MonthlyBudgetOutcome.exactBudget:
        accentColor = AppTheme.accentCyan;
        gradientColors = const [Color(0xFF0A232D), Color(0xFF06151C)];
        iconData = Icons.check_circle_outline_rounded;
        statusMetricLabel = 'Remaining budget';
        statusMetricValue = '${Budget.formatRupees(0)} (100% used)';
        break;
    }

    final monthLabel = Budget.monthYearLabel(summary.year, summary.month);

    final content = Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: accentColor.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(iconData, color: accentColor, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Month-End Budget Summary',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      monthLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: accentColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                const Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: AppTheme.textGrey,
                  size: 13,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            summary.statusMessage(isCurrentMonth: isCurrentMonth),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.95),
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF051116).withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF142E38), width: 1),
            ),
            child: Column(
              children: [
                _SummaryMetricRow(
                  label: 'Monthly budget',
                  value: Budget.formatRupees(summary.totalBudget),
                ),
                const SizedBox(height: 6),
                _SummaryMetricRow(
                  label: 'Actual spending',
                  value: Budget.formatRupees(summary.actualSpending),
                ),
                const SizedBox(height: 6),
                _SummaryMetricRow(
                  label: statusMetricLabel,
                  value: statusMetricValue,
                  valueColor: accentColor,
                  isBold: true,
                ),
                if (summary.unbudgetedExpenses > 0) ...[
                  const SizedBox(height: 6),
                  _SummaryMetricRow(
                    label: 'Other unbudgeted expenses',
                    value: Budget.formatRupees(summary.unbudgetedExpenses),
                    valueColor: AppTheme.textGrey,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.account_balance_outlined,
                color: AppTheme.textGrey,
                size: 14,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Budget savings track unspent category limits, separate from your bank-account savings (Available balance: ${Budget.formatRupees(availableBalance)}).',
                  style: const TextStyle(
                    color: AppTheme.textGrey,
                    fontSize: 11,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    if (onTap != null) {
      return GestureDetector(
        onTap: onTap,
        child: content,
      );
    }
    return content;
  }
}

class _SummaryMetricRow extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;
  final bool isBold;

  const _SummaryMetricRow({
    required this.label,
    required this.value,
    this.valueColor = Colors.white,
    this.isBold = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF93ACB6),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: isBold ? 13 : 12.5,
            fontWeight: isBold ? FontWeight.w800 : FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
