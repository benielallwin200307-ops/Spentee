import 'package:flutter/material.dart';
import '../models/budget.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/amount_validation.dart';
import '../utils/app_currency.dart';
import '../widgets/monthly_budget_summary_card.dart';

/// Screen for managing monthly category budgets with live spending tracking,
/// month-to-month history viewing, and month-end budget savings summaries.
class BudgetManagementScreen extends StatefulWidget {
  final int? initialYear;
  final int? initialMonth;

  const BudgetManagementScreen({
    super.key,
    this.initialYear,
    this.initialMonth,
  });

  @override
  State<BudgetManagementScreen> createState() => _BudgetManagementScreenState();
}

class _BudgetManagementScreenState extends State<BudgetManagementScreen> {
  int? _selectedYear;
  int? _selectedMonth;
  int? _lastActiveYear;
  int? _lastActiveMonth;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appState = AppStateScope.of(context);
    final now = appState.currentDateTime;

    if (_selectedYear == null || _selectedMonth == null) {
      _selectedYear = widget.initialYear ?? now.year;
      _selectedMonth = widget.initialMonth ?? now.month;
    } else if (_lastActiveYear != null &&
        _lastActiveMonth != null &&
        (_lastActiveYear != now.year || _lastActiveMonth != now.month) &&
        _selectedYear == _lastActiveYear &&
        _selectedMonth == _lastActiveMonth) {
      // Calendar rolled over while viewing the current month: follow into new month.
      _selectedYear = now.year;
      _selectedMonth = now.month;
    }

    _lastActiveYear = now.year;
    _lastActiveMonth = now.month;
  }

  void _goToPreviousMonth() {
    final y = _selectedYear!;
    final m = _selectedMonth!;
    if (y <= 2020 && m <= 1) return;
    setState(() {
      final prev = DateTime(y, m - 1, 1);
      _selectedYear = prev.year;
      _selectedMonth = prev.month;
    });
  }

  void _goToNextMonth(DateTime currentNow) {
    final y = _selectedYear!;
    final m = _selectedMonth!;
    if (y > currentNow.year || (y == currentNow.year && m >= currentNow.month)) {
      return;
    }
    setState(() {
      final next = DateTime(y, m + 1, 1);
      _selectedYear = next.year;
      _selectedMonth = next.month;
    });
  }

  void _openAddOrEditBudgetDialog({
    Budget? existingBudget,
    required int targetYear,
    required int targetMonth,
  }) {
    final appState = AppStateScope.of(context);
    final isEditing = existingBudget != null;

    final categories = appState.customCategories
        .where((c) => c.isExpense)
        .map((c) => c.name)
        .toList();

    if (existingBudget != null &&
        !categories.any((c) =>
            Budget.normalizeCategory(c) ==
            Budget.normalizeCategory(existingBudget.category))) {
      categories.insert(0, existingBudget.category);
    }

    String selectedCategory = existingBudget?.category ??
        (categories.isNotEmpty ? categories.first : 'Food & Drinks');
    if (existingBudget != null) {
      for (final c in categories) {
        if (Budget.normalizeCategory(c) ==
            Budget.normalizeCategory(existingBudget.category)) {
          selectedCategory = c;
          break;
        }
      }
    }
    final amountController = TextEditingController(
      text: existingBudget != null
          ? AmountValidation.formatEditableAmount(existingBudget.limitAmount)
          : '',
    );

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0A181D),
      barrierColor: Colors.black.withValues(alpha: 0.7),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final activeCurrency = AppStateScope.maybeOf(context)?.selectedCurrency ??
            AppCurrencies.activeCurrency;
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E3842),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isEditing ? 'Edit Category Budget' : 'Set Category Budget',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Track spending against a monthly limit.',
                      style: TextStyle(color: AppTheme.textGrey, fontSize: 13),
                    ),
                  const SizedBox(height: 18),

                  // Category Selector
                  const Text(
                    'Category',
                    style: TextStyle(
                      color: AppTheme.textGrey,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF081418),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: const Color(0xFF16323B), width: 1.2),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: selectedCategory,
                        dropdownColor: const Color(0xFF0C242A),
                        isExpanded: true,
                        icon: const Icon(Icons.arrow_drop_down_rounded,
                            color: AppTheme.primaryMint),
                        items: categories.map((cat) {
                          final catVisual = appState.resolveCategoryVisual(
                            cat,
                            isExpense: true,
                          );
                          return DropdownMenuItem<String>(
                            value: cat,
                            child: Row(
                              children: [
                                Icon(
                                  catVisual.icon,
                                  color: catVisual.color,
                                  size: 18,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    cat,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                        onChanged: isEditing
                            ? null // Cannot change category when editing
                            : (val) {
                                if (val != null) {
                                  setModalState(() {
                                    selectedCategory = val;
                                  });
                                }
                              },
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Amount Input
                  Text(
                    'Monthly Limit (${activeCurrency.symbol})',
                    style: const TextStyle(
                      color: AppTheme.textGrey,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF081418),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: const Color(0xFF16323B), width: 1.2),
                    ),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: TextField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: const [AmountTextInputFormatter()],
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: 'e.g. 5000',
                        hintStyle: const TextStyle(
                          color: Color(0xFF556980),
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                        ),
                        prefixText: '${activeCurrency.symbol} ',
                        prefixStyle: const TextStyle(
                          color: AppTheme.primaryMint,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Action Buttons
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(
                                color: Color(0xFF1B3B44)),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: const Text('Cancel',
                              style: TextStyle(
                                  color: Color(0xFF7E97A0),
                                  fontWeight: FontWeight.w700)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          onPressed: () async {
                            final validation = AmountValidation.parseAndValidate(
                              amountController.text,
                              historicalAllowedAmount:
                                  existingBudget?.limitAmount,
                              currency: activeCurrency,
                            );
                            if (!validation.isValid) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(validation.errorMessage ??
                                      'Please enter a valid amount greater than ${activeCurrency.symbol}0'),
                                  backgroundColor: AppTheme.accentPink,
                                ),
                              );
                              return;
                            }
                            final parsed = validation.amount!;

                            if (validation.requiresConfirmation) {
                              final confirmed =
                                  await AmountValidation.confirmLargeAmountIfNeeded(
                                ctx,
                                amount: parsed,
                                itemLabel: 'monthly budget',
                                historicalAllowedAmount:
                                    existingBudget?.limitAmount,
                                currency: activeCurrency,
                              );
                              if (!confirmed || !ctx.mounted) return;
                            }

                            final messenger = ScaffoldMessenger.of(context);
                            Navigator.pop(ctx);

                            if (isEditing) {
                              await appState.updateBudget(
                                existingBudget.copyWith(limitAmount: parsed),
                              );
                            } else {
                              final newBudget = Budget(
                                id: 'b_${targetYear}_${targetMonth}_${appState.currentDateTime.millisecondsSinceEpoch}',
                                category: selectedCategory,
                                limitAmount: parsed,
                                period: 'Monthly',
                                year: targetYear,
                                month: targetMonth,
                              );
                              await appState.addBudget(newBudget);
                            }

                            if (mounted) {
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(isEditing
                                      ? 'Updated $selectedCategory budget!'
                                      : 'Set $selectedCategory budget to ${activeCurrency.symbol}${activeCurrency.defaultSpaceAfterSymbol ? ' ' : ''}${parsed.toStringAsFixed(0)}!'),
                                  backgroundColor: const Color(0xFF0D2526),
                                ),
                              );
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primaryMint,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          child: Text(
                            isEditing ? 'Save Changes' : 'Set Budget',
                            style: const TextStyle(
                              color: Color(0xFF04190F),
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
          },
        );
      },
    );
  }

  void _confirmDeleteBudget(Budget budget) {
    final appState = AppStateScope.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0A181D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Delete Budget?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: Text(
          'Are you sure you want to delete the monthly budget for "${budget.category}"? Your transactions will remain safe.',
          style: const TextStyle(color: AppTheme.textGrey, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel',
                style: TextStyle(color: Color(0xFF7E97A0))),
          ),
          ElevatedButton(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(ctx);
              await appState.deleteBudget(budget.id);
              if (mounted) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Removed ${budget.category} budget'),
                    backgroundColor: const Color(0xFF2A101C),
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentPink,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Delete',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final now = appState.currentDateTime;
    final selectedYear = _selectedYear ?? now.year;
    final selectedMonth = _selectedMonth ?? now.month;
    final isCurrentMonth =
        selectedYear == now.year && selectedMonth == now.month;
    final canGoNext = !isCurrentMonth &&
        (selectedYear < now.year ||
            (selectedYear == now.year && selectedMonth < now.month));
    final canGoPrev = selectedYear > 2020 || selectedMonth > 1;

    final budgets = appState.budgetsForMonth(selectedYear, selectedMonth);
    final transactions = appState.transactions;
    final monthSummary =
        appState.getMonthlyBudgetSummary(selectedYear, selectedMonth);
    final prevMonthSummary = appState.previousMonthBudgetSummary;

    final totalBudget = monthSummary.totalBudget;
    final totalSpent = monthSummary.actualSpending;
    final overallRemaining = monthSummary.remainingBudget;

    final showMonthEndSummary = monthSummary.hasBudgets &&
        (monthSummary.isLastDayOfMonth || !isCurrentMonth);
    final showPreviousSummaryLink = isCurrentMonth &&
        !showMonthEndSummary &&
        prevMonthSummary.hasBudgets;

    return Scaffold(
      backgroundColor: const Color(0xFF040A0F),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Manage Budget',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        centerTitle: true,
        actions: [
          if (isCurrentMonth)
            IconButton(
              icon: const Icon(Icons.add_rounded,
                  color: AppTheme.primaryMint, size: 28),
              onPressed: () => _openAddOrEditBudgetDialog(
                targetYear: selectedYear,
                targetMonth: selectedMonth,
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Summary Banner Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0C242A), Color(0xFF07181D)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: AppTheme.primaryMint.withValues(alpha: 0.25),
                      width: 1.2),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              InkWell(
                                key: const ValueKey('budget_prev_month_btn'),
                                onTap: canGoPrev ? _goToPreviousMonth : null,
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.chevron_left_rounded,
                                    color: canGoPrev
                                        ? AppTheme.primaryMint
                                        : const Color(0xFF284852),
                                    size: 20,
                                  ),
                                ),
                              ),
                              Flexible(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4),
                                  child: Text(
                                    '${Budget.monthYearLabel(selectedYear, selectedMonth)} Budget',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppTheme.textGrey,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              InkWell(
                                key: const ValueKey('budget_next_month_btn'),
                                onTap: canGoNext
                                    ? () => _goToNextMonth(now)
                                    : null,
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.chevron_right_rounded,
                                    color: canGoNext
                                        ? AppTheme.primaryMint
                                        : const Color(0xFF284852),
                                    size: 20,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryMint.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${budgets.length} Categories',
                            style: const TextStyle(
                              color: AppTheme.primaryMint,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Total Spent',
                                style: TextStyle(
                                    color: Color(0xFF7E97A0), fontSize: 12),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  Budget.formatRupees(totalSpent),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          height: 36,
                          width: 1,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          color: const Color(0xFF16323B),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Remaining',
                                style: TextStyle(
                                    color: Color(0xFF7E97A0), fontSize: 12),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  Budget.formatRupees(overallRemaining),
                                  style: const TextStyle(
                                    color: AppTheme.primaryMint,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          height: 36,
                          width: 1,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          color: const Color(0xFF16323B),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Total Limit',
                                style: TextStyle(
                                    color: Color(0xFF7E97A0), fontSize: 12),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  Budget.formatRupees(totalBudget),
                                  style: const TextStyle(
                                    color: Color(0xFFB0C4CB),
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (showMonthEndSummary) ...[
                const SizedBox(height: 16),
                MonthlyBudgetSummaryCard(
                  summary: monthSummary,
                  availableBalance: appState.availableBalance,
                  isCurrentMonth: isCurrentMonth,
                ),
              ] else if (showPreviousSummaryLink) ...[
                const SizedBox(height: 14),
                InkWell(
                  key: const ValueKey('view_prev_month_summary_btn'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    setState(() {
                      _selectedYear = prevMonthSummary.year;
                      _selectedMonth = prevMonthSummary.month;
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: const Color(0xFF081B22),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppTheme.primaryMint.withValues(alpha: 0.25),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.history_rounded,
                            color: AppTheme.primaryMint, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${Budget.monthYearLabel(prevMonthSummary.year, prevMonthSummary.month)} Summary: '
                            '${prevMonthSummary.outcome == MonthlyBudgetOutcome.underBudget ? "Saved ${Budget.formatRupees(prevMonthSummary.budgetSavings)}" : prevMonthSummary.outcome == MonthlyBudgetOutcome.overBudget ? "Overspent ${Budget.formatRupees(prevMonthSummary.overspentAmount)}" : "Full budget used"}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'View',
                          style: TextStyle(
                            color: AppTheme.primaryMint,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 22),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Category Budgets',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (isCurrentMonth)
                    GestureDetector(
                      onTap: () => _openAddOrEditBudgetDialog(
                        targetYear: selectedYear,
                        targetMonth: selectedMonth,
                      ),
                      child: Row(
                        children: const [
                          Icon(Icons.add_circle_outline_rounded,
                              color: AppTheme.primaryMint, size: 16),
                          SizedBox(width: 4),
                          Text(
                            'Add Budget',
                            style: TextStyle(
                              color: AppTheme.primaryMint,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E232B),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF1E3842)),
                      ),
                      child: const Text(
                        'Historical Record',
                        style: TextStyle(
                          color: AppTheme.textGrey,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 12),

              if (budgets.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  alignment: Alignment.center,
                  child: Column(
                    children: [
                      const Icon(Icons.savings_outlined,
                          color: Color(0xFF385560), size: 48),
                      const SizedBox(height: 12),
                      Text(
                        isCurrentMonth
                            ? 'No category budgets set yet.'
                            : 'No budgets recorded for ${Budget.monthYearLabel(selectedYear, selectedMonth)}.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: AppTheme.textGrey,
                            fontSize: 15,
                            fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isCurrentMonth
                            ? 'Tap "Add Budget" to track your limits.'
                            : 'Switch months above to inspect another period.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Color(0xFF556980), fontSize: 12),
                      ),
                      if (isCurrentMonth) ...[
                        const SizedBox(height: 18),
                        ElevatedButton.icon(
                          onPressed: () => _openAddOrEditBudgetDialog(
                            targetYear: selectedYear,
                            targetMonth: selectedMonth,
                          ),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text(
                            'Create First Budget',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primaryMint,
                            foregroundColor: AppTheme.bgDark,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: budgets.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final b = budgets[index];
                    final catVisual = appState.resolveCategoryVisual(
                      b.category,
                      isExpense: true,
                    );
                    final spent = b.calculateSpent(transactions);
                    final ratio = b.calculateRatio(transactions);
                    final remaining = b.calculateRemaining(transactions);
                    final isOverspent = spent > b.limitAmount;

                    Color progressColor = AppTheme.primaryMint;
                    if (isOverspent) {
                      progressColor = AppTheme.accentPink;
                    } else if (ratio > 0.8) {
                      progressColor = AppTheme.accentOrange;
                    }

                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF09181D),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: const Color(0xFF143038), width: 1.1),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: catVisual.color.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: catVisual.color.withValues(alpha: 0.3),
                                    width: 1,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  catVisual.icon,
                                  color: catVisual.color,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      b.category,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isOverspent
                                          ? 'Exceeded by ${Budget.formatRupees(spent - b.limitAmount)}'
                                          : '${Budget.formatRupees(remaining)} left of ${Budget.formatRupees(b.limitAmount)}',
                                      style: TextStyle(
                                        color: isOverspent
                                            ? AppTheme.accentPink
                                            : AppTheme.textGrey,
                                        fontSize: 12,
                                        fontWeight: isOverspent
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isCurrentMonth) ...[
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined,
                                      color: Color(0xFF7E97A0), size: 18),
                                  onPressed: () => _openAddOrEditBudgetDialog(
                                    existingBudget: b,
                                    targetYear: selectedYear,
                                    targetMonth: selectedMonth,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline_rounded,
                                      color: Color(0xFF7E97A0), size: 18),
                                  onPressed: () => _confirmDeleteBudget(b),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 12),

                          // Progress Bar
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: ratio,
                              backgroundColor: const Color(0xFF132B33),
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(progressColor),
                              minHeight: 6,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${Budget.formatRupees(spent)} spent',
                                style: const TextStyle(
                                  color: Color(0xFF7E97A0),
                                  fontSize: 11,
                                ),
                              ),
                              Text(
                                '${(ratio * 100).toStringAsFixed(0)}%',
                                style: TextStyle(
                                  color: progressColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
