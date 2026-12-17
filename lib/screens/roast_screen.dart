import 'package:flutter/material.dart';
import '../config/app_config.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';
import '../state/app_state.dart';
import '../models/roast.dart';
import '../services/financial_calculator.dart';
import '../services/sensitive_spending_classifier.dart';

/// Screen 11 — Today's Roast & Insights Screen
class RoastScreen extends StatefulWidget {
  const RoastScreen({super.key});

  @override
  State<RoastScreen> createState() => _RoastScreenState();
}

class _RoastScreenState extends State<RoastScreen> {
  bool _showInsightDetails = false;

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final roast = appState.currentRoast;
    final now = appState.currentDateTime;

    // Scope RoastScreen insights & savings suggestions strictly to the active calendar month
    // using the shared FinancialCalculator rules (never lifetime totals claimed as monthly).
    final monthCalc = FinancialCalculator.forMonth(
      appState.transactions,
      now.year,
      now.month,
    );
    final expenseTxs = appState.transactions
        .where((t) =>
            FinancialCalculator.isConsumptionExpense(t) &&
            t.date.year == now.year &&
            t.date.month == now.month)
        .toList();
    final bool hasData = expenseTxs.length >= 3 && monthCalc.totalExpense > 0;

    final currency = appState.selectedCurrency;
    final sym = currency.symbol;
    final sep = currency.defaultSpaceAfterSymbol ? ' ' : '';

    String insightText;
    String weekendLabel = 'Fri - Sun Average';
    String weekendVal = '$sym${sep}0 / day';
    String weekdayLabel = 'Mon - Thu Average';
    String weekdayVal = '$sym${sep}0 / day';

    final topDiscretionary = SensitiveSpendingClassifier.findTopTrimCandidate(
      monthCalc.categoryExpenses,
      transactions: expenseTxs,
      customCategories: appState.customCategories,
    );
    final String suggestionText;
    if (topDiscretionary != null && topDiscretionary.value > 0) {
      final potentialSavings = (topDiscretionary.value * 0.15).round();
      suggestionText =
          'Trimming 15% off your ${topDiscretionary.key} spend can save $sym$sep$potentialSavings this month.';
    } else if (monthCalc.totalExpense > 0) {
      suggestionText =
          'Essential, family, healthcare, rent, and loan categories are kept separate from cut suggestions. Track optional wants to spot flexible savings.';
    } else {
      suggestionText =
          'Log your daily expenses to unlock tailored insights and savings opportunities.';
    }

    if (!hasData) {
      insightText =
          'Add at least 3 expenses this month to reveal your personalized spending patterns.';
      weekendLabel = 'Transactions Logged';
      weekendVal = '${expenseTxs.length}';
      weekdayLabel = 'Data Needed';
      weekdayVal = '3 minimum';
    } else {
      double weekendSpend = 0.0;
      double weekdaySpend = 0.0;
      final weekendDays = <String>{};
      final weekdayDays = <String>{};

      for (final tx in expenseTxs) {
        final dStr = '${tx.date.year}-${tx.date.month}-${tx.date.day}';
        if (tx.date.weekday == DateTime.friday ||
            tx.date.weekday == DateTime.saturday ||
            tx.date.weekday == DateTime.sunday) {
          weekendSpend += tx.amount;
          weekendDays.add(dStr);
        } else {
          weekdaySpend += tx.amount;
          weekdayDays.add(dStr);
        }
      }

      final weekendAvg =
          weekendDays.isNotEmpty ? weekendSpend / weekendDays.length : 0.0;
      final weekdayAvg =
          weekdayDays.isNotEmpty ? weekdaySpend / weekdayDays.length : 0.0;

      weekendLabel = 'Fri - Sun Average';
      weekendVal = '$sym$sep${weekendAvg.toStringAsFixed(0)} / day';
      weekdayLabel = 'Mon - Thu Average';
      weekdayVal = '$sym$sep${weekdayAvg.toStringAsFixed(0)} / day';

      if (weekendAvg > 0 && weekdayAvg == 0) {
        insightText =
            'Your recorded spending this month has been on weekends (Fri - Sun).';
      } else if (weekdayAvg > 0 && weekendAvg == 0) {
        insightText =
            'Your recorded spending this month has been on weekdays (Mon - Thu).';
      } else if (weekendAvg > weekdayAvg && weekdayAvg > 0) {
        final pct = (((weekendAvg - weekdayAvg) / weekdayAvg) * 100).round();
        insightText = 'Your weekend spending is $pct% higher than weekdays.';
      } else if (weekdayAvg > weekendAvg && weekendAvg > 0) {
        final pct = (((weekdayAvg - weekendAvg) / weekendAvg) * 100).round();
        insightText = 'Your weekday spending is $pct% higher than weekends.';
      } else {
        insightText =
            'Your daily spending is balanced between weekdays and weekends.';
      }
    }

    final activeIntensity = appState.roastIntensity;
    Color intensityColor;
    IconData intensityIcon;
    List<Color> cardGradient;
    switch (activeIntensity) {
      case RoastIntensity.friendly:
        intensityColor = AppTheme.primaryMint;
        intensityIcon = Icons.sentiment_satisfied_alt_rounded;
        cardGradient = const [Color(0xFF162D24), Color(0xFF0F1E19)];
        break;
      case RoastIntensity.savage:
        intensityColor = AppTheme.accentYellow;
        intensityIcon = Icons.local_fire_department_rounded;
        cardGradient = const [Color(0xFF332A15), Color(0xFF1D170E)];
        break;
      case RoastIntensity.brutal:
        intensityColor = AppTheme.accentPink;
        intensityIcon = Icons.whatshot_rounded;
        cardGradient = const [Color(0xFF3B1E38), Color(0xFF22112C)];
        break;
    }

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text(
          "Today's Roast",
          style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 3-Tier Roast Intensity Selector
                _buildIntensitySelector(context, appState),

                // Main Roast Card (Matching Visual Reference)
                SpenteeCard(
                  padding: const EdgeInsets.all(20),
                  gradient: LinearGradient(
                    colors: cardGradient,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border.all(
                    color: intensityColor.withValues(alpha: 0.4),
                    width: 1.5,
                  ),
                  child: Column(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // Intensity Badge Icon
                          Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: intensityColor.withValues(alpha: 0.15),
                              border: Border.all(
                                color: intensityColor.withValues(alpha: 0.5),
                                width: 2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: intensityColor.withValues(alpha: 0.3),
                                  blurRadius: 18,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: Center(
                              child: Icon(
                                intensityIcon,
                                color: intensityColor,
                                size: 36,
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          // Roast Quote
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  roast.text,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                PillBadge(
                                  text: roast.category,
                                  backgroundColor: intensityColor.withValues(alpha: 0.2),
                                  textColor: intensityColor,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // Action button: Next Roast
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: intensityColor,
                            foregroundColor: AppTheme.bgDark,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          onPressed: () => appState.nextRoast(),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.refresh_rounded, size: 18, color: AppTheme.bgDark),
                              SizedBox(width: 8),
                              Text(
                                'New Roast 🔥',
                                style: TextStyle(
                                  color: AppTheme.bgDark,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 22),

                // Smart Insight Card
                SpenteeCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Smart Insight',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  insightText,
                                  style: const TextStyle(
                                    color: AppTheme.textGrey,
                                    fontSize: 13,
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                InkWell(
                                  onTap: () {
                                    setState(() {
                                      _showInsightDetails = !_showInsightDetails;
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: AppTheme.bgSurface,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: AppTheme.borderSubtle),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _showInsightDetails ? 'Hide Details' : 'View Details',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Icon(
                                          _showInsightDetails
                                              ? Icons.keyboard_arrow_up_rounded
                                              : Icons.keyboard_arrow_down_rounded,
                                          size: 16,
                                          color: Colors.white,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          // Mini Graph Icon
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: AppTheme.accentPurple.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Icon(
                              Icons.trending_up_rounded,
                              color: AppTheme.accentPurple,
                              size: 28,
                            ),
                          ),
                        ],
                      ),

                      if (_showInsightDetails) ...[
                        const SizedBox(height: 16),
                        const Divider(color: AppTheme.borderSubtle, height: 1),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(weekendLabel, style: const TextStyle(color: AppTheme.textGrey, fontSize: 13)),
                            Text(weekendVal, style: const TextStyle(color: AppTheme.accentPink, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(weekdayLabel, style: const TextStyle(color: AppTheme.textGrey, fontSize: 13)),
                            Text(weekdayVal, style: const TextStyle(color: AppTheme.primaryMint, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // Spending Suggestion Card
                SpenteeCard(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: AppTheme.accentYellow.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.savings_rounded,
                          color: AppTheme.accentYellow,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Spending Suggestion',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              suggestionText,
                              style: const TextStyle(
                                color: AppTheme.textGrey,
                                fontSize: 12,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // Educational non-advisory disclaimer
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppTheme.bgCard.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.borderSubtle),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: AppTheme.textGrey,
                        size: 16,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          AppConfig.financialDisclaimer,
                          style: TextStyle(
                            color: AppTheme.textGrey,
                            fontSize: 11,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 28),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIntensitySelector(BuildContext context, AppState appState) {
    final String description;
    final Color descColor;
    switch (appState.roastIntensity) {
      case RoastIntensity.friendly:
        description = 'Friendly: Lighthearted humor & encouraging nudges.';
        descColor = AppTheme.primaryMint;
        break;
      case RoastIntensity.savage:
        description = 'Savage: Sharp reality checks & playful accountability.';
        descColor = AppTheme.accentYellow;
        break;
      case RoastIntensity.brutal:
        description = 'Brutal: Unfiltered sarcasm on discretionary splurges.';
        descColor = AppTheme.accentPink;
        break;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: AppTheme.bgCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _buildIntensityOption(
                intensity: RoastIntensity.friendly,
                label: 'Friendly 😊',
                activeColor: AppTheme.primaryMint,
                current: appState.roastIntensity,
                onTap: () => appState.setRoastIntensity(RoastIntensity.friendly),
              ),
              _buildIntensityOption(
                intensity: RoastIntensity.savage,
                label: 'Savage 🔥',
                activeColor: AppTheme.accentYellow,
                current: appState.roastIntensity,
                onTap: () => appState.setRoastIntensity(RoastIntensity.savage),
              ),
              _buildIntensityOption(
                intensity: RoastIntensity.brutal,
                label: 'Brutal 💀',
                activeColor: AppTheme.accentPink,
                current: appState.roastIntensity,
                onTap: () => appState.setRoastIntensity(RoastIntensity.brutal),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Text(
              description,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: descColor.withValues(alpha: 0.9),
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIntensityOption({
    required RoastIntensity intensity,
    required String label,
    required Color activeColor,
    required RoastIntensity current,
    required VoidCallback onTap,
  }) {
    final isSelected = intensity == current;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected
                ? activeColor.withValues(alpha: 0.18)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected
                  ? activeColor.withValues(alpha: 0.6)
                  : Colors.transparent,
              width: 1.5,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? activeColor : AppTheme.textGrey,
              fontSize: 13,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
