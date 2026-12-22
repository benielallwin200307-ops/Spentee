import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/ad_consent_service.dart';
import '../services/app_tour_strings.dart';
import '../services/auth_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/amount_validation.dart';
import '../utils/app_currency.dart';
import 'about_screen.dart';
import 'budget_management_screen.dart';
import 'category_management_screen.dart';
import 'email_verification_screen.dart';
import 'help_support_screen.dart';
import 'lent_borrowed_screen.dart';
import 'reminders_screen.dart';
import 'splash_screen.dart';
import '../widgets/legal_dialogs.dart';
import '../widgets/spentee_loading.dart';

/// Screen 15 — Spentee Profile & Preferences Screen
class ProfileScreen extends StatelessWidget {
  final GlobalKey? manageBudgetTourKey;
  final GlobalKey? categoriesTourKey;
  final GlobalKey? openingBalanceTourKey;
  final VoidCallback? onReplayTour;

  const ProfileScreen({
    super.key,
    this.manageBudgetTourKey,
    this.categoriesTourKey,
    this.openingBalanceTourKey,
    this.onReplayTour,
  });

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final theme = MascotThemeData.of(context);
    final canPop = ModalRoute.of(context)?.canPop ?? false;

    return Scaffold(
      backgroundColor: const Color(0xFF030D11),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Top Header Row: Optional Back Button + Title + "Edit Profile" Pill Button
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (canPop) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 2, right: 10),
                      child: InkWell(
                        key: const ValueKey('profile_back_button'),
                        onTap: () => Navigator.of(context).pop(),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: const Color(0xFF071926),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0x2838BDF8),
                              width: 1,
                            ),
                          ),
                          child: const Icon(
                            Icons.arrow_back_ios_new_rounded,
                            color: Colors.white,
                            size: 16,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Profile',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Manage your account and preferences.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Color(0xFF7E9DAA),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => _showEditProfileModal(context, appState),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF041E1C),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: theme.primaryAccent,
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: theme.primaryAccent.withValues(alpha: 0.15),
                            blurRadius: 8,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.edit_rounded,
                            color: theme.primaryAccent,
                            size: 15,
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'Edit Profile',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 20),

              // 2. User Profile Card
              InkWell(
                onTap: () => _showEditProfileModal(context, appState),
                borderRadius: BorderRadius.circular(22),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: theme.cardGradient,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: theme.subtleBorder,
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: theme.primaryAccent.withValues(alpha: 0.1),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      // Mascot Avatar with glowing ring
                      Container(
                        width: 66,
                        height: 66,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.primaryAccent,
                            width: 2.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color:
                                  theme.primaryAccent.withValues(alpha: 0.35),
                              blurRadius: 14,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: Center(
                          child: Text(
                            appState.userName.isNotEmpty
                                ? appState.userName[0].toUpperCase()
                                : 'A',
                            style: TextStyle(
                              color: theme.primaryAccent,
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      // User Info
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    appState.userName.isNotEmpty
                                        ? appState.userName
                                        : (appState.isGuest
                                            ? 'Guest'
                                            : 'Spentee User'),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (appState.isGuest) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    key: const ValueKey('guest_account_badge'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0A2E33),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: const Color(0xFF00E5FF)
                                            .withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: const Text(
                                      'Guest account',
                                      style: TextStyle(
                                        color: Color(0xFF7CEEFF),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              appState.isGuest
                                  ? 'Guest session • Local & temporary device access'
                                  : (appState.userEmail.isNotEmpty
                                      ? appState.userEmail
                                      : 'Email not linked'),
                              style: const TextStyle(
                                color: Color(0xFF7E9DA9),
                                fontSize: 13,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: theme.primaryAccent,
                        size: 24,
                      ),
                    ],
                  ),
                ),
              ),

              if (appState.isGuest) ...[
                const SizedBox(height: 14),
                _GuestAccountCard(
                  onCreateAccount: () =>
                      _showCreateAccountForGuestSheet(context, appState),
                  onSignIn: () => _showSignInFromGuestSheet(context, appState),
                ),
              ],

              const SizedBox(height: 24),

              // 3. Section 1: Finance
              _SectionHeader(
                title: 'Finance',
                subtitle: 'Manage how you track your money',
              ),
              const SizedBox(height: 10),
              _GroupCard(
                children: [
                  _ProfileOptionTile(
                    key: manageBudgetTourKey,
                    icon: Icons.account_balance_wallet_rounded,
                    iconBg: const Color(0xFF08332A),
                    iconColor: AppTheme.primaryMint,
                    title: 'Manage Budget',
                    subtitle: 'Set budgets and track your goals',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const BudgetManagementScreen(),
                        ),
                      );
                    },
                  ),
                  const _CardDivider(),
                  _ProfileOptionTile(
                    key: categoriesTourKey,
                    icon: Icons.category_rounded,
                    iconBg: const Color(0xFF24163E),
                    iconColor: const Color(0xFFA855F7),
                    title: 'Categories',
                    subtitle: 'Manage your transaction categories',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const CategoryManagementScreen(),
                        ),
                      );
                    },
                  ),
                  const _CardDivider(),
                  _ProfileOptionTile(
                    icon: Icons.handshake_rounded,
                    iconBg: const Color(0xFF0D323A),
                    iconColor: const Color(0xFF00E5FF),
                    title: 'Lent & Borrowed',
                    subtitle: 'Track loans, repayments & funny reminders',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const LentBorrowedScreen(),
                        ),
                      );
                    },
                  ),
                  const _CardDivider(),
                  _ProfileOptionTile(
                    key: openingBalanceTourKey,
                    icon: Icons.savings_rounded,
                    iconBg: const Color(0xFF082E26),
                    iconColor: AppTheme.primaryMint,
                    title: 'Opening Balance',
                    subtitle: 'Starting cash baseline before logged transactions',
                    trailingText: AmountValidation.formatIndianRupees(
                      appState.openingBalance,
                      currency: appState.selectedCurrency,
                    ),
                    trailingTextColor: AppTheme.primaryMint,
                    onTap: () => _showOpeningBalanceSheet(context, appState),
                  ),
                  const _CardDivider(),
                  _ProfileOptionTile(
                    key: const ValueKey('profile_app_currency_tile'),
                    icon: Icons.currency_exchange_rounded,
                    iconBg: const Color(0xFF0A2A33),
                    iconColor: const Color(0xFF00E5FF),
                    title: 'App currency',
                    subtitle: 'Choose the display currency used across Spentee',
                    trailingText: appState.selectedCurrency.badgeLabel,
                    trailingTextColor: AppTheme.primaryMint,
                    onTap: () => _showCurrencySheet(context, appState),
                  ),
                  const _CardDivider(),
                  _ProfileOptionTile(
                    key: const ValueKey('profile_credit_card_tile'),
                    icon: Icons.credit_card_rounded,
                    iconBg: const Color(0xFF1A1633),
                    iconColor: const Color(0xFFB388FF),
                    title: 'I use a credit card.',
                    subtitle: 'Track card spending and the amount you owe.',
                    onTap: () => appState
                        .setCreditCardEnabled(!appState.creditCardEnabled),
                    trailing: Switch(
                      key: const ValueKey('profile_credit_card_switch'),
                      value: appState.creditCardEnabled,
                      activeThumbColor: const Color(0xFF030B0C),
                      activeTrackColor: AppTheme.primaryMint,
                      inactiveThumbColor: const Color(0xFF88A8B6),
                      inactiveTrackColor: const Color(0xFF0C2029),
                      onChanged: (val) => appState.setCreditCardEnabled(val),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // 4. Section 2: App Settings
              _SectionHeader(
                title: 'App Settings',
                subtitle: 'Personalize your Spentee experience',
              ),
              const SizedBox(height: 10),
              _GroupCard(
                children: [
                  _ProfileOptionTile(
                    icon: Icons.notifications_rounded,
                    iconBg: const Color(0xFF33220A),
                    iconColor: const Color(0xFFFFB300),
                    title: 'Reminders',
                    subtitle: 'Get notified and stay on track',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const RemindersScreen(),
                        ),
                      );
                    },
                  ),
                  const _CardDivider(),
                  _ProfileOptionTile(
                    icon: Icons.language_rounded,
                    iconBg: const Color(0xFF072B36),
                    iconColor: const Color(0xFF00E5FF),
                    title: 'Roast Language',
                    subtitle: 'Choose your preferred language for AI roasts.',
                    trailingText: appState.selectedLanguage,
                    trailingTextColor: AppTheme.primaryMint,
                    onTap: () => _showLanguageSheet(context, appState),
                  ),
                  const _CardDivider(),
                  _ProfileOptionTile(
                    key: const ValueKey('profile_transaction_sounds_tile'),
                    icon: Icons.volume_up_rounded,
                    iconBg: const Color(0xFF0A2A33),
                    iconColor: AppTheme.primaryMint,
                    title: 'Transaction sounds',
                    subtitle: 'Play confirmation tones after saving income or expenses',
                    onTap: () => appState.setTransactionSoundsEnabled(
                      !appState.transactionSoundsEnabled,
                    ),
                    trailing: Switch(
                      key: const ValueKey('profile_transaction_sounds_switch'),
                      value: appState.transactionSoundsEnabled,
                      activeThumbColor: const Color(0xFF030B0C),
                      activeTrackColor: AppTheme.primaryMint,
                      inactiveThumbColor: const Color(0xFF88A8B6),
                      inactiveTrackColor: const Color(0xFF0C2029),
                      onChanged: (val) =>
                          appState.setTransactionSoundsEnabled(val),
                    ),
                  ),
                  const _CardDivider(),
                  _ProfileOptionTile(
                    key: const ValueKey('profile_snow_effect_tile'),
                    icon: Icons.ac_unit_rounded,
                    iconBg: const Color(0xFF0A2436),
                    iconColor: const Color(0xFF80D8FF),
                    title: 'Snow effect',
                    subtitle: 'Subtle seasonal snowfall across screens',
                    onTap: () => appState
                        .setSnowEffectEnabled(!appState.snowEffectEnabled),
                    trailing: Switch(
                      key: const ValueKey('profile_snow_effect_switch'),
                      value: appState.snowEffectEnabled,
                      activeThumbColor: const Color(0xFF030B0C),
                      activeTrackColor: AppTheme.primaryMint,
                      inactiveThumbColor: const Color(0xFF88A8B6),
                      inactiveTrackColor: const Color(0xFF0C2029),
                      onChanged: (val) => appState.setSnowEffectEnabled(val),
                    ),
                  ),
                  const _CardDivider(),
                  _ProfileOptionTile(
                    icon: Icons.shield_outlined,
                    iconBg: const Color(0xFF072E25),
                    iconColor: AppTheme.primaryMint,
                    title: 'AI Data Access Consent',
                    subtitle:
                        'Allow Spentee AI to read on-device summaries on request.',
                    trailingText:
                        appState.userConsentedToDataAnalysis ? 'Allowed' : 'Paused',
                    trailingTextColor: appState.userConsentedToDataAnalysis
                        ? AppTheme.primaryMint
                        : AppTheme.textGrey,
                    onTap: () {
                      final next = !appState.userConsentedToDataAnalysis;
                      appState.setConsentForAnalysis(next);
                      final messenger = ScaffoldMessenger.of(context);
                      messenger.clearSnackBars();
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            next
                                ? 'AI financial data access enabled.'
                                : 'AI financial data access paused.',
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                  ListenableBuilder(
                    listenable: AdConsentService.instance,
                    builder: (context, _) {
                      if (!AdConsentService.instance.isPrivacyOptionsRequired) {
                        return const SizedBox.shrink();
                      }
                      return Column(
                        children: [
                          const _CardDivider(),
                          _ProfileOptionTile(
                            key: const ValueKey('ad_privacy_settings_tile'),
                            icon: Icons.privacy_tip_outlined,
                            iconBg: const Color(0xFF072B36),
                            iconColor: const Color(0xFF00E5FF),
                            title: 'Ad Privacy Settings',
                            subtitle:
                                'Manage your personalized ad consent choices.',
                            onTap: () async {
                              final errorMsg = await AdConsentService.instance
                                  .showPrivacyOptionsForm();
                              if (!context.mounted) return;
                              if (errorMsg != null && errorMsg.isNotEmpty) {
                                final messenger = ScaffoldMessenger.of(context);
                                messenger.clearSnackBars();
                                messenger.showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Unable to open ad privacy settings right now. Please try again later.',
                                    ),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // 5. Section 3: Support
              _SectionHeader(
                title: 'Support',
                subtitle: "We're here to help",
              ),
              const SizedBox(height: 10),
              _GroupCard(
                children: [
                  _ProfileOptionTile(
                    icon: Icons.help_rounded,
                    iconBg: const Color(0xFF2E270A),
                    iconColor: const Color(0xFFFFD600),
                    title: 'Help & Support',
                    subtitle: 'FAQs, contact support and more',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const HelpSupportScreen(),
                        ),
                      );
                    },
                  ),
                  const _CardDivider(),
                  _ProfileOptionTile(
                    key: const ValueKey('profile_replay_tour_tile'),
                    icon: Icons.explore_rounded,
                    iconBg: const Color(0xFF072B36),
                    iconColor: AppTheme.primaryMint,
                    title: AppTourStrings.replayTitle,
                    subtitle: AppTourStrings.replaySubtitle,
                    onTap: () {
                      if (onReplayTour != null) {
                        onReplayTour!();
                      } else {
                        appState.requestAppTourReplay();
                      }
                    },
                  ),
                  const _CardDivider(),
                  _ProfileOptionTile(
                    icon: Icons.info_rounded,
                    iconBg: const Color(0xFF13222B),
                    iconColor: const Color(0xFF88A8B4),
                    title: 'About Spentee',
                    subtitle: 'App version, terms and privacy',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AboutScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // 6. Section 4: Logout
              InkWell(
                onTap: () => _confirmLogout(context, appState),
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  decoration: BoxDecoration(
                    color: const Color(0xFF260D14),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: const Color(0xFFFF4D6D).withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.logout_rounded,
                        color: Color(0xFFFF4D6D),
                        size: 18,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Log Out',
                        style: TextStyle(
                          color: Color(0xFFFF4D6D),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // 7. Section 5: Delete Account
              InkWell(
                onTap: () => _confirmDeleteAccount(context, appState),
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1F080D),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: const Color(0xFFFF2E56).withValues(alpha: 0.4),
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.delete_forever_rounded,
                        color: Color(0xFFFF2E56),
                        size: 19,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Delete Account',
                        style: TextStyle(
                          color: Color(0xFFFF2E56),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  // --- MODAL: Opening Balance ---
  void _showOpeningBalanceSheet(BuildContext context, AppState appState) {
    final amountController = TextEditingController(
      text: AmountValidation.formatEditableAmount(appState.openingBalance),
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
                'Opening Balance',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Set your starting cash balance without distorting income or expense totals.',
                style: TextStyle(color: Color(0xFF7A9BA8), fontSize: 13),
              ),
              const SizedBox(height: 18),
              Text(
                'Opening Amount (${appState.currencySymbol})',
                style: const TextStyle(
                  color: Color(0xFF90B0BC),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [AmountTextInputFormatter()],
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: const Color(0xFF061418),
                  hintText: '0',
                  hintStyle: const TextStyle(color: Color(0xFF4C6B77)),
                  prefixText: '${appState.currencySymbol} ',
                  prefixStyle: const TextStyle(
                    color: AppTheme.primaryMint,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFF143540)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppTheme.primaryMint),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final nav = Navigator.of(ctx);
                    final validation = AmountValidation.parseAndValidate(
                      amountController.text,
                      allowZero: true,
                      historicalAllowedAmount: appState.openingBalance,
                      currency: appState.selectedCurrency,
                    );
                    if (!validation.isValid) {
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            validation.errorMessage ??
                                'Please enter a valid amount.',
                          ),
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
                        itemLabel: 'opening balance',
                        historicalAllowedAmount: appState.openingBalance,
                        currency: appState.selectedCurrency,
                      );
                      if (!confirmed || !ctx.mounted) return;
                    }

                    final ok = await appState.setOpeningBalance(parsed);
                    if (ok && ctx.mounted) {
                      nav.pop();
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Opening balance updated to ${AmountValidation.formatIndianRupees(parsed, currency: appState.selectedCurrency)}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          backgroundColor: const Color(0xFF092E27),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryMint,
                    foregroundColor: const Color(0xFF03161C),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Save Opening Balance',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // --- MODAL: Edit Profile ---
  void _showEditProfileModal(BuildContext context, AppState appState) {
    final nameController = TextEditingController(text: appState.userName);
    String? nameError;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0A181D),
      barrierColor: Colors.black.withValues(alpha: 0.7),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) => Padding(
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
                'Edit Profile',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Update your display name across Spentee.',
                style: TextStyle(color: Color(0xFF7A9BA8), fontSize: 13),
              ),
              const SizedBox(height: 20),
              const Text(
                'Full Name',
                style: TextStyle(
                  color: Color(0xFF90B0BC),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: nameController,
                autofocus: false,
                maxLength: 120,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) {
                  if (nameError != null) {
                    setModalState(() => nameError = null);
                  }
                },
                style: const TextStyle(color: Colors.white, fontSize: 15),
                decoration: InputDecoration(
                  counterText: '',
                  errorText: nameError,
                  errorStyle: const TextStyle(color: AppTheme.accentPink),
                  filled: true,
                  fillColor: const Color(0xFF061418),
                  hintText: 'Enter your name',
                  hintStyle: const TextStyle(color: Color(0xFF4C6B77)),
                  prefixIcon: const Icon(
                    Icons.person_outline_rounded,
                    color: AppTheme.primaryMint,
                    size: 20,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFF143540)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppTheme.primaryMint),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Email Address (Linked Account)',
                style: TextStyle(
                  color: Color(0xFF90B0BC),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFF041014),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF0F262F)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.mail_outline_rounded,
                      color: Color(0xFF5B7D8A),
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        appState.isGuest
                            ? 'Guest account (create an account to link email)'
                            : (appState.userEmail.isNotEmpty
                                ? appState.userEmail
                                : 'Email not linked'),
                        style: const TextStyle(
                          color: Color(0xFF829FA8),
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.lock_rounded,
                      color: Color(0xFF4B6974),
                      size: 16,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () async {
                    final newName = nameController.text.trim();
                    if (newName.isEmpty) {
                      setModalState(() {
                        nameError = 'Please enter your display name.';
                      });
                      return;
                    }
                    await appState.updateUserName(newName);
                    if (context.mounted) {
                      Navigator.pop(ctx);
                      final messenger = ScaffoldMessenger.of(context);
                      messenger.clearSnackBars();
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            'Profile updated to "$newName" ✨',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          backgroundColor: const Color(0xFF092E27),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryMint,
                    foregroundColor: const Color(0xFF03161C),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Save Changes',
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
      },
    );
  }

  // --- MODAL: Language ---
  void _showLanguageSheet(BuildContext context, AppState appState) {
    final languages = [
      {'code': 'English', 'native': 'English'},
      {'code': 'Hindi', 'native': 'हिंदी (Hindi)'},
      {'code': 'Telugu', 'native': 'తెలుగు (Telugu)'},
      {'code': 'Tamil', 'native': 'தமிழ் (Tamil)'},
      {'code': 'Kannada', 'native': 'ಕನ್ನಡ (Kannada)'},
      {'code': 'Malayalam', 'native': 'മലയാളം (Malayalam)'},
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0A181D),
      barrierColor: Colors.black.withValues(alpha: 0.7),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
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
                  'Choose Roast Language',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 14),
                ...languages.map((lang) {
                  final code = lang['code']!;
                  final isSelected = appState.selectedLanguage == code;
                  return InkWell(
                    onTap: () {
                      appState.setSelectedLanguage(code);
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Roast language updated to $code'),
                          backgroundColor: const Color(0xFF092E27),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFF082B24)
                            : const Color(0xFF06151B),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSelected
                              ? AppTheme.primaryMint
                              : const Color(0xFF122C38),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              lang['native']!,
                              style: TextStyle(
                                color: isSelected
                                    ? AppTheme.primaryMint
                                    : Colors.white,
                                fontSize: 15,
                                fontWeight: isSelected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                          if (isSelected)
                            const Icon(
                              Icons.check_circle_rounded,
                              color: AppTheme.primaryMint,
                              size: 20,
                            ),
                        ],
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

  // --- MODAL: App Currency Picker ---
  void _showCurrencySheet(BuildContext context, AppState appState) {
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
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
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
                  'App currency',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Select the currency code and symbol shown across Spentee.',
                  style: TextStyle(color: Color(0xFF7A9BA8), fontSize: 13),
                ),
                const SizedBox(height: 14),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.55,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: AppCurrencies.supported.map((currency) {
                        final isSelected =
                            appState.currencyCode == currency.code;
                        return InkWell(
                          key: ValueKey('currency_option_${currency.code}'),
                          onTap: () {
                            appState.setCurrency(currency.code);
                            Navigator.pop(ctx);
                            final messenger = ScaffoldMessenger.of(context);
                            messenger.clearSnackBars();
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'App currency updated to ${currency.badgeLabel}',
                                ),
                                backgroundColor: const Color(0xFF092E27),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF082B24)
                                  : const Color(0xFF06151B),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSelected
                                    ? AppTheme.primaryMint
                                    : const Color(0xFF122C38),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    currency.pickerLabel,
                                    style: TextStyle(
                                      color: isSelected
                                          ? AppTheme.primaryMint
                                          : Colors.white,
                                      fontSize: 14.5,
                                      fontWeight: isSelected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (isSelected)
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    color: AppTheme.primaryMint,
                                    size: 20,
                                  ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // --- LOGOUT CONFIRMATION ---
  void _confirmLogout(BuildContext context, AppState appState) {
    final isGuest = appState.isGuest;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF091C24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          isGuest ? 'End Guest Session?' : 'Log Out of Spentee?',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: Text(
          isGuest
              ? 'You are using a Guest account. Logging out without creating an account means you will not be able to recover this guest session later.'
              : 'Are you sure you want to log out? Your recorded transactions and financial budgets will remain safely stored on this device.',
          style: const TextStyle(color: Color(0xFF88A8B6), fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF88A8B6)),
            ),
          ),
          if (isGuest)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _showCreateAccountForGuestSheet(context, appState);
              },
              child: const Text(
                'Create account',
                style: TextStyle(
                  color: AppTheme.primaryMint,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await appState.logout();
              if (context.mounted) {
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const SplashScreen()),
                  (route) => false,
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF4D6D),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'Log Out',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  // --- DELETE ACCOUNT CONFIRMATION (STEP 1) ---
  void _confirmDeleteAccount(BuildContext context, AppState appState) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0D1B22),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFFF2E56), size: 24),
            SizedBox(width: 8),
            Text(
              'Delete Account?',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18),
            ),
          ],
        ),
        content: const Text(
          'Account deletion permanently removes your Spentee profile and all associated financial records (transactions, budgets, debts, savings goals, and categories) from Firebase Cloud and local storage.\n\nThis action cannot be undone.',
          style: TextStyle(color: Color(0xFF88A8B6), fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF88A8B6), fontWeight: FontWeight.w600),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _confirmDeleteAccountStepTwo(context, appState);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF260D14),
              foregroundColor: const Color(0xFFFF4D6D),
              side: BorderSide(color: const Color(0xFFFF4D6D).withValues(alpha: 0.5)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'Continue',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  // --- DELETE ACCOUNT EXPLICIT CONFIRMATION (STEP 2) ---
  void _confirmDeleteAccountStepTwo(BuildContext context, AppState appState) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F151B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.delete_forever_rounded, color: Color(0xFFFF2E56), size: 24),
            SizedBox(width: 8),
            Text(
              'Final Confirmation',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18),
            ),
          ],
        ),
        content: const Text(
          'Are you absolutely sure you want to permanently delete your account?\n\nAll your recorded data will be irreversibly erased immediately. You will not be able to recover this data.',
          style: TextStyle(color: Color(0xFFBAC7CE), fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Go Back',
              style: TextStyle(color: Color(0xFF88A8B6), fontWeight: FontWeight.w600),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _executeAccountDeletion(context, appState);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF2E56),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'Permanently Delete Account',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  // --- EXECUTE ACCOUNT DELETION ---
  Future<void> _executeAccountDeletion(
    BuildContext context,
    AppState appState, {
    String? passwordForReauth,
  }) async {
    // Show blocking progress indicator
    SpenteeLoading.showLoadingDialog(
      context,
      message: 'Deleting account & data permanently...',
    );

    try {
      await appState.deleteAccount(passwordForReauth: passwordForReauth);

      if (context.mounted) {
        Navigator.pop(context); // Close loading dialog
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const SplashScreen()),
          (route) => false,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Account and data deleted successfully.'),
            backgroundColor: Color(0xFF1E3842),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context); // Close loading dialog

        if (e is FirebaseAuthException && e.code == 'reauth-cancelled') {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Verification cancelled. Your account and data were not modified.'),
              backgroundColor: Color(0xFF1E3842),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }

        if (e is FirebaseAuthException &&
            (e.code == 'requires-recent-login' ||
                e.code == 'wrong-password' ||
                e.code == 'invalid-credential')) {
          final currentUser = AuthService.instance.currentUser;
          final providers =
              currentUser?.providerData.map((p) => p.providerId).toList() ?? [];

          if (providers.contains('password')) {
            if (e.code != 'requires-recent-login') {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(AuthService.getErrorMessage(e)),
                  backgroundColor: const Color(0xFFFF4D6D),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
            _showPasswordReauthDialog(context, appState);
            return;
          }
        }

        // Display error dialog and allow retry (cloud/local data preserved)
        _showDeletionErrorDialog(context, appState, e);
      }
    }
  }

  void _showPasswordReauthDialog(BuildContext context, AppState appState) {
    final passwordController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF091C24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Confirm Password',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'For your security, please re-enter your password to confirm account deletion:',
              style: TextStyle(color: Color(0xFF88A8B6), fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: passwordController,
              obscureText: true,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Password',
                hintStyle: const TextStyle(color: Color(0xFF5A7582)),
                filled: true,
                fillColor: const Color(0xFF041217),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFF1E3842)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFFF2E56)),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF88A8B6))),
          ),
          ElevatedButton(
            onPressed: () {
              final pwd = passwordController.text.trim();
              if (pwd.isEmpty) return;
              Navigator.pop(ctx);
              _executeAccountDeletion(context, appState, passwordForReauth: pwd);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF2E56),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Confirm & Delete', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  void _showDeletionErrorDialog(BuildContext context, AppState appState, dynamic error) {
    final errorMessage = AuthService.getErrorMessage(error);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF091C24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.error_outline_rounded, color: Color(0xFFFF4D6D), size: 22),
            SizedBox(width: 8),
            Text(
              'Deletion Failed',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        content: Text(
          errorMessage.isNotEmpty ? errorMessage : 'An error occurred while deleting your account and data. Your local data has not been modified.',
          style: const TextStyle(color: Color(0xFF88A8B6), fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF88A8B6))),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _executeAccountDeletion(context, appState);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF4D6D),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Retry', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  // --- GUEST UPGRADE: CREATE ACCOUNT (LINK EMAIL OR GOOGLE) ---
  void _showCreateAccountForGuestSheet(
    BuildContext parentContext,
    AppState appState,
  ) {
    final initialName = (appState.userName == 'Guest' ||
            appState.userName == 'Alex' ||
            appState.userName.trim().isEmpty)
        ? ''
        : appState.userName;
    final nameCtrl = TextEditingController(text: initialName);
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    bool obscurePass = true;
    bool acceptedTerms = false;
    bool busy = false;
    String? inlineError;

    showModalBottomSheet<void>(
      context: parentContext,
      backgroundColor: const Color(0xFF0A181D),
      barrierColor: Colors.black.withValues(alpha: 0.75),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> submitEmailLink() async {
              if (busy) return;
              final name = nameCtrl.text.trim();
              final email = emailCtrl.text.trim().toLowerCase();
              final pass = passCtrl.text;

              if (name.isEmpty) {
                setModalState(() => inlineError = 'Please enter your full name.');
                return;
              }
              final emailRegex = RegExp(r'^[\w\.-]+@[\w\.-]+\.\w{2,}$');
              if (email.isEmpty || !emailRegex.hasMatch(email)) {
                setModalState(
                  () => inlineError = 'Please enter a valid email address.',
                );
                return;
              }
              final passErr = AuthService.validateSignUpPassword(pass);
              if (passErr != null) {
                setModalState(() => inlineError = passErr);
                return;
              }
              if (!acceptedTerms) {
                setModalState(
                  () => inlineError =
                      'Please agree to the Terms of Service and Privacy Policy.',
                );
                return;
              }

              setModalState(() {
                busy = true;
                inlineError = null;
              });

              try {
                final session = await AuthService.instance
                    .performGuestLinkWithEmail(
                  email: email,
                  password: pass,
                  fullName: name,
                );
                await appState.completeGuestUpgrade(
                  name: session.displayName,
                  email: session.email,
                  uid: session.uid,
                  emailVerificationPending: session.emailVerificationPending,
                );
                if (!sheetCtx.mounted) return;
                Navigator.pop(sheetCtx);
                if (!parentContext.mounted) return;
                if (session.emailVerificationPending) {
                  final initialFailed =
                      AuthService.instance.lastInitialVerificationEmailFailed;
                  Navigator.of(parentContext).pushAndRemoveUntil(
                    MaterialPageRoute(
                      builder: (_) => EmailVerificationScreen(
                        initialSendFailed: initialFailed,
                        initialCooldownSeconds: initialFailed ? 0 : 30,
                      ),
                    ),
                    (route) => false,
                  );
                } else {
                  ScaffoldMessenger.of(parentContext).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Account created! Your guest data is now saved to your account.',
                      ),
                      backgroundColor: Color(0xFF092E27),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              } on FirebaseAuthException catch (e) {
                if (e.code == 'email-already-in-use' ||
                    e.code == 'credential-already-in-use') {
                  if (!sheetCtx.mounted) return;
                  Navigator.pop(sheetCtx);
                  if (!parentContext.mounted) return;
                  await _showExistingAccountConflictDialog(
                    parentContext: parentContext,
                    appState: appState,
                    accountLabel: email,
                    signInAction: () => AuthService.instance
                        .performSignInWithEmail(email: email, password: pass),
                  );
                  return;
                }
                setModalState(() {
                  busy = false;
                  inlineError = AuthService.getErrorMessage(e);
                });
              } catch (e) {
                setModalState(() {
                  busy = false;
                  inlineError = AuthService.getErrorMessage(e);
                });
              }
            }

            Future<void> submitGoogleLink() async {
              if (busy) return;
              if (!acceptedTerms) {
                setModalState(
                  () => inlineError =
                      'Please agree to the Terms of Service and Privacy Policy.',
                );
                return;
              }
              setModalState(() {
                busy = true;
                inlineError = null;
              });
              try {
                final res =
                    await AuthService.instance.performGuestLinkWithGoogle();
                if (res == null) {
                  if (sheetCtx.mounted) {
                    setModalState(() => busy = false);
                  }
                  return;
                }
                if (res.hasConflict) {
                  if (!sheetCtx.mounted) return;
                  Navigator.pop(sheetCtx);
                  if (!parentContext.mounted) return;
                  await _showExistingAccountConflictDialog(
                    parentContext: parentContext,
                    appState: appState,
                    accountLabel:
                        res.conflictEmail ?? 'this Google account',
                    signInAction: () => AuthService.instance
                        .performResolveGoogleConflictSignIn(res),
                  );
                  return;
                }
                final linked = res.linkedSession ??
                    AuthSessionResult.fromFirebaseUser(
                      AuthService.instance.currentUser!,
                      fallbackName: nameCtrl.text.trim(),
                    );
                await appState.completeGuestUpgrade(
                  name: linked.displayName,
                  email: linked.email,
                  uid: linked.uid,
                  emailVerificationPending: linked.emailVerificationPending,
                );
                if (!sheetCtx.mounted) return;
                Navigator.pop(sheetCtx);
                if (!parentContext.mounted) return;
                ScaffoldMessenger.of(parentContext).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Google account linked! Your guest data stays safely on your account.',
                    ),
                    backgroundColor: Color(0xFF092E27),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              } catch (e) {
                setModalState(() {
                  busy = false;
                  inlineError = AuthService.getErrorMessage(e);
                });
              }
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 14,
                bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 24,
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
                    const Text(
                      'Create Account',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Keep your current guest data and access it across devices.',
                      style: TextStyle(
                        color: Color(0xFF88A8B6),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      key: const ValueKey('guest_link_name_field'),
                      controller: nameCtrl,
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'Full name',
                        hintStyle: const TextStyle(color: Color(0xFF5C7885)),
                        prefixIcon: const Icon(
                          Icons.person_outline_rounded,
                          color: AppTheme.primaryMint,
                          size: 20,
                        ),
                        filled: true,
                        fillColor: const Color(0xFF061418),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              const BorderSide(color: Color(0xFF143540)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('guest_link_email_field'),
                      controller: emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'Email address',
                        hintStyle: const TextStyle(color: Color(0xFF5C7885)),
                        prefixIcon: const Icon(
                          Icons.mail_outline_rounded,
                          color: AppTheme.primaryMint,
                          size: 20,
                        ),
                        filled: true,
                        fillColor: const Color(0xFF061418),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              const BorderSide(color: Color(0xFF143540)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('guest_link_password_field'),
                      controller: passCtrl,
                      obscureText: obscurePass,
                      autocorrect: false,
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'Password (8+ chars, letters & numbers)',
                        hintStyle: const TextStyle(
                          color: Color(0xFF5C7885),
                          fontSize: 13.5,
                        ),
                        prefixIcon: const Icon(
                          Icons.lock_outline_rounded,
                          color: AppTheme.primaryMint,
                          size: 20,
                        ),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscurePass
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            color: const Color(0xFF88A0A8),
                            size: 20,
                          ),
                          onPressed: () =>
                              setModalState(() => obscurePass = !obscurePass),
                        ),
                        filled: true,
                        fillColor: const Color(0xFF061418),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              const BorderSide(color: Color(0xFF143540)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: Checkbox(
                            key: const ValueKey('guest_link_terms_checkbox'),
                            value: acceptedTerms,
                            activeColor: AppTheme.primaryMint,
                            checkColor: const Color(0xFF00241D),
                            onChanged: (v) =>
                                setModalState(() => acceptedTerms = v ?? false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Wrap(
                            children: [
                              GestureDetector(
                                onTap: () => setModalState(
                                  () => acceptedTerms = !acceptedTerms,
                                ),
                                child: const Text(
                                  'I agree to the ',
                                  style: TextStyle(
                                    color: Color(0xFFB8CBD8),
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: () =>
                                    LegalDialogs.showTermsDialog(parentContext),
                                child: const Text(
                                  'Terms',
                                  style: TextStyle(
                                    color: AppTheme.primaryMint,
                                    fontSize: 12.5,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                              const Text(
                                ' & ',
                                style: TextStyle(
                                  color: Color(0xFFB8CBD8),
                                  fontSize: 12.5,
                                ),
                              ),
                              GestureDetector(
                                onTap: () => LegalDialogs.showPrivacyDialog(
                                  parentContext,
                                ),
                                child: const Text(
                                  'Privacy Policy',
                                  style: TextStyle(
                                    color: AppTheme.primaryMint,
                                    fontSize: 12.5,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (inlineError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        inlineError!,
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
                      height: 50,
                      child: ElevatedButton(
                        key: const ValueKey('guest_link_email_submit'),
                        onPressed: busy ? null : submitEmailLink,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryMint,
                          foregroundColor: const Color(0xFF00241D),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: busy
                            ? const SpenteeLoading.inline(
                                size: 20,
                                color: Color(0xFF00241D),
                              )
                            : const Text(
                                'Create account',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        key: const ValueKey('guest_link_google_button'),
                        onPressed: busy ? null : submitGoogleLink,
                        icon: const Icon(Icons.g_mobiledata_rounded, size: 24),
                        label: const Text(
                          'Continue with Google',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFF17465A)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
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

  // --- GUEST SIGN IN TO EXISTING ACCOUNT ---
  void _showSignInFromGuestSheet(
    BuildContext parentContext,
    AppState appState,
  ) {
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final guestSnapshot = appState.captureGuestDataSnapshot();
    bool mergeGuestData = guestSnapshot.hasData;
    bool obscurePass = true;
    bool busy = false;
    String? inlineError;

    showModalBottomSheet<void>(
      context: parentContext,
      backgroundColor: const Color(0xFF0A181D),
      barrierColor: Colors.black.withValues(alpha: 0.75),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> finishSignIn(AuthSessionResult session) async {
              await appState.setUserProfile(
                name: session.displayName,
                email: session.email,
                uid: session.uid,
                isGuest: false,
                emailVerificationPending: session.emailVerificationPending,
                onboardingCompleted: true,
                awaitSyncMigration:
                    mergeGuestData && !session.emailVerificationPending,
              );
              GuestMergeSummary? summary;
              if (mergeGuestData && guestSnapshot.hasData) {
                summary = await appState
                    .mergeGuestDataIntoCurrentAccount(guestSnapshot);
              }
              if (!sheetCtx.mounted) return;
              Navigator.pop(sheetCtx);
              if (!parentContext.mounted) return;
              if (session.emailVerificationPending) {
                Navigator.of(parentContext).pushAndRemoveUntil(
                  MaterialPageRoute(
                    builder: (_) => const EmailVerificationScreen(),
                  ),
                  (route) => false,
                );
                return;
              }
              final msg = (summary != null && summary.totalMerged > 0)
                  ? 'Signed in and merged ${summary.totalMerged} guest item(s) safely.'
                  : 'Signed in to your account.';
              ScaffoldMessenger.of(parentContext).showSnackBar(
                SnackBar(
                  content: Text(msg),
                  backgroundColor: const Color(0xFF092E27),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }

            Future<void> submitEmailSignIn() async {
              if (busy) return;
              final email = emailCtrl.text.trim().toLowerCase();
              final pass = passCtrl.text;
              final emailRegex = RegExp(r'^[\w\.-]+@[\w\.-]+\.\w{2,}$');
              if (email.isEmpty || !emailRegex.hasMatch(email)) {
                setModalState(
                  () => inlineError = 'Please enter a valid email address.',
                );
                return;
              }
              if (pass.isEmpty) {
                setModalState(() => inlineError = 'Please enter your password.');
                return;
              }
              setModalState(() {
                busy = true;
                inlineError = null;
              });
              try {
                final session = await AuthService.instance
                    .performSignInWithEmail(email: email, password: pass);
                await finishSignIn(session);
              } catch (e) {
                setModalState(() {
                  busy = false;
                  inlineError = AuthService.getErrorMessage(e);
                });
              }
            }

            Future<void> submitGoogleSignIn() async {
              if (busy) return;
              setModalState(() {
                busy = true;
                inlineError = null;
              });
              try {
                final session = await AuthService.instance
                    .performSignInWithGoogleForLogin();
                if (session == null) {
                  if (sheetCtx.mounted) setModalState(() => busy = false);
                  return;
                }
                await finishSignIn(session);
              } catch (e) {
                setModalState(() {
                  busy = false;
                  inlineError = AuthService.getErrorMessage(e);
                });
              }
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 14,
                bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 24,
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
                    const Text(
                      'Sign In to Existing Account',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Choose whether to bring your guest data into the existing account.',
                      style: TextStyle(
                        color: Color(0xFF88A8B6),
                        fontSize: 13,
                      ),
                    ),
                    if (guestSnapshot.hasData) ...[
                      const SizedBox(height: 14),
                      Container(
                        key: const ValueKey('guest_merge_toggle_card'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF061E24),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppTheme.primaryMint.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Merge guest data into account',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    mergeGuestData
                                        ? 'Your guest records will be added without duplicates.'
                                        : 'Current unlinked guest changes will not be merged.',
                                    style: const TextStyle(
                                      color: Color(0xFF88A8B6),
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch.adaptive(
                              key: const ValueKey('guest_merge_switch'),
                              value: mergeGuestData,
                              activeTrackColor: AppTheme.primaryMint,
                              onChanged: busy
                                  ? null
                                  : (val) =>
                                      setModalState(() => mergeGuestData = val),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    TextField(
                      key: const ValueKey('guest_signin_email_field'),
                      controller: emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'Email address',
                        hintStyle: const TextStyle(color: Color(0xFF5C7885)),
                        prefixIcon: const Icon(
                          Icons.mail_outline_rounded,
                          color: AppTheme.primaryMint,
                          size: 20,
                        ),
                        filled: true,
                        fillColor: const Color(0xFF061418),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              const BorderSide(color: Color(0xFF143540)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('guest_signin_password_field'),
                      controller: passCtrl,
                      obscureText: obscurePass,
                      autocorrect: false,
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'Password',
                        hintStyle: const TextStyle(color: Color(0xFF5C7885)),
                        prefixIcon: const Icon(
                          Icons.lock_outline_rounded,
                          color: AppTheme.primaryMint,
                          size: 20,
                        ),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscurePass
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            color: const Color(0xFF88A0A8),
                            size: 20,
                          ),
                          onPressed: () =>
                              setModalState(() => obscurePass = !obscurePass),
                        ),
                        filled: true,
                        fillColor: const Color(0xFF061418),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              const BorderSide(color: Color(0xFF143540)),
                        ),
                      ),
                    ),
                    if (inlineError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        inlineError!,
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
                      height: 50,
                      child: ElevatedButton(
                        key: const ValueKey('guest_signin_submit'),
                        onPressed: busy ? null : submitEmailSignIn,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryMint,
                          foregroundColor: const Color(0xFF00241D),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: busy
                            ? const SpenteeLoading.inline(
                                size: 20,
                                color: Color(0xFF00241D),
                              )
                            : const Text(
                                'Sign in',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        key: const ValueKey('guest_signin_google_button'),
                        onPressed: busy ? null : submitGoogleSignIn,
                        icon: const Icon(Icons.g_mobiledata_rounded, size: 24),
                        label: const Text(
                          'Continue with Google',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFF17465A)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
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

  // --- EXISTING ACCOUNT CONFLICT DIALOG ---
  Future<void> _showExistingAccountConflictDialog({
    required BuildContext parentContext,
    required AppState appState,
    required String accountLabel,
    required Future<AuthSessionResult> Function() signInAction,
  }) async {
    final guestSnapshot = appState.captureGuestDataSnapshot();
    await showDialog<void>(
      context: parentContext,
      builder: (dialogCtx) {
        bool working = false;
        String? dialogError;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> proceed({required bool merge}) async {
              if (working) return;
              setDialogState(() {
                working = true;
                dialogError = null;
              });
              try {
                final session = await signInAction();
                await appState.setUserProfile(
                  name: session.displayName,
                  email: session.email,
                  uid: session.uid,
                  isGuest: false,
                  emailVerificationPending: session.emailVerificationPending,
                  onboardingCompleted: true,
                  awaitSyncMigration:
                      merge && !session.emailVerificationPending,
                );
                GuestMergeSummary? summary;
                if (merge && guestSnapshot.hasData) {
                  summary = await appState
                      .mergeGuestDataIntoCurrentAccount(guestSnapshot);
                }
                if (!dialogCtx.mounted) return;
                Navigator.pop(dialogCtx);
                if (!parentContext.mounted) return;
                if (session.emailVerificationPending) {
                  Navigator.of(parentContext).pushAndRemoveUntil(
                    MaterialPageRoute(
                      builder: (_) => const EmailVerificationScreen(),
                    ),
                    (route) => false,
                  );
                  return;
                }
                final msg = merge && summary != null
                    ? 'Signed in and merged ${summary.totalMerged} guest record(s) without duplicates.'
                    : 'Signed in to $accountLabel.';
                ScaffoldMessenger.of(parentContext).showSnackBar(
                  SnackBar(
                    content: Text(msg),
                    backgroundColor: const Color(0xFF092E27),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              } catch (e) {
                setDialogState(() {
                  working = false;
                  dialogError = AuthService.getErrorMessage(e);
                });
              }
            }

            return AlertDialog(
              backgroundColor: const Color(0xFF091C24),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Row(
                children: [
                  Icon(
                    Icons.merge_type_rounded,
                    color: AppTheme.primaryMint,
                    size: 22,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Account Already Exists',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$accountLabel already belongs to an existing Spentee account.\n\n'
                    'Your current guest data has been kept untouched. Choose how you would like to continue:',
                    style: const TextStyle(
                      color: Color(0xFF9BB4C0),
                      fontSize: 13.5,
                      height: 1.45,
                    ),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      dialogError!,
                      style: const TextStyle(
                        color: AppTheme.accentPink,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  key: const ValueKey('conflict_cancel_button'),
                  onPressed: working ? null : () => Navigator.pop(dialogCtx),
                  child: const Text(
                    'Stay as Guest',
                    style: TextStyle(color: Color(0xFF88A8B6)),
                  ),
                ),
                TextButton(
                  key: const ValueKey('conflict_no_merge_button'),
                  onPressed: working ? null : () => proceed(merge: false),
                  child: const Text(
                    'Sign in without merging',
                    style: TextStyle(color: Color(0xFFCBD9E4)),
                  ),
                ),
                ElevatedButton(
                  key: const ValueKey('conflict_merge_button'),
                  onPressed: working ? null : () => proceed(merge: true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryMint,
                    foregroundColor: const Color(0xFF00241D),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: working
                      ? const SpenteeLoading.inline(
                          size: 18,
                          color: Color(0xFF00241D),
                        )
                      : const Text(
                          'Sign in & Merge Data',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _GuestAccountCard extends StatelessWidget {
  final VoidCallback onCreateAccount;
  final VoidCallback onSignIn;

  const _GuestAccountCard({
    required this.onCreateAccount,
    required this.onSignIn,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('profile_guest_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF072329), Color(0xFF051821)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppTheme.primaryMint.withValues(alpha: 0.45),
          width: 1.1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primaryMint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.person_pin_rounded,
                  color: AppTheme.primaryMint,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Guest account',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Create an account to save your data permanently and keep access to it when changing devices.',
            style: TextStyle(
              color: Color(0xFF9BB4C0),
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  key: const ValueKey('guest_create_account_button'),
                  onPressed: onCreateAccount,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryMint,
                    foregroundColor: const Color(0xFF00241D),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Create account',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('guest_sign_in_button'),
                  onPressed: onSignIn,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF1F5364)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Sign in',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// --- REUSABLE PROFILE WIDGETS ---

class _SectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;

  const _SectionHeader({
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF6B8B97),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _GroupCard extends StatelessWidget {
  final List<Widget> children;

  const _GroupCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF071820),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF0F2B38),
          width: 1,
        ),
      ),
      child: Column(
        children: children,
      ),
    );
  }
}

class _ProfileOptionTile extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;
  final String? trailingText;
  final Color? trailingTextColor;
  final Widget? trailing;
  final VoidCallback onTap;

  const _ProfileOptionTile({
    super.key,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.trailingText,
    this.trailingTextColor,
    this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: iconColor, size: 21),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFF6C8C98),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else ...[
              if (trailingText != null) ...[
                Text(
                  trailingText!,
                  style: TextStyle(
                    color: trailingTextColor ?? AppTheme.primaryMint,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 4),
              ],
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF5B7D8C),
                size: 20,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CardDivider extends StatelessWidget {
  const _CardDivider();

  @override
  Widget build(BuildContext context) {
    return const Divider(
      color: Color(0xFF0D2530),
      height: 1,
      thickness: 1,
      indent: 16,
      endIndent: 16,
    );
  }
}
