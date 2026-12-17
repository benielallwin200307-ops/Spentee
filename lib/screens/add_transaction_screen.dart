import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../models/transaction.dart';
import '../models/category_model.dart';
import '../state/app_state.dart';
import 'lent_borrowed_screen.dart';
import 'category_management_screen.dart';
import '../utils/date_restriction.dart';
import '../utils/amount_validation.dart';
import '../widgets/spentee_loading.dart';
import '../widgets/insufficient_balance_dialog.dart';
import '../services/transaction_sound_service.dart';

/// Screen 8 — Redesigned Add Transaction Screen
/// Matches the reference UI with custom numeric keypad, category/date/note cards,
/// transaction type switcher, and persistent saving with full financial integrity.
class AddTransactionScreen extends StatefulWidget {
  final TransactionType initialType;

  const AddTransactionScreen({
    super.key,
    this.initialType = TransactionType.expense,
  });

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  late TransactionType _selectedType;
  String _amountStr = '0';
  DateTime _selectedDate = DateTime.now();
  CategoryItem? _selectedCategory;
  String _note = '';
  bool _isSaving = false;

  String _sourceAccount = AppState.cashAndBankAccounts.first;
  String _destinationAccount = AppState.cashAndBankAccounts.first;
  String? _expensePaymentMethod;

  static final List<CategoryItem> _transferCategories = [
    CategoryItem(
      id: 'cat_own_account_transfer',
      name: 'Own Account Transfer',
      isExpense: false,
      isCustom: false,
      icon: Icons.swap_horiz_rounded,
      color: AppTheme.accentBlue,
    ),
    CategoryItem(
      id: 'cat_gold_investment',
      name: 'Gold Investment',
      isExpense: false,
      isCustom: false,
      icon: Icons.monetization_on_rounded,
      color: AppTheme.accentAmber,
    ),
    CategoryItem(
      id: 'cat_mutual_fund_sip',
      name: 'Mutual Fund / SIP',
      isExpense: false,
      isCustom: false,
      icon: Icons.auto_graph_rounded,
      color: AppTheme.accentCyan,
    ),
    CategoryItem(
      id: 'cat_stocks_etfs',
      name: 'Stocks & ETFs',
      isExpense: false,
      isCustom: false,
      icon: Icons.trending_up_rounded,
      color: AppTheme.primaryMint,
    ),
    CategoryItem(
      id: 'cat_savings_deposits',
      name: 'Savings & Deposits',
      isExpense: false,
      isCustom: false,
      icon: Icons.savings_rounded,
      color: AppTheme.primaryMint,
    ),
    CategoryItem(
      id: 'cat_retirement_investments',
      name: 'Retirement Investments',
      isExpense: false,
      isCustom: false,
      icon: Icons.shield_rounded,
      color: AppTheme.accentPurple,
    ),
    CategoryItem(
      id: 'cat_other_investment',
      name: 'Other Investment',
      isExpense: false,
      isCustom: false,
      icon: Icons.account_balance_wallet_rounded,
      color: AppTheme.textGrey,
    ),
    // Historical categories preserved for backward compatibility
    CategoryItem(
      id: 'cat_bank_transfer',
      name: 'Bank Transfer',
      isExpense: false,
      isCustom: false,
      icon: Icons.account_balance_rounded,
      color: AppTheme.accentBlue,
    ),
    CategoryItem(
      id: 'cat_savings_vault',
      name: 'Savings Vault',
      isExpense: false,
      isCustom: false,
      icon: Icons.lock_clock_rounded,
      color: AppTheme.primaryMint,
    ),
    CategoryItem(
      id: 'cat_wallet_transfer',
      name: 'Wallet Transfer',
      isExpense: false,
      isCustom: false,
      icon: Icons.wallet_rounded,
      color: AppTheme.accentCyan,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _selectedType = widget.initialType;
    TransactionSoundService.instance.prewarm();
  }

  List<CategoryItem> _categoriesForType(AppState appState) {
    switch (_selectedType) {
      case TransactionType.expense:
        return appState.customCategories.where((c) => c.isExpense).toList();
      case TransactionType.income:
        return appState.customCategories.where((c) => !c.isExpense).toList();
      case TransactionType.transfer:
        return _transferCategories;
      default:
        return appState.customCategories.where((c) => c.isExpense).toList();
    }
  }

  CategoryItem _resolveCategory(AppState appState) {
    final available = _categoriesForType(appState);
    if (available.isEmpty) {
      return CategoryItem(
        id: 'cat_others',
        name: 'Others',
        isExpense: _selectedType == TransactionType.expense,
        isCustom: false,
        icon: Icons.more_horiz_rounded,
        color: AppTheme.textGrey,
      );
    }
    if (_selectedCategory != null) {
      for (final c in available) {
        if (c.id == _selectedCategory!.id) {
          return c;
        }
      }
      final normSelected = _selectedCategory!.name.toLowerCase().trim();
      for (final c in available) {
        if (c.name.toLowerCase().trim() == normSelected) {
          return c;
        }
      }
    }
    return available.first;
  }

  void _onTypeSelected(TransactionType type) {
    if (_selectedType == type) return;
    setState(() {
      _selectedType = type;
      _selectedCategory = null;
    });
  }

  void _onKeypadTap(String value) {
    setState(() {
      _amountStr = AmountValidation.applyKeypadInput(_amountStr, value);
    });
  }

  String _formatDisplayDate(DateTime d) {
    const months = [
      '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${d.day} ${months[d.month]} ${d.year}';
  }

  void _showCategoryPicker(AppState appState) {
    final categories = _categoriesForType(appState);
    final activeCat = _resolveCategory(appState);

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0A181D),
      barrierColor: Colors.black.withValues(alpha: 0.7),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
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
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Select Category',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Row(
                      children: [
                        if (_selectedType != TransactionType.transfer)
                          GestureDetector(
                            onTap: () async {
                              Navigator.pop(ctx);
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const CategoryManagementScreen(),
                                ),
                              );
                              if (mounted) setState(() {});
                            },
                            child: Container(
                              margin: const EdgeInsets.only(right: 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppTheme.primaryMint
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: AppTheme.primaryMint
                                        .withValues(alpha: 0.4),
                                    width: 1),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.add_rounded,
                                      color: AppTheme.primaryMint, size: 14),
                                  SizedBox(width: 4),
                                  Text(
                                    'Manage',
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF112A32),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: const Color(0xFF1B424E), width: 1),
                          ),
                          child: Text(
                            _selectedType == TransactionType.expense
                                ? 'Expense'
                                : _selectedType == TransactionType.income
                                    ? 'Income'
                                    : 'Transfer',
                            style: const TextStyle(
                              color: AppTheme.primaryMint,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.45,
                  ),
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const BouncingScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      childAspectRatio: 1.05,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    itemCount: categories.length,
                    itemBuilder: (context, index) {
                      final cat = categories[index];
                      final isSelected = cat.name.toLowerCase().trim() ==
                          activeCat.name.toLowerCase().trim();

                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedCategory = cat;
                          });
                          Navigator.pop(ctx);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? cat.color.withValues(alpha: 0.18)
                                : const Color(0xFF081418),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isSelected
                                  ? cat.color
                                  : const Color(0xFF142E36),
                              width: isSelected ? 2 : 1,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: cat.color.withValues(alpha: 0.18),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(cat.icon,
                                    color: cat.color, size: 22),
                              ),
                              const SizedBox(height: 8),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: Text(
                                  cat.name,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isSelected
                                        ? Colors.white
                                        : AppTheme.textGrey,
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickDate() async {
    final picked = await DateRestriction.showRestrictedDatePicker(
      context,
      initialDate: _selectedDate,
      primaryColor: AppTheme.primaryMint,
      surfaceColor: const Color(0xFF0B1920),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  void _showNoteModal() {
    final controller = TextEditingController(text: _note);
    final quickEmojis = ['☕ Coffee', '🍔 Dining', '🛒 Shopping', '🚕 Travel', '🎬 Movie', '💡 Bills', '🎁 Gift', '💼 Work'];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0A181D),
      barrierColor: Colors.black.withValues(alpha: 0.7),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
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
              const Text(
                'Add Note',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Add an optional note or reminder for this transaction.',
                style: TextStyle(
                  color: AppTheme.textGrey,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF081418),
                  borderRadius: BorderRadius.circular(16),
                  border:
                      Border.all(color: const Color(0xFF16323B), width: 1.2),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: TextField(
                  controller: controller,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: 'e.g. Coffee with friends ☕',
                    hintStyle:
                        TextStyle(color: Color(0xFF556980), fontSize: 14),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: quickEmojis.map((tag) {
                  return GestureDetector(
                    onTap: () {
                      controller.text = tag;
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10242B),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: const Color(0xFF173842), width: 1),
                      ),
                      child: Text(
                        tag,
                        style: const TextStyle(
                          color: Color(0xFFB0C4CB),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _note = '';
                        });
                        Navigator.pop(ctx);
                      },
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF1B3B44)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text('Clear',
                          style: TextStyle(
                              color: Color(0xFF7E97A0),
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: () {
                        setState(() {
                          _note = controller.text.trim();
                        });
                        Navigator.pop(ctx);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryMint,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text(
                        'Save Note',
                        style: TextStyle(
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
        );
      },
    );
  }

  void _showExpensePaymentMethodPicker() {
    final options = <({String? value, String label, String subtitle, IconData icon, Color color})>[
      (
        value: null,
        label: 'Cash / Bank',
        subtitle: 'Deducts from your cash & bank balance',
        icon: Icons.account_balance_wallet_rounded,
        color: AppTheme.primaryMint,
      ),
      (
        value: Transaction.creditCardAccount,
        label: 'Credit card',
        subtitle: 'Adds to credit card amount owed',
        icon: Icons.credit_card_rounded,
        color: const Color(0xFFB388FF),
      ),
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF071319),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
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
                  'Select Payment Method',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 14),
                ...options.map((opt) {
                  final isSelected = _expensePaymentMethod == opt.value;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        setState(() {
                          _expensePaymentMethod = opt.value;
                        });
                        Navigator.pop(ctx);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 13),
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
                            Icon(opt.icon, color: opt.color, size: 20),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    opt.label,
                                    style: TextStyle(
                                      color: isSelected
                                          ? Colors.white
                                          : const Color(0xFFCFDEE3),
                                      fontSize: 14,
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    opt.subtitle,
                                    style: const TextStyle(
                                      color: Color(0xFF6C8C98),
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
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
              ],
            ),
          ),
        );
      },
    );
  }

  void _showAccountPicker(bool isSource) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF071319),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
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
                Text(
                  isSource ? 'Select Source Account' : 'Select Destination Account',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 14),
                ...AppState.cashAndBankAccounts.map((acc) {
                  final isSelected = isSource
                      ? _sourceAccount == acc
                      : _destinationAccount == acc;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        setState(() {
                          if (isSource) {
                            _sourceAccount = acc;
                          } else {
                            _destinationAccount = acc;
                          }
                        });
                        Navigator.pop(ctx);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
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
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                acc,
                                style: TextStyle(
                                  color: isSelected ? Colors.white : const Color(0xFFCFDEE3),
                                  fontSize: 14,
                                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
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
              ],
            ),
          ),
        );
      },
    );
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF2A101C),
        behavior: SnackBarBehavior.floating,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        content: Row(
          children: [
            const Icon(Icons.error_outline_rounded,
                color: AppTheme.accentPink, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onSave() async {
    if (_isSaving) return;

    final appState = AppStateScope.of(context);
    final activeCurrency = appState.selectedCurrency;
    final validation = AmountValidation.parseAndValidate(
      _amountStr,
      currency: activeCurrency,
    );
    if (!validation.isValid) {
      _showErrorSnackBar(
        validation.errorMessage ??
            'Please enter an amount greater than ${activeCurrency.symbol}0!',
      );
      return;
    }
    final parsedAmount = validation.amount!;

    if (DateRestriction.isFuture(_selectedDate)) {
      _showErrorSnackBar(
        'Transaction date cannot be in the future! Please select today or an earlier date.',
      );
      return;
    }

    final activeCat = _resolveCategory(appState);
    final isInvestment = _selectedType == TransactionType.transfer &&
        Transaction.isInvestmentCategory(activeCat.name);
    final isOwnAccount = _selectedType == TransactionType.transfer && !isInvestment;

    if (isOwnAccount && _sourceAccount == _destinationAccount) {
      _showErrorSnackBar('Source and destination accounts must be different!');
      return;
    }

    // Revalidate available balance immediately before saving for cash outflows (cash/bank expenses & investments)
    final isCreditCardExpense = _selectedType == TransactionType.expense &&
        appState.creditCardEnabled &&
        Transaction.isCreditCardAccountName(_expensePaymentMethod);
    final isCashOutflow =
        (_selectedType == TransactionType.expense && !isCreditCardExpense) ||
            isInvestment;
    if (isCashOutflow) {
      if (!appState.canAffordOutflow(parsedAmount)) {
        await InsufficientBalanceDialog.show(
          context,
          availableBalance: appState.availableBalance,
          expenseAmount: parsedAmount,
          amountLabel: isInvestment ? 'Investment Amount' : 'Expense Amount',
        );
        return;
      }
    }

    final typeLabel = _selectedType == TransactionType.expense
        ? 'Expense'
        : _selectedType == TransactionType.income
            ? 'Income'
            : (isInvestment ? 'Investment' : 'Transfer');

    if (validation.requiresConfirmation) {
      final confirmed = await AmountValidation.confirmLargeAmountIfNeeded(
        context,
        amount: parsedAmount,
        itemLabel: typeLabel.toLowerCase(),
      );
      if (!confirmed || !mounted) return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      final newTx = Transaction(
        id: 'tx_${DateTime.now().millisecondsSinceEpoch}',
        title: activeCat.name,
        amount: parsedAmount,
        type: _selectedType,
        category: activeCat.name,
        icon: activeCat.icon,
        categoryColor: activeCat.color,
        date: _selectedDate,
        note: _note.trim(),
        sourceAccount: _selectedType == TransactionType.transfer
            ? _sourceAccount
            : (_selectedType == TransactionType.expense &&
                    appState.creditCardEnabled
                ? _expensePaymentMethod
                : null),
        destinationAccount: isOwnAccount ? _destinationAccount : null,
      );

      // Persist to database/storage with atomic balance validation
      final saved = await appState.addTransaction(newTx, enforceBalanceValidation: true);
      if (!saved) {
        if (!mounted) return;
        setState(() {
          _isSaving = false;
        });
        if (isCashOutflow && !appState.canAffordOutflow(parsedAmount)) {
          await InsufficientBalanceDialog.show(
            context,
            availableBalance: appState.availableBalance,
            expenseAmount: parsedAmount,
            amountLabel: isInvestment ? 'Investment Amount' : 'Expense Amount',
          );
        } else {
          _showErrorSnackBar('Unable to save transaction. Please check the entered details.');
        }
        return;
      }

      if (!mounted) return;

      setState(() {
        _isSaving = false;
      });

      TransactionSoundService.instance.playForSavedTransaction(
        _selectedType,
        enabled: appState.transactionSoundsEnabled,
      );

      final displayTypeLabel = _selectedType == TransactionType.expense
          ? 'Expense'
          : _selectedType == TransactionType.income
              ? 'Income'
              : 'Transfer';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF0D2526),
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded,
                  color: AppTheme.primaryMint, size: 20),
              const SizedBox(width: 10),
              Text(
                'Saved ${activeCurrency.symbol}${activeCurrency.defaultSpaceAfterSymbol ? ' ' : ''}${parsedAmount.toStringAsFixed(parsedAmount.truncateToDouble() == parsedAmount ? 0 : 2)} $displayTypeLabel!',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      );

      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF2A101C),
            behavior: SnackBarBehavior.floating,
            content: Text(
              'Failed to save transaction: $e',
              style: const TextStyle(color: Colors.white),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = MascotThemeData.of(context);
    final appState = AppStateScope.of(context);
    final activeCat = _resolveCategory(appState);
    return Scaffold(
      backgroundColor: const Color(0xFF040A0F),
      body: Stack(
        children: [
          // Ambient soft glow in top-right corner
          Positioned(
            top: -60,
            right: -60,
            child: IgnorePointer(
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      theme.primaryAccent.withValues(alpha: 0.08),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Ambient soft glow in bottom-left corner
          Positioned(
            bottom: -80,
            left: -80,
            child: IgnorePointer(
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF004D40).withValues(alpha: 0.12),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ─── Header: Back Button + Title + Subtitle ───────────────
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        GestureDetector(
                          onTap: () => Navigator.of(context).pop(),
                          child: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF0B191E),
                              border: Border.all(
                                color: const Color(0xFF163238),
                                width: 1.2,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.chevron_left_rounded,
                              color: Colors.white,
                              size: 26,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RichText(
                                text: TextSpan(
                                  children: [
                                    const TextSpan(
                                      text: 'Add ',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                    TextSpan(
                                      text: 'Transaction',
                                      style: TextStyle(
                                        color: theme.primaryAccent,
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                'Track every rupee. Build a better you.',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Color(0xFF7E97A0),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),

                    // ─── Transaction Type Selector ───────────────────────────
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF07171C),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFF112D34),
                          width: 1.2,
                        ),
                      ),
                      child: Row(
                        children: [
                          _buildTypeTab(
                            label: 'Expense',
                            icon: Icons.restaurant_rounded,
                            type: TransactionType.expense,
                          ),
                          _buildTypeTab(
                            label: 'Income',
                            icon: Icons.south_rounded,
                            type: TransactionType.income,
                          ),
                          _buildTypeTab(
                            label: 'Transfer',
                            icon: Icons.sync_alt_rounded,
                            type: TransactionType.transfer,
                          ),
                        ],
                      ),
                    ),

                    if (_selectedType == TransactionType.transfer) ...[
                      const SizedBox(height: 10),
                      GestureDetector(
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const LentBorrowedScreen(),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0A222B),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFF133C47)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.handshake_rounded, size: 14, color: AppTheme.primaryMint),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Tracking money lent or borrowed? Open Lent & Borrowed',
                                  style: TextStyle(
                                    color: Color(0xFFBDE0EA),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded, size: 16, color: AppTheme.primaryMint),
                            ],
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // ─── Amount Display Card ─────────────────────────────────
                    Container(
                      width: double.infinity,
                      height: 112,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF0C242A),
                            Color(0xFF07181D),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: const Color(0xFF153F47),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.3),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // Rupee circular badge
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF0D2A30),
                                border: Border.all(
                                  color: const Color(0xFF194C53),
                                  width: 1,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  appState.currencySymbol,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            // Amount text with scaling
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _amountStr,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 48,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: -1,
                                      ),
                                    ),
                                    // Mascot accent cursor
                                    Container(
                                      width: 3,
                                      height: 44,
                                      margin: const EdgeInsets.only(left: 4),
                                      decoration: BoxDecoration(
                                        color: theme.primaryAccent,
                                        borderRadius:
                                            BorderRadius.circular(2),
                                        boxShadow: [
                                          BoxShadow(
                                            color: theme.primaryAccent
                                                .withValues(alpha: 0.8),
                                            blurRadius: 6,
                                            spreadRadius: 1,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // ─── Custom Numeric Keypad ───────────────────────────────
                    Column(
                      children: [
                        _buildKeypadRow(['1', '2', '3']),
                        const SizedBox(height: 10),
                        _buildKeypadRow(['4', '5', '6']),
                        const SizedBox(height: 10),
                        _buildKeypadRow(['7', '8', '9']),
                        const SizedBox(height: 10),
                        _buildKeypadRow(['.', '0', 'backspace']),
                      ],
                    ),

                    const SizedBox(height: 18),

                    // ─── Transaction Detail Rows (Category, Date, Note) ──────
                    // Row 1: Category
                    _buildDetailCard(
                      icon: activeCat.icon,
                      iconColor: activeCat.color,
                      badgeBgColor: activeCat.color.withValues(alpha: 0.16),
                      badgeBorderColor: activeCat.color.withValues(alpha: 0.35),
                      label: 'Category',
                      value: activeCat.name,
                      onTap: () => _showCategoryPicker(appState),
                    ),

                    if (_selectedType == TransactionType.expense &&
                        appState.creditCardEnabled) ...[
                      const SizedBox(height: 10),
                      _buildDetailCard(
                        icon: Transaction.isCreditCardAccountName(
                                _expensePaymentMethod)
                            ? Icons.credit_card_rounded
                            : Icons.account_balance_wallet_rounded,
                        iconColor: Transaction.isCreditCardAccountName(
                                _expensePaymentMethod)
                            ? const Color(0xFFB388FF)
                            : AppTheme.primaryMint,
                        badgeBgColor: Transaction.isCreditCardAccountName(
                                _expensePaymentMethod)
                            ? const Color(0xFF1A1633)
                            : const Color(0xFF0A2B26),
                        badgeBorderColor: Transaction.isCreditCardAccountName(
                                _expensePaymentMethod)
                            ? const Color(0xFF42347A)
                            : const Color(0xFF145247),
                        label: 'Payment Method',
                        value: Transaction.isCreditCardAccountName(
                                _expensePaymentMethod)
                            ? 'Credit card'
                            : (_expensePaymentMethod ?? 'Cash / Bank'),
                        onTap: _showExpensePaymentMethodPicker,
                      ),
                    ],

                    if (_selectedType == TransactionType.transfer) ...[
                      const SizedBox(height: 10),
                      _buildDetailCard(
                        icon: Icons.account_balance_wallet_rounded,
                        iconColor: const Color(0xFF00E5FF),
                        badgeBgColor: const Color(0xFF0F2B33),
                        badgeBorderColor: const Color(0xFF144D59),
                        label: 'From Account',
                        value: _sourceAccount,
                        onTap: () => _showAccountPicker(true),
                      ),
                      if (!Transaction.isInvestmentCategory(activeCat.name)) ...[
                        const SizedBox(height: 10),
                        _buildDetailCard(
                          icon: Icons.account_balance_rounded,
                          iconColor: const Color(0xFF2979FF),
                          badgeBgColor: const Color(0xFF0B1F33),
                          badgeBorderColor: const Color(0xFF173D66),
                          label: 'To Account',
                          value: _destinationAccount,
                          onTap: () => _showAccountPicker(false),
                        ),
                      ],
                    ],

                    const SizedBox(height: 10),

                    // Row 2: Date
                    _buildDetailCard(
                      icon: Icons.calendar_today_rounded,
                      iconColor: const Color(0xFF00E5FF),
                      badgeBgColor: const Color(0xFF0F2B33),
                      badgeBorderColor: const Color(0xFF144D59),
                      label: 'Date',
                      value: _formatDisplayDate(_selectedDate),
                      onTap: _pickDate,
                    ),

                    const SizedBox(height: 10),

                    // Row 3: Note
                    _buildDetailCard(
                      icon: Icons.description_rounded,
                      iconColor: const Color(0xFFB388FF),
                      badgeBgColor: const Color(0xFF26163A),
                      badgeBorderColor: const Color(0xFF4C2775),
                      label: 'Note',
                      value: _note.isNotEmpty ? _note : 'Add note (optional)',
                      onTap: _showNoteModal,
                    ),

                    const SizedBox(height: 22),

                    // ─── Save Button ─────────────────────────────────────────
                    GestureDetector(
                      onTap: _isSaving ? null : _onSave,
                      child: Container(
                        width: double.infinity,
                        height: 58,
                        decoration: BoxDecoration(
                          color: theme.primaryAccent,
                          borderRadius: BorderRadius.circular(30),
                          boxShadow: [
                            BoxShadow(
                              color: theme.primaryAccent
                                  .withValues(alpha: 0.45),
                              blurRadius: 18,
                              spreadRadius: 1,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (_isSaving)
                              const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SpenteeLoading.inline(
                                    size: 20,
                                    color: Color(0xFF04190F),
                                  ),
                                  SizedBox(width: 10),
                                  Text(
                                    'Saving...',
                                    style: TextStyle(
                                      color: Color(0xFF04190F),
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              )
                            else
                              const Text(
                                'Save',
                                style: TextStyle(
                                  color: Color(0xFF04190F),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            if (!_isSaving)
                              Positioned(
                                right: 10,
                                child: Container(
                                  width: 42,
                                  height: 42,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(0xFF062315),
                                  ),
                                  child: const Icon(
                                    Icons.arrow_forward_rounded,
                                    color: AppTheme.primaryMint,
                                    size: 22,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Helper to build segmented tabs for Expense / Income / Transfer
  Widget _buildTypeTab({
    required String label,
    required IconData icon,
    required TransactionType type,
  }) {
    final theme = MascotThemeData.of(context);
    final isSelected = _selectedType == type;

    return Expanded(
      child: GestureDetector(
        onTap: () => _onTypeSelected(type),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? theme.primaryAccent : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: theme.primaryAccent.withValues(alpha: 0.35),
                      blurRadius: 10,
                      spreadRadius: 0,
                    ),
                  ]
                : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: isSelected
                        ? const Color(0xFF051C11)
                        : const Color(0xFF7E97A0),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: TextStyle(
                      color: isSelected
                          ? const Color(0xFF051C11)
                          : const Color(0xFF7E97A0),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Helper to build a single row of numeric keypad buttons
  Widget _buildKeypadRow(List<String> keys) {
    return Row(
      children: keys.map((key) {
        final isBackspace = key == 'backspace';

        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => _onKeypadTap(key),
                splashColor: AppTheme.primaryMint.withValues(alpha: 0.15),
                highlightColor: AppTheme.primaryMint.withValues(alpha: 0.08),
                child: Container(
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A191E),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFF132D35),
                      width: 1,
                    ),
                  ),
                  child: isBackspace
                      ? const Icon(
                          Icons.backspace_outlined,
                          color: Colors.white,
                          size: 21,
                        )
                      : Text(
                          key,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 23,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  /// Helper to build a detail card row (Category, Date, Note)
  Widget _buildDetailCard({
    required IconData icon,
    required Color iconColor,
    required Color badgeBgColor,
    required Color badgeBorderColor,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        splashColor: AppTheme.primaryMint.withValues(alpha: 0.08),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF0A181D),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: const Color(0xFF143038),
              width: 1.1,
            ),
          ),
          child: Row(
            children: [
              // Colored icon badge
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: badgeBgColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: badgeBorderColor,
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: iconColor, size: 24),
              ),
              const SizedBox(width: 14),
              // Label & Value
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        color: Color(0xFF7E97A0),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF7E97A0),
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
