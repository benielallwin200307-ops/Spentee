import 'package:flutter/material.dart';

/// Identifiers for the 7 real-UI targets highlighted by Spentee's interactive tour.
enum AppTourTargetId {
  homeDashboard,
  addTransaction,
  budgets,
  analytics,
  spenteeAi,
  categories,
  openingBalance,
}

/// Static metadata for a single step in the 7-step interactive guided tour.
class AppTourStepSpec {
  final AppTourTargetId targetId;
  final int targetTabIndex;
  final IconData icon;
  final bool needsScrollEnsureVisible;

  const AppTourStepSpec({
    required this.targetId,
    required this.targetTabIndex,
    required this.icon,
    this.needsScrollEnsureVisible = false,
  });
}

/// English-only copy and step definitions for Spentee's 7-step interactive tour.
/// Intentionally ignores roast language, app language, and localization settings.
class AppTourStrings {
  static const String backLabel = 'Back';
  static const String nextLabel = 'Next';
  static const String skipLabel = 'Skip Tour';
  static const String finishLabel = 'Finish';
  static const String replayTitle = 'Replay App Tour';
  static const String replaySubtitle =
      'Take a quick guided walkthrough of Spentee';

  static const List<AppTourStepSpec> steps = [
    AppTourStepSpec(
      targetId: AppTourTargetId.homeDashboard,
      targetTabIndex: 0,
      icon: Icons.account_balance_wallet_rounded,
      needsScrollEnsureVisible: true,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.addTransaction,
      targetTabIndex: 0,
      icon: Icons.add_circle_rounded,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.budgets,
      targetTabIndex: 4,
      icon: Icons.pie_chart_rounded,
      needsScrollEnsureVisible: true,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.analytics,
      targetTabIndex: 1,
      icon: Icons.bar_chart_rounded,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.spenteeAi,
      targetTabIndex: 3,
      icon: Icons.auto_awesome_rounded,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.categories,
      targetTabIndex: 4,
      icon: Icons.category_rounded,
      needsScrollEnsureVisible: true,
    ),
    AppTourStepSpec(
      targetId: AppTourTargetId.openingBalance,
      targetTabIndex: 4,
      icon: Icons.savings_rounded,
      needsScrollEnsureVisible: true,
    ),
  ];

  static String stepCounter(int currentOneBased, int total) =>
      'Step $currentOneBased of $total';

  static String stepTitle(AppTourTargetId id) => _stepCopy[id]!['title']!;

  static String stepDescription(AppTourTargetId id) => _stepCopy[id]!['body']!;

  static const Map<AppTourTargetId, Map<String, String>> _stepCopy = {
    AppTourTargetId.homeDashboard: {
      'title': 'Your Home Dashboard',
      'body':
          'See your live available balance, monthly income, total spending, and daily expenses at a glance—plus hide balances or check your sync status anytime.',
    },
    AppTourTargetId.addTransaction: {
      'title': 'Add Transaction',
      'body':
          'Tap the + button anytime to manually record expenses, income, or transfers with categories and notes. Nothing is saved unless you choose to.',
    },
    AppTourTargetId.budgets: {
      'title': 'Monthly Budgets',
      'body':
          'Open Manage Budget here to set monthly spending limits by category, monitor real-time progress, and review month-end summaries without affecting your cash flow.',
    },
    AppTourTargetId.analytics: {
      'title': 'Analytics & Insights',
      'body':
          'Explore spending charts, category breakdowns, and multi-month financial trends right inside the Insights tab to spot where your money goes.',
    },
    AppTourTargetId.spenteeAi: {
      'title': 'Spentee AI Assistant',
      'body':
          'Chat with Spentee AI for personalized on-device spending insights, budget help, and money Q&A—messages are only sent when you ask.',
    },
    AppTourTargetId.categories: {
      'title': 'Custom Categories',
      'body':
          'Organize every transaction cleanly and create or edit custom income and expense categories here whenever your routine changes.',
    },
    AppTourTargetId.openingBalance: {
      'title': 'Opening Balance',
      'body':
          'Add the balance you have today so Spentee can track how much money you have as you record income and expenses.',
    },
  };
}
