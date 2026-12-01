import 'package:flutter/material.dart';
import '../config/app_config.dart';
import '../theme/app_theme.dart';

/// Shared Terms of Service and Privacy Policy dialogs used across
/// Sign-Up, Sign-In, and About screens so disclosures remain identical.
class LegalDialogs {
  LegalDialogs._();

  static void showTermsDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF091C24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Terms of Service',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: const SingleChildScrollView(
          child: Text(
            'Welcome to Spentee!\n\n'
            '1. Purpose: Spentee provides personal expense tracking, budgeting, and spending insights for informational and personal organization purposes.\n\n'
            '2. Local & Cloud Data: Your financial data is stored locally on your device and synchronized with your signed-in Firebase account when online. Verified email or Google authentication protects your synced cloud account.\n\n'
            '3. Non-Advisory Disclaimer: Insights, roasts, budgets, and savings suggestions from Spentee AI are for general educational purposes only and do not constitute certified financial, tax, or investment advice. Outcomes are never guaranteed.\n\n'
            '4. Account Control & Support: You can permanently delete your account and cloud/local records anytime from Profile -> Delete Account, or contact ${AppConfig.supportEmail}.',
            style: TextStyle(color: Color(0xFF8DAAB6), fontSize: 13, height: 1.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Understood',
              style: TextStyle(
                color: AppTheme.primaryMint,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static void showPrivacyDialog(
    BuildContext context, {
    VoidCallback? onOpenExternal,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF091C24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Privacy & Security Policy',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: const SingleChildScrollView(
          child: Text(
            'Spentee Privacy Summary\n\n'
            '• No Bank Scraping or SMS Access: Spentee never requests bank logins or reads your private SMS messages.\n\n'
            '• Local Storage & Cloud Sync: Your transactions, budgets, goals, debts, and custom categories stay stored locally on this device and sync to Firebase Cloud Firestore while signed in and verified.\n\n'
            '• Spentee AI Privacy: Most spending calculations run locally on your device. General financial AI questions are proxied through our authenticated Firebase backend, and high-level spending summaries are included only with your explicit consent.\n\n'
            '• Advertising: Spentee displays ads via Google Mobile Ads (AdMob), which may use device advertising identifiers.\n\n'
            '• Deletion & Support: Delete your account permanently in Profile -> Delete Account to erase Firebase Auth, Firestore, and local device records, or email ${AppConfig.supportEmail}.',
            style: TextStyle(color: Color(0xFF8DAAB6), fontSize: 13, height: 1.5),
          ),
        ),
        actions: [
          if (onOpenExternal != null)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                onOpenExternal();
              },
              child: const Text(
                'Open in Browser',
                style: TextStyle(
                  color: Color(0xFF00E5FF),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Close',
              style: TextStyle(
                color: AppTheme.primaryMint,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
