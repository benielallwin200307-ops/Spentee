import 'dart:async';
import 'package:flutter/material.dart';
import '../config/app_config.dart';
import '../services/auth_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'auth_screens.dart';
import 'main_shell.dart';

/// Verification gate blocking newly registered email/password accounts from
/// entering cloud-synced app surfaces until email ownership is confirmed.
class EmailVerificationScreen extends StatefulWidget {
  final Future<bool> Function()? onCheckVerifiedOverride;
  final Future<void> Function()? onResendOverride;
  final bool initialSendFailed;
  final int initialCooldownSeconds;

  const EmailVerificationScreen({
    super.key,
    this.onCheckVerifiedOverride,
    this.onResendOverride,
    this.initialSendFailed = false,
    this.initialCooldownSeconds = 0,
  });

  @override
  State<EmailVerificationScreen> createState() => _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen>
    with WidgetsBindingObserver {
  bool _isChecking = false;
  bool _isResending = false;
  late bool _initialSendFailedBanner;
  int _resendCooldownSeconds = 0;
  Timer? _cooldownTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialSendFailedBanner = widget.initialSendFailed;
    if (widget.initialCooldownSeconds > 0 && !widget.initialSendFailed) {
      _startCooldown(seconds: widget.initialCooldownSeconds);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkVerification(silentIfUnverified: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _startCooldown({int seconds = 30}) {
    _cooldownTimer?.cancel();
    setState(() => _resendCooldownSeconds = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendCooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _resendCooldownSeconds = 0);
      } else {
        setState(() => _resendCooldownSeconds--);
      }
    });
  }

  Future<void> _checkVerification({bool silentIfUnverified = false}) async {
    if (_isChecking) return;
    setState(() => _isChecking = true);
    final appState = AppStateScope.of(context);

    try {
      final verified = widget.onCheckVerifiedOverride != null
          ? await widget.onCheckVerifiedOverride!()
          : await appState.refreshEmailVerificationStatus();

      if (!mounted) return;
      if (verified) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const MainShell()),
          (route) => false,
        );
      } else if (!silentIfUnverified) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Email not verified yet. Please click the verification link in your inbox or spam folder.',
            ),
            backgroundColor: Color(0xFFFF9100),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!mounted || silentIfUnverified) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AuthService.getErrorMessage(e)),
          backgroundColor: const Color(0xFFE53935),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  Future<void> _resendEmail() async {
    if (_isResending || _resendCooldownSeconds > 0) return;
    setState(() => _isResending = true);

    try {
      if (widget.onResendOverride != null) {
        await widget.onResendOverride!();
      } else {
        await AuthService.instance.sendEmailVerification();
      }
      if (!mounted) return;
      setState(() => _initialSendFailedBanner = false);
      _startCooldown();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Verification email sent. Check your inbox or spam folder.'),
          backgroundColor: AppTheme.primaryMint,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AuthService.getErrorMessage(e)),
          backgroundColor: const Color(0xFFE53935),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  Future<void> _signOutToLogin() async {
    final appState = AppStateScope.of(context);
    await appState.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final email = AuthService.instance.currentUser?.email ?? appState.userEmail;

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: const Color(0xFF071A23),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: AppTheme.primaryMint.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppTheme.primaryMint.withValues(alpha: 0.14),
                      ),
                      child: const Icon(
                        Icons.mark_email_unread_rounded,
                        color: AppTheme.primaryMint,
                        size: 34,
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Verify Your Email',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      email.isNotEmpty
                          ? 'We sent a verification link to $email. Please verify your email address to protect your account and unlock Spentee cloud sync.'
                          : 'Please verify your email address via the link sent to your inbox to protect your account and unlock Spentee cloud sync.',
                      style: const TextStyle(
                        color: Color(0xFF9FB4C0),
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    if (_initialSendFailedBanner) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF9100).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFFFF9100).withValues(alpha: 0.45),
                          ),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              color: Color(0xFFFFB74D),
                              size: 18,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Could not confirm initial email delivery. Tap Resend Verification Email below to send a fresh link.',
                                style: TextStyle(
                                  color: Color(0xFFFFE0B2),
                                  fontSize: 12,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _isChecking ? null : _checkVerification,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryMint,
                          foregroundColor: const Color(0xFF00241D),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(25),
                          ),
                        ),
                        child: Text(
                          _isChecking
                              ? 'Checking...'
                              : "I've Verified My Email",
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton(
                        onPressed: (_isResending || _resendCooldownSeconds > 0)
                            ? null
                            : _resendEmail,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.primaryMint,
                          side: BorderSide(
                            color: AppTheme.primaryMint.withValues(alpha: 0.45),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                        ),
                        child: Text(
                          _resendCooldownSeconds > 0
                              ? 'Resend Email (${_resendCooldownSeconds}s)'
                              : 'Resend Verification Email',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF05131A),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFF143542)),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Link expired or missing?',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            '• Check Spam or Promotions folders.\n'
                            '• Verification links expire automatically—tap Resend Verification Email for a new one.\n'
                            '• Need help? Contact ${AppConfig.supportEmail}.',
                            style: TextStyle(
                              color: Color(0xFF88A3AF),
                              fontSize: 11.8,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _signOutToLogin,
                      child: const Text(
                        'Use Another Account / Sign Out',
                        style: TextStyle(
                          color: Color(0xFF8FA8B2),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
