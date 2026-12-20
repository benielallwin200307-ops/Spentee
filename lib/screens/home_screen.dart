import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';
import '../state/app_state.dart';
import '../models/transaction.dart';
import 'add_transaction_screen.dart';
import 'transactions_screen.dart';
import 'roast_screen.dart';
import 'lent_borrowed_screen.dart';
import 'edit_transaction_screen.dart';
import '../widgets/transaction_details_modal.dart';
import '../widgets/monthly_budget_summary_card.dart';
import '../models/budget.dart';
import 'budget_management_screen.dart';
import '../ads/adaptive_banner_ad_widget.dart';
import '../ads/ad_ids.dart';
import '../utils/amount_validation.dart';
import '../utils/app_currency.dart';
import 'profile_screen.dart';

/// Screen 9 — Home / Dashboard Screen
/// Matches the reference storyboard: greeting, balance card, 3 shortcut buttons,
/// AI summary banner, and recent transactions with "See all" link.
class HomeScreen extends StatefulWidget {
  final VoidCallback? onOpenInsights;
  final VoidCallback? onOpenChallenges;
  final VoidCallback? onOpenProfile;
  final GlobalKey? dashboardTourKey;
  final bool isAdActive;

  const HomeScreen({
    super.key,
    this.onOpenInsights,
    this.onOpenChallenges,
    this.onOpenProfile,
    this.dashboardTourKey,
    this.isAdActive = true,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _hideBalance = false;
  bool _isOpeningBudgetSummary = false;

  Future<void> _openBudgetSummary(
    BuildContext context, {
    required AppState appState,
    required MonthlyBudgetSummary summary,
    required bool openSpecificMonth,
  }) async {
    if (_isOpeningBudgetSummary) return;
    _isOpeningBudgetSummary = true;
    try {
      appState.markBudgetSummaryViewed(summary.year, summary.month);
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => openSpecificMonth
              ? BudgetManagementScreen(
                  initialYear: summary.year,
                  initialMonth: summary.month,
                )
              : const BudgetManagementScreen(),
        ),
      );
    } finally {
      _isOpeningBudgetSummary = false;
    }
  }

  void _openAddTransaction(BuildContext context, TransactionType initialType) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AddTransactionScreen(initialType: initialType),
      ),
    );
  }

  void _openAllTransactions(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const TransactionsScreen()),
    );
  }

  void _openProfileScreen(BuildContext context) {
    if (widget.onOpenProfile != null) {
      widget.onOpenProfile!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ProfileScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final theme = appState.mascotTheme;
    final bool isCloudSynced = appState.isAuthenticated &&
        appState.userUid.isNotEmpty &&
        !appState.userUid.startsWith('local_') &&
        !appState.requiresEmailVerification;

    final activeCurrency = appState.selectedCurrency;
    final sym = activeCurrency.symbol;
    final availBal = appState.availableBalance;
    final balanceStr = availBal < 0
        ? '-$sym ${availBal.abs().toStringAsFixed(availBal.truncateToDouble() == availBal ? 0 : 2)}'
        : '$sym ${availBal.toStringAsFixed(availBal.truncateToDouble() == availBal ? 0 : 2)}';
    final cardBal = appState.creditCardBalance;
    final cardBalanceStr =
        AppCurrencies.formatAmount(cardBal, currency: activeCurrency);
    final sep = activeCurrency.defaultSpaceAfterSymbol ? ' ' : '';
    final todaySpentStr =
        '$sym$sep${appState.todaySpending.toStringAsFixed(appState.todaySpending.truncateToDouble() == appState.todaySpending ? 0 : 2)}';
    final monthSpentStr =
        '$sym$sep${appState.monthExpense.toStringAsFixed(appState.monthExpense.truncateToDouble() == appState.monthExpense ? 0 : 2)}';
    final incomeStr =
        '$sym$sep${appState.monthIncome.toStringAsFixed(appState.monthIncome.truncateToDouble() == appState.monthIncome ? 0 : 2)}';

    // Show only the 3 most recent transactions on home
    final recentTxs = appState.transactions.take(3).toList();
    final monthSummary = appState.currentMonthBudgetSummary;
    final prevMonthSummary = appState.previousMonthBudgetSummary;
    final showMonthEndSummary =
        monthSummary.isLastDayOfMonth &&
        monthSummary.hasBudgets &&
        !appState.hasViewedBudgetSummary(
          monthSummary.year,
          monthSummary.month,
        );
    final showPrevMonthSummaryShortcut =
        !showMonthEndSummary &&
        prevMonthSummary.hasBudgets &&
        !appState.hasViewedBudgetSummary(
          prevMonthSummary.year,
          prevMonthSummary.month,
        );

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ─── Top Header: Greeting + Mascot Avatar ───────────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Hi, ${appState.userName}! ',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              const Text('👋', style: TextStyle(fontSize: 20)),
                            ],
                          ),
                          const Text(
                            "Let's make today count.",
                            style: TextStyle(
                              color: AppTheme.textGrey,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    MascotAvatar(
                      key: const ValueKey('top_right_profile_button'),
                      size: 46,
                      initials: appState.userName.isNotEmpty
                          ? appState.userName[0]
                          : 'A',
                      hasGlow: true,
                      onTap: () => _openProfileScreen(context),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // ─── Available Balance Card ─────────────────────────────────
                SpenteeCard(
                  key: widget.dashboardTourKey,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                  gradient: theme.cardGradient,
                  border: Border.all(
                    color: theme.subtleBorder,
                    width: 1.5,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Flexible(
                                  child: Text(
                                    'Available Balance',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppTheme.textGrey,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  key: const ValueKey('home_toggle_balance_visibility'),
                                  onTap: () => setState(() {
                                    _hideBalance = !_hideBalance;
                                  }),
                                  borderRadius: BorderRadius.circular(12),
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: Icon(
                                      _hideBalance
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      size: 16,
                                      color: AppTheme.textGrey,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                _hideBalance ? '$sym ••••••' : balanceStr,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 34,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.5,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'This Month',
                              style: TextStyle(
                                color: AppTheme.textGrey,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.2,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Wrap(
                              spacing: 10,
                              runSpacing: 4,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.arrow_upward_rounded,
                                        size: 13, color: AppTheme.primaryMint),
                                    const SizedBox(width: 2),
                                    Text(
                                      'Income: $incomeStr',
                                      style: const TextStyle(
                                        color: AppTheme.primaryMint,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.arrow_downward_rounded,
                                        size: 13, color: AppTheme.accentPink),
                                    const SizedBox(width: 2),
                                    Text(
                                      'Spent: $monthSpentStr',
                                      style: const TextStyle(
                                        color: AppTheme.accentPink,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              "Today's spending: $todaySpentStr",
                              style: const TextStyle(
                                color: AppTheme.textGrey,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),

                            const SizedBox(height: 8),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isCloudSynced
                                      ? Icons.cloud_done_outlined
                                      : Icons.shield_outlined,
                                  size: 14,
                                  color: AppTheme.textGrey,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    isCloudSynced
                                        ? 'Cloud Synced • Firebase'
                                        : 'Local Mode • Secure',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: theme.primaryAccent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      // Balance metric indicator
                      Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: theme.backgroundBadge,
                          border: Border.all(
                            color: theme.subtleBorder,
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: theme.primaryAccent.withValues(alpha: 0.2),
                              blurRadius: 14,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: Center(
                          child: Icon(
                            Icons.account_balance_wallet_rounded,
                            color: theme.primaryAccent,
                            size: 32,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                if (appState.creditCardEnabled) ...[
                  const SizedBox(height: 14),
                  _CreditCardSummaryCard(
                    key: const ValueKey('home_credit_card_section'),
                    balanceText:
                        _hideBalance ? '$sym ••••••' : cardBalanceStr,
                    isOwed: cardBal < 0,
                    onPayPressed: () =>
                        _showPayCreditCardSheet(context, appState),
                  ),
                ],

                const SizedBox(height: 20),

                // ─── 3 Action Shortcut Buttons ─────────────────────────────
                Row(
                  children: [
                    Expanded(
                      child: _ActionShortcutButton(
                        icon: Icons.add_card_rounded,
                        iconColor: AppTheme.accentPink,
                        label: 'Add\nExpense',
                        onTap: () => _openAddTransaction(
                            context, TransactionType.expense),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _ActionShortcutButton(
                        icon: Icons.account_balance_wallet_rounded,
                        iconColor: AppTheme.primaryMint,
                        label: 'Add\nIncome',
                        onTap: () => _openAddTransaction(
                            context, TransactionType.income),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _ActionShortcutButton(
                        icon: Icons.handshake_rounded,
                        iconColor: AppTheme.accentBlue,
                        label: 'Lend\n& Repay',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const LentBorrowedScreen()),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // ─── AI Summary Banner ──────────────────────────────────────
                SpenteeCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  backgroundColor: const Color(0xFF0F1E3A),
                  border: Border.all(
                      color: AppTheme.accentBlue.withValues(alpha: 0.35),
                      width: 1),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const RoastScreen()),
                    );
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppTheme.accentBlue.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.accentBlue.withValues(alpha: 0.3),
                            width: 1,
                          ),
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            color: AppTheme.accentBlue,
                            size: 22,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "You've spent $todaySpentStr today.",
                              style: const TextStyle(
                                color: AppTheme.accentPink,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              appState.currentRoast.text,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward_ios_rounded,
                          color: AppTheme.textGrey, size: 13),
                    ],
                  ),
                ),

                AnimatedSize(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: showMonthEndSummary
                      ? Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: MonthlyBudgetSummaryCard(
                            key: const ValueKey('home_budget_summary_card'),
                            summary: monthSummary,
                            availableBalance: availBal,
                            isCurrentMonth: true,
                            onTap: () => _openBudgetSummary(
                              context,
                              appState: appState,
                              summary: monthSummary,
                              openSpecificMonth: false,
                            ),
                          ),
                        )
                      : showPrevMonthSummaryShortcut
                          ? Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: _PreviousMonthSummaryStrip(
                                key: const ValueKey(
                                  'home_prev_month_budget_summary_card',
                                ),
                                summary: prevMonthSummary,
                                onTap: () => _openBudgetSummary(
                                  context,
                                  appState: appState,
                                  summary: prevMonthSummary,
                                  openSpecificMonth: true,
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                ),

                const SizedBox(height: 22),

                // ─── Recent Transactions ────────────────────────────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'Recent Transactions',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => _openAllTransactions(context),
                      behavior: HitTestBehavior.opaque,
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: Text(
                          'See all',
                          style: TextStyle(
                            color: AppTheme.primaryMint,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                if (appState.transactions.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 28),
                    decoration: BoxDecoration(
                      color: AppTheme.bgSurface,
                      borderRadius: BorderRadius.circular(18),
                      border:
                          Border.all(color: AppTheme.borderSubtle, width: 1),
                    ),
                    alignment: Alignment.center,
                    child: Column(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: theme.primaryAccent.withValues(alpha: 0.15),
                          ),
                          child: Icon(
                            Icons.receipt_long_rounded,
                            color: theme.primaryAccent,
                            size: 24,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'No transactions yet.\nAdd your first transaction.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
                          onPressed: () => _openAddTransaction(
                              context, TransactionType.expense),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(
                              color: theme.primaryAccent,
                              width: 1.2,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 8),
                          ),
                          icon: Icon(
                            Icons.add_rounded,
                            size: 16,
                            color: theme.primaryAccent,
                          ),
                          label: Text(
                            'Add Transaction',
                            style: TextStyle(
                              color: theme.primaryAccent,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: recentTxs.length,
                    separatorBuilder: (_, index) =>
                        const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final tx = recentTxs[index];
                      return SpenteeCard(
                        onTap: () => TransactionDetailsModal.show(context, tx),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        borderRadius: 16,
                        child: Row(
                          children: [
                            CategoryBadge(
                              icon: tx.icon,
                              color: tx.categoryColor,
                              size: 40,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tx.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    tx.personName != null && tx.personName!.isNotEmpty
                                        ? '${tx.personName} • ${tx.formattedTime}'
                                        : tx.formattedTime,
                                    style: const TextStyle(
                                      color: AppTheme.textGrey,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              tx.displaySignedAmount,
                              style: TextStyle(
                                color: tx.displayAmountColor,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 4),
                            _buildTransactionMenu(context, tx),
                          ],
                        ),
                      );
                    },
                  ),

                AdaptiveBannerAdWidget(
                  adUnitId: getBannerAdUnitIdHome(),
                  isActive: widget.isAdActive,
                ),
                const SizedBox(height: 30),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showPayCreditCardSheet(BuildContext context, AppState appState) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF071319),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => _PayCreditCardSheet(appState: appState),
    );
  }

  Widget _buildTransactionMenu(BuildContext context, Transaction tx) {
    return Theme(
      data: Theme.of(context).copyWith(
        cardColor: const Color(0xFF0C1B22),
      ),
      child: PopupMenuButton<String>(
        icon: const Icon(
          Icons.more_vert_rounded,
          color: AppTheme.textGrey,
          size: 20,
        ),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(),
        color: const Color(0xFF0C1B22),
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFF1E3842), width: 1.2),
        ),
        onSelected: (value) async {
          if (value == 'details') {
            TransactionDetailsModal.show(context, tx);
          } else if (value == 'edit') {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => EditTransactionScreen(transaction: tx),
              ),
            );
          } else if (value == 'delete') {
            final confirmed =
                await TransactionDetailsModal.showDeleteConfirmation(context, tx);
            if (confirmed && context.mounted) {
              final appState = AppStateScope.of(context);
              await appState.deleteTransaction(tx.id);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    backgroundColor: const Color(0xFF0D2526),
                    behavior: SnackBarBehavior.floating,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    content: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded,
                            color: AppTheme.primaryMint, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Deleted ${tx.title} (${tx.formatAmount(appState.selectedCurrency)})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }
            }
          }
        },
        itemBuilder: (ctx) => [
          const PopupMenuItem<String>(
            value: 'details',
            child: Row(
              children: [
                Icon(Icons.visibility_rounded,
                    color: AppTheme.primaryMint, size: 18),
                SizedBox(width: 12),
                Text('View Details',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const PopupMenuItem<String>(
            value: 'edit',
            child: Row(
              children: [
                Icon(Icons.edit_rounded,
                    color: AppTheme.accentCyan, size: 18),
                SizedBox(width: 12),
                Text('Edit Transaction',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const PopupMenuDivider(height: 1),
          const PopupMenuItem<String>(
            value: 'delete',
            child: Row(
              children: [
                Icon(Icons.delete_outline_rounded,
                    color: Color(0xFFEF4444), size: 18),
                SizedBox(width: 12),
                Text('Delete Transaction',
                    style: TextStyle(
                        color: Color(0xFFEF4444),
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CreditCardSummaryCard extends StatelessWidget {
  final String balanceText;
  final bool isOwed;
  final VoidCallback onPayPressed;

  const _CreditCardSummaryCard({
    super.key,
    required this.balanceText,
    required this.isOwed,
    required this.onPayPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SpenteeCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      backgroundColor: const Color(0xFF0B1424),
      border: Border.all(
        color: const Color(0xFF42347A).withValues(alpha: 0.7),
        width: 1.2,
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFF1A1633),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFF42347A).withValues(alpha: 0.6),
              ),
            ),
            child: const Icon(
              Icons.credit_card_rounded,
              color: Color(0xFFB388FF),
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Credit Card Balance',
                  style: TextStyle(
                    color: AppTheme.textGrey,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    balanceText,
                    key: const ValueKey('home_credit_card_balance_text'),
                    style: TextStyle(
                      color: isOwed ? AppTheme.accentPink : Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton(
            key: const ValueKey('home_pay_credit_card_button'),
            onPressed: onPayPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryMint,
              foregroundColor: const Color(0xFF030B0C),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
            child: const Text(
              'Pay credit card',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PayCreditCardSheet extends StatefulWidget {
  final AppState appState;

  const _PayCreditCardSheet({required this.appState});

  @override
  State<_PayCreditCardSheet> createState() => _PayCreditCardSheetState();
}

class _PayCreditCardSheetState extends State<_PayCreditCardSheet> {
  late final TextEditingController _amountController;
  String _selectedAccount = AppState.cashAndBankAccounts.first;
  String? _errorText;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    final owed = widget.appState.creditCardBalance < 0
        ? widget.appState.creditCardBalance.abs()
        : 0.0;
    _amountController = TextEditingController(
      text: owed > 0 ? AmountValidation.formatEditableAmount(owed) : '',
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final validation = AmountValidation.parseAndValidate(
      _amountController.text,
      currency: widget.appState.selectedCurrency,
    );
    if (!validation.isValid || validation.amount == null) {
      setState(() {
        _errorText = validation.errorMessage ?? 'Enter a valid payment amount.';
      });
      return;
    }

    final amount = validation.amount!;
    if (!widget.appState.canAffordCreditCardPayment(amount)) {
      final availStr = AppCurrencies.formatAmount(
        widget.appState.cashAndBankBalance,
        currency: widget.appState.selectedCurrency,
      );
      setState(() {
        _errorText = 'Insufficient available balance ($availStr).';
      });
      return;
    }

    setState(() {
      _errorText = null;
      _isSubmitting = true;
    });

    final ok = await widget.appState.payCreditCard(
      amount: amount,
      fromAccount: _selectedAccount,
    );

    if (!mounted) return;
    if (!ok) {
      setState(() {
        _isSubmitting = false;
        _errorText = 'Unable to record credit card payment.';
      });
      return;
    }

    final paidStr = AppCurrencies.formatAmount(
      amount,
      currency: widget.appState.selectedCurrency,
    );
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF0D2526),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: AppTheme.primaryMint,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Paid $paidStr toward Credit Card from $_selectedAccount.',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.appState.selectedCurrency;
    final cardBalStr = AppCurrencies.formatAmount(
      widget.appState.creditCardBalance,
      currency: currency,
    );
    final cashBankStr = AppCurrencies.formatAmount(
      widget.appState.cashAndBankBalance,
      currency: currency,
    );
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + bottomInset),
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
            const SizedBox(height: 18),
            const Text(
              'Pay credit card',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Credit card balance: $cardBalStr • Available balance: $cashBankStr',
              style: const TextStyle(
                color: Color(0xFF88A8B6),
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Payment Amount',
              style: TextStyle(
                color: Color(0xFF9EB5C0),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('pay_credit_card_amount_input'),
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: const [
                AmountTextInputFormatter(),
              ],
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
              decoration: InputDecoration(
                prefixText: '${currency.symbol} ',
                prefixStyle: const TextStyle(
                  color: AppTheme.primaryMint,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
                hintText: '0',
                hintStyle: const TextStyle(color: Color(0xFF45626E)),
                filled: true,
                fillColor: const Color(0xFF0C1F26),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFF14353F)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFF14353F)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppTheme.primaryMint),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Pay From Account',
              style: TextStyle(
                color: Color(0xFF9EB5C0),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            ...AppState.cashAndBankAccounts.map((acc) {
              final isSelected = _selectedAccount == acc;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => _selectedAccount = acc),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppTheme.primaryMint.withValues(alpha: 0.12)
                          : const Color(0xFF0C1F26),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected
                            ? AppTheme.primaryMint
                            : const Color(0xFF14353F),
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          acc.toLowerCase().contains('cash')
                              ? Icons.wallet_rounded
                              : Icons.account_balance_rounded,
                          color: isSelected
                              ? AppTheme.primaryMint
                              : AppTheme.textGrey,
                          size: 19,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            acc,
                            style: TextStyle(
                              color: isSelected
                                  ? Colors.white
                                  : const Color(0xFFCFDEE3),
                              fontSize: 13.5,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        if (isSelected)
                          const Icon(
                            Icons.check_circle_rounded,
                            color: AppTheme.primaryMint,
                            size: 18,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
            if (_errorText != null) ...[
              const SizedBox(height: 6),
              Text(
                _errorText!,
                style: const TextStyle(
                  color: AppTheme.accentPink,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('pay_credit_card_confirm_button'),
                onPressed: _isSubmitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryMint,
                  foregroundColor: const Color(0xFF030B0C),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: const Text(
                  'Confirm Payment',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Helper for the 3 action shortcut buttons.
class _ActionShortcutButton extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;

  const _ActionShortcutButton({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding:
            const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: iconColor.withValues(alpha: 0.25),
            width: 1,
          ),
        ),
        child: Column(
          children: [
            Icon(icon, color: iconColor, size: 26),
            const SizedBox(height: 8),
            SizedBox(
              height: 28,
              child: Center(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFD6E2F0),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Helper for theme selection modal.
class GestureMapOption extends StatelessWidget {
  final String name;
  final String? imagePath;
  final Color? color;
  final IconData? icon;
  final bool isSelected;
  final VoidCallback onTap;

  const GestureMapOption({
    super.key,
    required this.name,
    this.imagePath,
    this.color,
    this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeColor = color ?? AppTheme.primaryMint;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor.withValues(alpha: 0.15)
              : AppTheme.bgSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected ? activeColor : const Color(0xFF14333F),
            width: 2,
          ),
        ),
        child: Column(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: activeColor.withValues(alpha: 0.2),
                border: Border.all(
                  color: isSelected ? activeColor : activeColor.withValues(alpha: 0.5),
                  width: 2,
                ),
              ),
              child: Center(
                child: Icon(
                  icon ?? Icons.palette_rounded,
                  color: activeColor,
                  size: 26,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              name,
              style: TextStyle(
                color: isSelected ? activeColor : Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviousMonthSummaryStrip extends StatelessWidget {
  final MonthlyBudgetSummary summary;
  final VoidCallback onTap;

  const _PreviousMonthSummaryStrip({
    super.key,
    required this.summary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final currency = AppStateScope.of(context).selectedCurrency;
    final Color accentColor;
    final String summaryText;
    switch (summary.outcome) {
      case MonthlyBudgetOutcome.underBudget:
        accentColor = AppTheme.primaryMint;
        summaryText =
            'Saved ${Budget.formatRupees(summary.budgetSavings, currency: currency)} under budget';
        break;
      case MonthlyBudgetOutcome.overBudget:
        accentColor = AppTheme.accentPink;
        summaryText =
            'Exceeded budget by ${Budget.formatRupees(summary.overspentAmount, currency: currency)}';
        break;
      case MonthlyBudgetOutcome.exactBudget:
        accentColor = AppTheme.accentCyan;
        summaryText =
            'Used full ${Budget.formatRupees(summary.totalBudget, currency: currency)} budget';
        break;
    }

    return SpenteeCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      borderRadius: 16,
      backgroundColor: const Color(0xFF081D24),
      border: Border.all(
        color: accentColor.withValues(alpha: 0.3),
        width: 1,
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.history_rounded, color: accentColor, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${Budget.monthYearLabel(summary.year, summary.month)} Summary',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  summaryText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: accentColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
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
          const SizedBox(width: 4),
          const Icon(
            Icons.arrow_forward_ios_rounded,
            color: AppTheme.textGrey,
            size: 12,
          ),
        ],
      ),
    );
  }
}
