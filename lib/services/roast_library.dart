import '../models/roast.dart';
import 'roast_data_friendly.dart';
import 'roast_data_savage.dart';
import 'roast_data_brutal.dart';
import 'roast_definition.dart';

/// Comprehensive multilingual library containing exactly 150 unique base roasts
/// (50 Friendly, 50 Savage, 50 Brutal) localized across all 6 supported languages
/// (English, Tamil, Telugu, Hindi, Malayalam, Kannada), totaling 900 localized roast records.
class RoastLibrary {
  RoastLibrary._();

  /// Exactly 150 unique base roast definitions across 15 financial situations.
  static final List<RoastDefinition> allBaseRoasts = [
    ...friendlyRoasts,
    ...savageRoasts,
    ...brutalRoasts,
  ];

  /// Complete collection of 900 localized roast items (150 roasts x 6 languages).
  static final List<RoastItem> allRoasts = _buildAllRoasts();

  /// 56 Data-Driven Roast Templates with verified placeholders:
  /// {amount}, {category}, {period}, {percentage}, {budget_remaining}, {count}
  static const List<RoastItem> dataDrivenTemplates = [
    // ── 1. Food & Dining (6 templates) ──────────────────────────────────
    RoastItem(
      id: 'tmpl_food_01',
      language: 'English',
      category: 'Dining Habits',
      situation: RoastCategory.foodDining,
      mascotEmoji: '🍕',
      text: "Your food spending hit {amount} {period}! At this point, delivery riders should invite you to their team standup! 🍕🛵",
    ),
    RoastItem(
      id: 'tmpl_food_02',
      language: 'English',
      category: 'Foodie Life',
      situation: RoastCategory.foodDining,
      mascotEmoji: '🍔',
      text: "You spent {amount} on food {period}?! The local restaurant is seriously considering adding you to their board of directors! 🍔👑",
    ),
    RoastItem(
      id: 'tmpl_food_03',
      language: 'English',
      category: 'Delivery Spree',
      situation: RoastCategory.foodDining,
      mascotEmoji: '🍳',
      text: "Food delivery cost you {amount} {period}. Your stove is sitting at home wondering if you two are officially broken up! 🍳💔",
    ),
    RoastItem(
      id: 'tmpl_food_04',
      language: 'English',
      category: 'Foodie Life',
      situation: RoastCategory.foodDining,
      mascotEmoji: '🍟',
      text: "{amount} dropped on food {period}. Eating out isn't an occasional treat anymore, it's your primary lifestyle! 🍟👀",
    ),
    RoastItem(
      id: 'tmpl_food_05',
      language: 'English',
      category: 'Dining Habits',
      situation: RoastCategory.foodDining,
      mascotEmoji: '🍜',
      text: "Food cravings devoured {amount} {period}! Your taste buds clearly don't consult your bank balance before ordering. 🍜💸",
    ),
    RoastItem(
      id: 'tmpl_food_06',
      language: 'English',
      category: 'Dining Habits',
      situation: RoastCategory.foodDining,
      mascotEmoji: '🍩',
      text: "A grand {amount} spent on food {period}! Even gourmet food critics don't inspect restaurant menus as often as you do. 🍩🥂",
    ),

    // ── 2. Shopping & Discretionary (6 templates) ────────────────────────
    RoastItem(
      id: 'tmpl_shop_01',
      language: 'English',
      category: 'Retail Therapy',
      situation: RoastCategory.shoppingDiscretionary,
      mascotEmoji: '🛍️',
      text: "{amount} spent on shopping {period}! That checkout button never stood a chance against your impulse power. 🛍️📦",
    ),
    RoastItem(
      id: 'tmpl_shop_02',
      language: 'English',
      category: 'Wardrobe Expansion',
      situation: RoastCategory.shoppingDiscretionary,
      mascotEmoji: '👗',
      text: "Retail therapy cost you {amount} {period}. Your closet is living like royalty while your bank account cries! 👗💸",
    ),
    RoastItem(
      id: 'tmpl_shop_03',
      language: 'English',
      category: 'Retail Therapy',
      situation: RoastCategory.shoppingDiscretionary,
      mascotEmoji: '🛒',
      text: "'I\\'ll just browse' turned into {amount} of shopping {period}. Your self-control was officially on leave! 🛒😅",
    ),
    RoastItem(
      id: 'tmpl_shop_04',
      language: 'English',
      category: 'Retail Therapy',
      situation: RoastCategory.shoppingDiscretionary,
      mascotEmoji: '📦',
      text: "{amount} dropped on retail packages {period}. The courier drivers know your address better than your relatives do! 📦🚚",
    ),
    RoastItem(
      id: 'tmpl_shop_05',
      language: 'English',
      category: 'Wardrobe Expansion',
      situation: RoastCategory.shoppingDiscretionary,
      mascotEmoji: '✨',
      text: "Your shopping haul took {amount} {period}. We hope that purchase brings as much joy as the bill brings regret! 🛍️✨",
    ),
    RoastItem(
      id: 'tmpl_shop_06',
      language: 'English',
      category: 'Retail Therapy',
      situation: RoastCategory.shoppingDiscretionary,
      mascotEmoji: '💳',
      text: "{amount} spent on shopping {period}! You're practically keeping the e-commerce sector afloat single-handedly. 💳🚀",
    ),

    // ── 3. Transport & Commute (5 templates) ─────────────────────────────
    RoastItem(
      id: 'tmpl_trans_01',
      language: 'English',
      category: 'Commute',
      situation: RoastCategory.transitFuel,
      mascotEmoji: '🚗',
      text: "{amount} spent on transport {period}! Are you travelling across town, or did you accidentally take a cab to the moon? 🚗🚀",
    ),
    RoastItem(
      id: 'tmpl_trans_02',
      language: 'English',
      category: 'Transit',
      situation: RoastCategory.transitFuel,
      mascotEmoji: '🚕',
      text: "Commuting cost you {amount} {period}. The transport department is preparing a bronze statue in your honour! 🚕💨",
    ),
    RoastItem(
      id: 'tmpl_trans_03',
      language: 'English',
      category: 'Commute',
      situation: RoastCategory.transitFuel,
      mascotEmoji: '🚲',
      text: "{amount} spent on transit rides {period}. At this rate, buying a bicycle might be the best investment of your life! 🚲💸",
    ),
    RoastItem(
      id: 'tmpl_trans_04',
      language: 'English',
      category: 'Transit',
      situation: RoastCategory.transitFuel,
      mascotEmoji: '🛵',
      text: "Cruising around racked up {amount} {period}. Your wheels are spinning faster than your savings can keep up! 🛵💨",
    ),
    RoastItem(
      id: 'tmpl_trans_05',
      language: 'English',
      category: 'Commute',
      situation: RoastCategory.transitFuel,
      mascotEmoji: '🚘',
      text: "{amount} spent on cab rides {period}. Your driver's kids are getting college degrees thanks to your commute habits! 🚘🎓",
    ),

    // ── 4. Entertainment & Subscriptions (5 templates) ───────────────────
    RoastItem(
      id: 'tmpl_ent_01',
      language: 'English',
      category: 'Subscriptions',
      situation: RoastCategory.recurringSubs,
      mascotEmoji: '📺',
      text: "{amount} spent on entertainment {period}! You have enough streaming passes to launch your own satellite network. 📺🍿",
    ),
    RoastItem(
      id: 'tmpl_ent_02',
      language: 'English',
      category: 'Entertainment',
      situation: RoastCategory.recurringSubs,
      mascotEmoji: '🎮',
      text: "You dropped {amount} on entertainment {period}. Are you having fun, or is your bank card the real punchline here? 🎮😂",
    ),
    RoastItem(
      id: 'tmpl_ent_03',
      language: 'English',
      category: 'Subscriptions',
      situation: RoastCategory.recurringSubs,
      mascotEmoji: '🎬',
      text: "{amount} poured into media and games {period}. You're practically funding half the entertainment industry! 🎬🍿",
    ),
    RoastItem(
      id: 'tmpl_ent_04',
      language: 'English',
      category: 'Entertainment',
      situation: RoastCategory.recurringSubs,
      mascotEmoji: '🎟️',
      text: "That {amount} on leisure {period} better come with VIP seating and personal fireworks! 🎟️✨",
    ),
    RoastItem(
      id: 'tmpl_ent_05',
      language: 'English',
      category: 'Entertainment',
      situation: RoastCategory.recurringSubs,
      mascotEmoji: '🎭',
      text: "Leisure and fun cost {amount} {period}. Good thing laughing is free, because your balance is taking a hit! 🎭💸",
    ),

    // ── 5. Budget Warnings & Overruns (7 templates) ──────────────────────
    RoastItem(
      id: 'tmpl_bud_01',
      language: 'English',
      category: 'Budget Warning',
      situation: RoastCategory.budgetOverrun,
      mascotEmoji: '🚨',
      text: "Alert: You've already blown through {percentage} of your {category} budget with only {budget_remaining} left! 🚨📉",
    ),
    RoastItem(
      id: 'tmpl_bud_02',
      language: 'English',
      category: 'Budget Warning',
      situation: RoastCategory.budgetOverrun,
      mascotEmoji: '⚠️',
      text: "Budget alarm: {category} is at {percentage} of its limit! Tread lightly, you're skating on thin financial ice. ⚠️🧊",
    ),
    RoastItem(
      id: 'tmpl_bud_03',
      language: 'English',
      category: 'Budget Overrun',
      situation: RoastCategory.budgetOverrun,
      mascotEmoji: '🏃',
      text: "You sprinted past your {category} budget by {over_percentage}! That wasn't a limit, that was an Olympic speed bump to you! 🏃💨",
    ),
    RoastItem(
      id: 'tmpl_bud_04',
      language: 'English',
      category: 'Budget Warning',
      situation: RoastCategory.budgetOverrun,
      mascotEmoji: '✈️',
      text: "Only {budget_remaining} remains in your {category} budget {period}! Time to put the wallet on strict airplane mode. ✈️🔒",
    ),
    RoastItem(
      id: 'tmpl_bud_05',
      language: 'English',
      category: 'Budget Overrun',
      situation: RoastCategory.budgetOverrun,
      mascotEmoji: '🛑',
      text: "Your {category} budget is crying at {percentage} spent. Only {budget_remaining} cushion left before catastrophe! 🛑💸",
    ),
    RoastItem(
      id: 'tmpl_bud_06',
      language: 'English',
      category: 'Budget Warning',
      situation: RoastCategory.budgetOverrun,
      mascotEmoji: '📊',
      text: "Budget checkpoint: You've consumed {percentage} of your {category} cap! That {budget_remaining} reserve won't survive long. ⚠️📊",
    ),
    RoastItem(
      id: 'tmpl_bud_07',
      language: 'English',
      category: 'Budget Overrun',
      situation: RoastCategory.budgetOverrun,
      mascotEmoji: '💥',
      text: "{category} budget hit {percentage}! If monthly spending limits had feelings, this one would be calling the police! 📣💥",
    ),

    // ── 6. Small Frequent Purchases / Micro-purchases (5 templates) ─────
    RoastItem(
      id: 'tmpl_mic_01',
      language: 'English',
      category: 'Micro Purchases',
      situation: RoastCategory.microPurchases,
      mascotEmoji: '☕',
      text: "You made {count} small purchases totaling {amount} {period}. 'It's only a small snack' they said... look at the total! ☕👀",
    ),
    RoastItem(
      id: 'tmpl_mic_02',
      language: 'English',
      category: 'Micro Purchases',
      situation: RoastCategory.microPurchases,
      mascotEmoji: '🪚',
      text: "{count} quick micro-spends added up to {amount} {period}! Paper cuts for your wallet, one tiny swipe at a time. 🪚💸",
    ),
    RoastItem(
      id: 'tmpl_mic_03',
      language: 'English',
      category: 'Micro Purchases',
      situation: RoastCategory.microPurchases,
      mascotEmoji: '🍩',
      text: "Those {count} little treats racked up {amount} {period}. Death by a thousand small cravings! 🍩🛒",
    ),
    RoastItem(
      id: 'tmpl_mic_04',
      language: 'English',
      category: 'Micro Purchases',
      situation: RoastCategory.microPurchases,
      mascotEmoji: '🪙',
      text: "'It\\'s just pocket change' happened {count} times {period} for a grand total of {amount}. Your pocket begs to differ! 🪙🏃",
    ),
    RoastItem(
      id: 'tmpl_mic_05',
      language: 'English',
      category: 'Micro Purchases',
      situation: RoastCategory.microPurchases,
      mascotEmoji: '⛵',
      text: "{count} tiny swipes drained {amount} from your balance {period}. Tiny leaks sink big financial ships! ⛵💦",
    ),

    // ── 7. Overall Spending Spikes & Daily Peaks (6 templates) ───────────
    RoastItem(
      id: 'tmpl_spk_01',
      language: 'English',
      category: 'Spending Spike',
      situation: RoastCategory.spendingSpike,
      mascotEmoji: '🔥',
      text: "You spent {amount} {period}! Did money personally offend you, or was there an emergency spending festival? 🔥🏃",
    ),
    RoastItem(
      id: 'tmpl_spk_02',
      language: 'English',
      category: 'Daily Spike',
      situation: RoastCategory.spendingSpike,
      mascotEmoji: '⚡',
      text: "A wild {amount} vanished from your account {period}. We hope whatever you bought was worth that minor cardiac event! ⚡📉",
    ),
    RoastItem(
      id: 'tmpl_spk_03',
      language: 'English',
      category: 'Spending Spike',
      situation: RoastCategory.spendingSpike,
      mascotEmoji: '🏥',
      text: "Total damage {period}: {amount}. Your wallet is currently in the ICU on intensive life support! 🏥💸",
    ),
    RoastItem(
      id: 'tmpl_spk_04',
      language: 'English',
      category: 'Daily Spike',
      situation: RoastCategory.spendingSpike,
      mascotEmoji: '🏃',
      text: "Whoa! {amount} spent {period}. If spending money burned calories, you'd be a fitness influencer by now! 🏃‍♂️💨",
    ),
    RoastItem(
      id: 'tmpl_spk_05',
      language: 'English',
      category: 'Spending Spike',
      situation: RoastCategory.spendingSpike,
      mascotEmoji: '💳',
      text: "{amount} spent {period}! Your bank sent an automated sigh of sheer exhaustion with that last transaction. 💳😮‍💨",
    ),
    RoastItem(
      id: 'tmpl_spk_06',
      language: 'English',
      category: 'Daily Spike',
      situation: RoastCategory.spendingSpike,
      mascotEmoji: '🏎️',
      text: "You burned through {amount} {period}. At this velocity, we need to install a speedometer on your debit card! 🏎️💨",
    ),

    // ── 8. Comparisons & Category Heavy (6 templates) ────────────────────
    RoastItem(
      id: 'tmpl_cmp_01',
      language: 'English',
      category: 'Progress',
      situation: RoastCategory.spendingImproved,
      mascotEmoji: '📉',
      text: "You cut spending by {percentage} compared to last period, saving {amount}! Look at you evolving into a financial zen master! 📉🎉",
    ),
    RoastItem(
      id: 'tmpl_cmp_02',
      language: 'English',
      category: 'Progress',
      situation: RoastCategory.spendingImproved,
      mascotEmoji: '🧘',
      text: "Spending dropped {percentage} vs last period! Either you unlocked legendary self-control, or you misplaced your phone! 🧘‍♂️✨",
    ),
    RoastItem(
      id: 'tmpl_cmp_03',
      language: 'English',
      category: 'Category Heavy',
      situation: RoastCategory.categoryHeavy,
      mascotEmoji: '📈',
      text: "You're spending {percentage} of your funds on {category} ({amount}) {period}. That's quite an intense focus! 📈🔥",
    ),
    RoastItem(
      id: 'tmpl_cmp_04',
      language: 'English',
      category: 'Category Heavy',
      situation: RoastCategory.categoryHeavy,
      mascotEmoji: '💸',
      text: "{category} swallowed {percentage} ({amount}) of your expenses {period}. Was that a purchase or a personal hostage situation? 💸📊",
    ),
    RoastItem(
      id: 'tmpl_cmp_05',
      language: 'English',
      category: 'Progress',
      situation: RoastCategory.spendingImproved,
      mascotEmoji: '👏',
      text: "Nice! You shaved {amount} ({percentage}) off your expenses compared to last period. Your bank balance thanks you! 👏💚",
    ),
    RoastItem(
      id: 'tmpl_cmp_06',
      language: 'English',
      category: 'Category Heavy',
      situation: RoastCategory.categoryHeavy,
      mascotEmoji: '🎯',
      text: "{percentage} of your money went straight to {category} ({amount}) {period}. Talk about putting all your eggs in one basket! 🎯👀",
    ),

    // ── 9. Positive Savings, Frugality & Budget Health (6 templates) ─────
    RoastItem(
      id: 'tmpl_pos_01',
      language: 'English',
      category: 'Disciplined',
      situation: RoastCategory.disciplinedFrugal,
      mascotEmoji: '🧘',
      text: "Zero spending recorded {period}! Your wallet is officially enjoying a peaceful spa day, completely stress-free. 🧘‍♀️💆",
    ),
    RoastItem(
      id: 'tmpl_pos_02',
      language: 'English',
      category: 'Savings Champion',
      situation: RoastCategory.improvingSavings,
      mascotEmoji: '🐉',
      text: "You saved {amount} ({percentage} of your income) this month! Look at you hoarding wealth like a wise dragon! 🐉💰",
    ),
    RoastItem(
      id: 'tmpl_pos_03',
      language: 'English',
      category: 'Within Budget',
      situation: RoastCategory.withinBudget,
      mascotEmoji: '🎯',
      text: "Boom! You've stayed comfortably within budget with {budget_remaining} left to spare {period}. Self-control looks great on you! 🎯🛡️",
    ),
    RoastItem(
      id: 'tmpl_pos_04',
      language: 'English',
      category: 'Frugal Fortress',
      situation: RoastCategory.disciplinedFrugal,
      mascotEmoji: '📊',
      text: "Clean financial discipline! Managing your expenses with {budget_remaining} safely protected. Even Wall Street is taking notes! 📊👔",
    ),
    RoastItem(
      id: 'tmpl_pos_05',
      language: 'English',
      category: 'Goal Unlocked',
      situation: RoastCategory.goalReached,
      mascotEmoji: '🏆',
      text: "Savings milestone conquered! You stayed disciplined and protected your balance. Now keep that winning streak alive! 🎯🏆",
    ),
    RoastItem(
      id: 'tmpl_pos_06',
      language: 'English',
      category: 'Disciplined',
      situation: RoastCategory.disciplinedFrugal,
      mascotEmoji: '💌',
      text: "Look at that discipline! No unnecessary splurges {period}. Your future self is already sending thank-you notes! 💌✨",
    ),

    // ── 10. Friendly Neutral / Insufficient History (4 templates) ────────
    RoastItem(
      id: 'tmpl_neu_01',
      language: 'English',
      category: 'Getting Started',
      situation: RoastCategory.newUserEmpty,
      mascotEmoji: '🕊️',
      text: "Your wallet is looking suspiciously peaceful. Add a few transactions and let's see your money story!",
    ),
    RoastItem(
      id: 'tmpl_neu_02',
      language: 'English',
      category: 'Fresh Start',
      situation: RoastCategory.insufficientHistory,
      mascotEmoji: '🎯',
      text: "Clean slate alert! No financial crimes detected yet. Log your daily spends whenever you're ready! 🎯😌",
    ),
    RoastItem(
      id: 'tmpl_neu_03',
      language: 'English',
      category: 'Fresh Start',
      situation: RoastCategory.insufficientHistory,
      mascotEmoji: '☕',
      text: "Just getting started! Keep tracking your daily coffee, travel, and snacks to unlock custom spending roasts. ☕✨",
    ),
    RoastItem(
      id: 'tmpl_neu_04',
      language: 'English',
      category: 'Getting Started',
      situation: RoastCategory.newUserEmpty,
      mascotEmoji: '🌶️',
      text: "Tracking mode active. As you log transactions, your personal financial mascot will serve up spicy observations! 🌶️👀",
    ),
  ];

  static List<RoastItem> _buildAllRoasts() {
    final list = <RoastItem>[];
    const languages = ['English', 'Tamil', 'Telugu', 'Hindi', 'Malayalam', 'Kannada'];
    for (final lang in languages) {
      for (final def in allBaseRoasts) {
        list.add(def.toRoastItem(lang));
      }
    }
    return list;
  }

  /// Normalizes language input to one of the 6 canonical supported languages.
  static String normalizeLanguage(String? lang) {
    if (lang == null || lang.trim().isEmpty) return 'English';
    final lower = lang.trim().toLowerCase();
    if (lower.contains('tamil') || lower == 'ta') return 'Tamil';
    if (lower.contains('hindi') || lower == 'hi') return 'Hindi';
    if (lower.contains('telugu') || lower == 'te') return 'Telugu';
    if (lower.contains('kannada') || lower == 'kn') return 'Kannada';
    if (lower.contains('malayalam') || lower == 'ml') return 'Malayalam';
    return 'English';
  }

  /// Returns all roasts for a given language, optionally filtered by intensity.
  static List<RoastItem> getRoastsForLanguage(
    String language, {
    RoastIntensity? intensity,
  }) {
    final canon = normalizeLanguage(language);
    return allRoasts.where((r) {
      if (r.language != canon) return false;
      if (intensity != null && r.intensity != intensity) return false;
      return true;
    }).toList();
  }

  /// Returns a roast by its stable ID in the requested language.
  static RoastItem? getRoastById(String id, String language) {
    final canon = normalizeLanguage(language);
    final def = allBaseRoasts.firstWhere(
      (d) => d.id == id,
      orElse: () => allBaseRoasts.first,
    );
    return def.toRoastItem(canon);
  }

  /// Special state: Onboarding / zero data empty wallet roast.
  static RoastItem getOnboardingRoast(
    String language, {
    RoastIntensity intensity = RoastIntensity.friendly,
  }) {
    final canon = normalizeLanguage(language);
    final texts = {
      'English': "Give me some transactions first. I can't roast an empty wallet! 👛✨",
      'Tamil': "Mothalla konjam transactions add pannunga. Kaali wallet-ah roast panna mudiyathu! 👛✨",
      'Telugu': "Mundu konni transactions add cheyandi. Kaali purse ni roast cheyaleru kada! 👛✨",
      'Hindi': "Pehle kuch transactions add karo. Khali wallet ko roast nahi kar sakta! 👛✨",
      'Malayalam': "Aadhyam kurachu transactions add cheyyu. Kaali purseine roast cheyyaan pattilla! 👛✨",
      'Kannada': "Modalu konjam transactions add madi. Khali wallet na roast madakke aagalla! 👛✨",
    };

    return RoastItem(
      id: 'r_onboarding',
      language: canon,
      text: texts[canon] ?? texts['English']!,
      category: 'Welcome to Spentee',
      mascotEmoji: '👛',
      situation: RoastCategory.newUserEmpty,
      intensity: intensity,
    );
  }

  /// Special state: Income recorded, but no expenses to roast.
  static RoastItem getIncomeOnlyRoast(
    String language, {
    RoastIntensity intensity = RoastIntensity.friendly,
  }) {
    final canon = normalizeLanguage(language);
    final texts = {
      'English': "Your income has arrived, but I don't have any expenses to roast yet! 💰🌱",
      'Tamil': "Unga income vanthuruchu, aana roast panna innum expense onnum varala! 💰🌱",
      'Telugu': "Mee income vachesindi, kani roast cheyadaniki inka expenses em levu! 💰🌱",
      'Hindi': "Aapki income toh aa gayi, par roast karne ke liye abhi koi kharcha nahi hai! 💰🌱",
      'Malayalam': "Ningalude income vannu, pakshe roast cheyyaan expenses onnum vannittilla! 💰🌱",
      'Kannada': "Nimma income banthu, aadre roast madakke innu expenses enu bandilla! 💰🌱",
    };

    return RoastItem(
      id: 'r_income_only',
      language: canon,
      text: texts[canon] ?? texts['English']!,
      category: 'Income Recorded',
      mascotEmoji: '💰',
      situation: RoastCategory.incomeVsExpenses,
      intensity: intensity,
    );
  }

  /// Special state: Zero net spending this month (e.g. previous-month history or refunds offset expenses).
  static RoastItem getZeroMonthSpendRoast(
    String language, {
    RoastIntensity intensity = RoastIntensity.savage,
  }) {
    final canon = normalizeLanguage(language);
    final texts = {
      'English':
          "Zero net spending recorded this month! Your wallet is taking a well-earned breather. 🧘✨",
      'Tamil':
          "Indha maasam net selavu onnum illa! Unga wallet nalla rest edukkudhu. 🧘✨",
      'Telugu':
          "Ee nela net kharchu emi ledu! Mee wallet happy ga rest theeskuntondi. 🧘✨",
      'Hindi':
          "Is mahine abhi tak koi net kharch nahi hua! Aapka wallet chain ki saans le raha hai. 🧘✨",
      'Malayalam':
          "Ee maasam net chelavu onnumilla! Ningale wallet sukhamayi vishramikkunnu. 🧘✨",
      'Kannada':
          "Ee tingalu net kharchu enu illa! Nimma wallet nemmadiyagi rest madtide. 🧘✨",
    };

    return RoastItem(
      id: 'r_zero_month_spend',
      language: canon,
      text: texts[canon] ?? texts['English']!,
      category: 'Disciplined',
      mascotEmoji: '🧘',
      situation: RoastCategory.disciplinedFrugal,
      intensity: intensity,
    );
  }

  /// Special state: Zero spending today while monthly history exists.
  static RoastItem getZeroTodaySpendRoast(
    String language, {
    RoastIntensity intensity = RoastIntensity.savage,
  }) {
    final canon = normalizeLanguage(language);
    final texts = {
      'English':
          "No spending recorded today! Keeping that wallet closed looks great on you. 🧘💚",
      'Tamil':
          "Innaiku oru paisa kooda selavu illa! Wallet-ah tight-ah vechirukkinga, super! 🧘💚",
      'Telugu':
          "Eeroju okka rupee kooda kharchu ledu! Mee control super ga undi! 🧘💚",
      'Hindi':
          "Aaj ek rupaya bhi kharch nahi hua! Wallet par yeh control kamaal ka hai. 🧘💚",
      'Malayalam':
          "Innu oru roopa polum chelavilla! Ningale self-control adipoliyaanu! 🧘💚",
      'Kannada':
          "Ivattu ondu rupaayi kooda kharchu illa! Nimma control tumba chennagide! 🧘💚",
    };

    return RoastItem(
      id: 'r_zero_today_spend',
      language: canon,
      text: texts[canon] ?? texts['English']!,
      category: 'Disciplined',
      mascotEmoji: '🧘',
      situation: RoastCategory.disciplinedFrugal,
      intensity: intensity,
    );
  }

  /// Special state: Insufficient transaction history (e.g. fewer than 3 records).
  static RoastItem getInsufficientHistoryRoast(
    String language, {
    RoastIntensity intensity = RoastIntensity.friendly,
  }) {
    final canon = normalizeLanguage(language);
    final texts = {
      'English': "Log at least 3 transactions to reveal your personalized financial roast! 📊✨",
      'Tamil': "Unga personalized roast paaka kuraingathathu 3 transactions add pannunga! 📊✨",
      'Telugu': "Mee personalized roast chudali ante kanisam 3 transactions add cheyandi! 📊✨",
      'Hindi': "Apna personalized roast dekhne ke liye kam se kam 3 transactions add karein! 📊✨",
      'Malayalam': "Personalized roast kaanaan kuranjath 3 transactions add cheyyuka! 📊✨",
      'Kannada': "Personalized roast nodokke kadime andre 3 transactions add madi! 📊✨",
    };

    return RoastItem(
      id: 'r_insufficient_history',
      language: canon,
      text: texts[canon] ?? texts['English']!,
      category: 'Data Needed',
      mascotEmoji: '📊',
      situation: RoastCategory.insufficientHistory,
      intensity: intensity,
    );
  }

  /// Dynamic data-driven templates with verified placeholder interpolation
  /// localized across all 6 supported languages.
  static List<RoastItem> getDataDrivenTemplates(
    String language, {
    RoastIntensity intensity = RoastIntensity.savage,
  }) {
    final canon = normalizeLanguage(language);
    final localizedTemplates = _localizedIntensityTemplates(canon, intensity);
    if (canon != 'English') {
      return localizedTemplates;
    }
    return [
      ...dataDrivenTemplates.map(
        (t) => t.copyWith(language: canon, intensity: intensity),
      ),
      ...localizedTemplates,
    ];
  }

  static List<RoastItem> _localizedIntensityTemplates(
    String canonLang,
    RoastIntensity intensity,
  ) {
    final defs = switch (intensity) {
      RoastIntensity.friendly => const [
          (
            id: 'tpl_f_food',
            category: 'Food & Dining',
            situation: RoastCategory.foodDining,
            emoji: '🍕',
            texts: {
              'English':
                  "{amount} on {category}? Your tastebuds are clearly enjoying a wonderful feast this month! 🍕✨",
              'Tamil':
                  "{category} la {amount} selavu! Unga taste buds indha maasam semma treat enjoy pannudhu! 🍕✨",
              'Hindi':
                  "{category} par {amount} kharch! Lagta hai is mahine aapke tastebuds ko mast treat mil rahi hai! 🍕✨",
              'Telugu':
                  "{category} meeda {amount} kharchu! Ee nela mee tastebuds manchi treat enjoy chesthunnayi! 🍕✨",
              'Malayalam':
                  "{category}-il {amount} chelavu! Ee maasam ningalude tastebuds nalla treat aaghoshikkunnu! 🍕✨",
              'Kannada':
                  "{category} mele {amount} kharchu! Ee tingalu nimma tastebuds super feast enjoy madtide! 🍕✨",
            },
          ),
          (
            id: 'tpl_f_shopping',
            category: 'Shopping',
            situation: RoastCategory.shopping,
            emoji: '🛍️',
            texts: {
              'English':
                  "{amount} on shopping! Your wardrobe is glowing with new additions! 🛍️✨",
              'Tamil':
                  "Shopping la {amount}! Unga wardrobe pudhu collections oda minungudhu! 🛍️✨",
              'Hindi':
                  "Shopping mein {amount}! Aapka wardrobe naye collections se chamak raha hai! 🛍️✨",
              'Telugu':
                  "Shopping lo {amount}! Mee wardrobe kotha collections tho merisipothondi! 🛍️✨",
              'Malayalam':
                  "Shopping-il {amount}! Ningale wardrobe puthiya collections kondu thilangunnu! 🛍️✨",
              'Kannada':
                  "Shopping nalli {amount}! Nimma wardrobe hosa collections jote shine aagtide! 🛍️✨",
            },
          ),
          (
            id: 'tpl_f_budget',
            category: 'Budget Overrun',
            situation: RoastCategory.budgetOverspending,
            emoji: '🎯',
            texts: {
              'English':
                  "Your {category} budget crossed its {budget} target by {amount}. Let's gently steer it back next week! 🎯🌱",
              'Tamil':
                  "Unga {category} budget {budget} limit-a {amount} thaandiyirukku. Adutha vaaram balance pannalam! 🎯🌱",
              'Hindi':
                  "Aapka {category} budget {budget} target se {amount} aage nikal gaya. Agle hafte track par le aayein! 🎯🌱",
              'Telugu':
                  "Mee {category} budget {budget} target ni {amount} daatindi. Vache vaaram malli balance cheddam! 🎯🌱",
              'Malayalam':
                  "Ningale {category} budget {budget} paridhiye {amount} kadannu. Adutha aazhcha thirichethikkaam! 🎯🌱",
              'Kannada':
                  "Nimma {category} budget {budget} guriyanna {amount} meeride. Mundina vaara sari madona! 🎯🌱",
            },
          ),
          (
            id: 'tpl_f_top',
            category: 'Top Outflow',
            situation: RoastCategory.highSpendingCategories,
            emoji: '👑',
            texts: {
              'English':
                  "{category} took {percentage} of your spends ({amount}). A clear favorite in your book! 👑📊",
              'Tamil':
                  "Unga selavila {percentage} ({amount}) {category} ku dhaan poyirukku. Top choice pola! 👑📊",
              'Hindi':
                  "Aapke kharchon ka {percentage} ({amount}) {category} mein gaya hai. Sabse pasandeeda hissa! 👑📊",
              'Telugu':
                  "Mee kharchullo {percentage} ({amount}) {category} ke vellindi. Clear top choice la undi! 👑📊",
              'Malayalam':
                  "Ningale chelavil {percentage} ({amount}) {category}-aanu. Top choice aayirikkum! 👑📊",
              'Kannada':
                  "Nimma kharchinalli {percentage} ({amount}) {category} ge hogide. Clear top choice! 👑📊",
            },
          ),
          (
            id: 'tpl_f_micro',
            category: 'Small Purchases',
            situation: RoastCategory.frequentSmallPurchases,
            emoji: '🪙',
            texts: {
              'English':
                  "{count} tiny purchases teamed up for {amount} {period}! Those little taps really stick together. 🪙✨",
              'Tamil':
                  "{count} chinna selavugal sernthu {period} {amount} aagiduchu! Chinna thuli peruvellam pola! 🪙✨",
              'Hindi':
                  "{count} chhote-chhote kharche milkar {period} {amount} ban gaye! Boond-boond se sach mein sagar banta hai. 🪙✨",
              'Telugu':
                  "{count} chinna kharchulu kalisi {period} {amount} ayyayi! Chinnave kani team ga vachayi! 🪙✨",
              'Malayalam':
                  "{count} cheriya chelavukal chernnu {period} {amount} aayi! Cheriya thullikal koodi! 🪙✨",
              'Kannada':
                  "{count} sanna kharchugalu seri {period} {amount} aaytu! Hani hani seri halla! 🪙✨",
            },
          ),
          (
            id: 'tpl_f_impulse',
            category: 'Big Buy',
            situation: RoastCategory.impulsePurchases,
            emoji: '🎁',
            texts: {
              'English':
                  "A {amount} treat stood out {period}! Hope that big buy brings plenty of smiles. 🎁✨",
              'Tamil':
                  "{period} oru {amount} big treat eduthirukkinga! Nalla joy tharum nu nambuvom! 🎁✨",
              'Hindi':
                  "{period} ek {amount} ki badi kharid nazar aayi! Umeed hai isne aapko khoob khushi di hogi. 🎁✨",
              'Telugu':
                  "{period} oka {amount} pedda purchase kanipinchindi! Adi manchi anandam ichindani aashisthunnam. 🎁✨",
              'Malayalam':
                  "{period} {amount}-nte oru valiya treat undayirunnu! Nalla santhosham thannu ennu karuthunnu. 🎁✨",
              'Kannada':
                  "{period} ondu {amount} dodda kharidi kaniside! Adarinda olle khushi sikiratte. 🎁✨",
            },
          ),
          (
            id: 'tpl_f_weekend',
            category: 'Weekend Mood',
            situation: RoastCategory.weekendSplurge,
            emoji: '🎉',
            texts: {
              'English':
                  "Your weekend claimed {amount} of your week! Clearly Saturday and Sunday had fun plans. 🎉☀️",
              'Tamil':
                  "Indha vaaram weekend mattum {amount} eduthukichu! Saturday Sunday semma plan pola! 🎉☀️",
              'Hindi':
                  "Is hafte ka {amount} weekend par kharch hua! Lagta hai Saturday-Sunday ke plans mast the. 🎉☀️",
              'Telugu':
                  "Ee vaaram {amount} weekend lone ayyindi! Saturday Sunday plans super ga unnai. 🎉☀️",
              'Malayalam':
                  "Ee aazhcha {amount} weekend-il chelavayi! Saturday Sunday nalla plans aayirunnu. 🎉☀️",
              'Kannada':
                  "Ee vaara {amount} weekend nalli kharchagide! Saturday Sunday plans mast aagittu. 🎉☀️",
            },
          ),
          (
            id: 'tpl_f_improved',
            category: 'Discipline',
            situation: RoastCategory.spendingImproved,
            emoji: '🌟',
            texts: {
              'English':
                  "Look at you behaving financially! Spending dropped {percentage} ({amount}) {period}. 🌟💚",
              'Tamil':
                  "Finance-la semma discipline! Selavu {period} {percentage} ({amount}) kuraingirukku. 🌟💚",
              'Hindi':
                  "Kya baat hai! Aapka kharch {period} {percentage} ({amount}) kam hua hai. 🌟💚",
              'Telugu':
                  "Super discipline! Mee kharchu {period} {percentage} ({amount}) thaggindi. 🌟💚",
              'Malayalam':
                  "Adipoli discipline! Chelavu {period} {percentage} ({amount}) kuranju. 🌟💚",
              'Kannada':
                  "Super discipline! Kharchu {period} {percentage} ({amount}) kadime aagide. 🌟💚",
            },
          ),
        ],
      RoastIntensity.brutal => const [
          (
            id: 'tpl_b_food',
            category: 'Food & Dining',
            situation: RoastCategory.foodDining,
            emoji: '💀',
            texts: {
              'English':
                  "{amount} on {category}? Local restaurants should add your portrait to their dining hall of fame! 💀🍽️",
              'Tamil':
                  "{category} ku {amount}-aa? Hotel kaaranga unga photo-va vip wall la maattanum pola! 💀🍽️",
              'Hindi':
                  "{category} par {amount}? Local restaurants ko aapki photo wall of fame par laga deni chahiye! 💀🍽️",
              'Telugu':
                  "{category} ki {amount} aa? Local restaurants mee photo ni hall of fame lo pettali! 💀🍽️",
              'Malayalam':
                  "{category}-inu {amount}-oo? Restaurants ningalude photo hall of fame-il vekkendi varum! 💀🍽️",
              'Kannada':
                  "{category} ge {amount}-aa? Restaurants nimma photo na hall of fame nalli hakabeku! 💀🍽️",
            },
          ),
          (
            id: 'tpl_b_shopping',
            category: 'Shopping',
            situation: RoastCategory.shopping,
            emoji: '🛍️',
            texts: {
              'English':
                  "{amount} on shopping! Your shopping cart is officially the most expensive habit in the zip code! 🛍️📉",
              'Tamil':
                  "Shopping la {amount}! Unga cart dhaan indha area laye periya selavu machine pola! 🛍️📉",
              'Hindi':
                  "Shopping mein {amount}! Aapka cart poore ilake ki sabse mehngi aadat ban chuka hai! 🛍️📉",
              'Telugu':
                  "Shopping lo {amount}! Mee cart ee area lone atyanta khareedaina alavaatu ayipoyindi! 🛍️📉",
              'Malayalam':
                  "Shopping-il {amount}! Ningale cart ee naattile ettavum chelavulla shilamaayi maari! 🛍️📉",
              'Kannada':
                  "Shopping nalli {amount}! Nimma cart ee area dalliye atyanta dubari alavaatu aagide! 🛍️📉",
            },
          ),
          (
            id: 'tpl_b_budget',
            category: 'Budget Overrun',
            situation: RoastCategory.budgetOverspending,
            emoji: '🛑',
            texts: {
              'English':
                  "Your {category} budget of {budget} was exceeded by {amount}! You didn't just cross the limit, you incinerated it! 🛑🔥",
              'Tamil':
                  "{budget} nu vecha {category} budget-a {amount} thaandi sidharadichittinga! Limit-e kaanom! 🛑🔥",
              'Hindi':
                  "{budget} ka {category} budget {amount} se paar ho gaya! Limit to aapne bhasm hi kar di! 🛑🔥",
              'Telugu':
                  "{budget} ani pettina {category} budget {amount} daatipoyindi! Limit ni poorthiga kaalchesaru! 🛑🔥",
              'Malayalam':
                  "{budget} aaya {category} budget {amount} kadannu poyi! Limit motham chambalaayi! 🛑🔥",
              'Kannada':
                  "{budget} itta {category} budget {amount} meerihoytu! Limit na poorthi sudisibittri! 🛑🔥",
            },
          ),
          (
            id: 'tpl_b_top',
            category: 'Top Outflow',
            situation: RoastCategory.highSpendingCategories,
            emoji: '🕳️',
            texts: {
              'English':
                  "{category} swallowed {percentage} of your expenses ({amount}). Your funds fell into a black hole! 🕳️🌪️",
              'Tamil':
                  "Unga selavila {percentage} ({amount}) {category} black hole maadhiri mulungiduchu! 🕳️🌪️",
              'Hindi':
                  "Aapke kharch ka {percentage} ({amount}) {category} nigal gaya. Paise black hole mein gaye! 🕳️🌪️",
              'Telugu':
                  "Mee kharchulo {percentage} ({amount}) {category} mingesindi. Dabbu black hole lo padinatte! 🕳️🌪️",
              'Malayalam':
                  "Chelavil {percentage} ({amount}) {category} vizhungi. Panam black hole-il veena pole! 🕳️🌪️",
              'Kannada':
                  "Kharchinalli {percentage} ({amount}) {category} nungibittide. Hana black hole ge hogide! 🕳️🌪️",
            },
          ),
          (
            id: 'tpl_b_micro',
            category: 'Small Purchases',
            situation: RoastCategory.frequentSmallPurchases,
            emoji: '🪙',
            texts: {
              'English':
                  "Those {count} tiny purchases formed a team ({amount} {period}) and annihilated your calm budget together! 🪙💥",
              'Tamil':
                  "Antha {count} chinna selavugalum team sernthu ({amount} {period}) unga budget-ah clean sweep panniduchu! 🪙💥",
              'Hindi':
                  "Un {count} chhote kharchon ne team banayi ({amount} {period}) aur milkar aapke budget ko dher kar diya! 🪙💥",
              'Telugu':
                  "Aa {count} chinna kharchulu team ga kalisi ({amount} {period}) mee budget ni knock out chesayi! 🪙💥",
              'Malayalam':
                  "Aa {count} cheriya chelavukal team chernnu ({amount} {period}) budget-ne thakartthu! 🪙💥",
              'Kannada':
                  "Aa {count} chikka kharchugalu team maadi ({amount} {period}) nimma budget na mugisibittavu! 🪙💥",
            },
          ),
          (
            id: 'tpl_b_impulse',
            category: 'Impulse Alert',
            situation: RoastCategory.impulsePurchases,
            emoji: '🧨',
            texts: {
              'English':
                  "One single {amount} impulse strike {period}! Even your bank app blinked twice in shock! 🧨💳",
              'Tamil':
                  "{period} orey {amount} impulse strike! Bank app kooda shock aagi freeze aayirukkum! 🧨💳",
              'Hindi':
                  "{period} ek hi {amount} ka impulse jhatka! Aapka bank app bhi shock se do baar blink hua hoga! 🧨💳",
              'Telugu':
                  "{period} okate {amount} impulse hit! Mee bank app kooda shock lo blink ayyi untundi! 🧨💳",
              'Malayalam':
                  "{period} otta {amount} impulse hit! Bank app polum njettiyundaakum! 🧨💳",
              'Kannada':
                  "{period} onde {amount} impulse strike! Bank app kooda shock aagirutte! 🧨💳",
            },
          ),
          (
            id: 'tpl_b_weekend',
            category: 'Weekend Splurge',
            situation: RoastCategory.weekendSplurge,
            emoji: '🎢',
            texts: {
              'English':
                  "{amount} vanished over the weekend! Two days off somehow cost like a mini vacation! 🎢💸",
              'Tamil':
                  "Weekend-laye {amount} kaanom! 2 naal leave mini-vacation budget-ah thookiduchu! 🎢💸",
              'Hindi':
                  "Weekend mein hi {amount} gayab! Do din ki chhutti ne mini vacation jitna kharch kara diya! 🎢💸",
              'Telugu':
                  "Weekend lone {amount} mayam! 2 rojula leave mini vacation la kharchu ayyindi! 🎢💸",
              'Malayalam':
                  "Weekend-il thanne {amount} poyi! 2 divasam mini vacation budget edukkunnu! 🎢💸",
              'Kannada':
                  "Weekend nalle {amount} kharchaytu! 2 dina raje mini vacation cost aagoytu! 🎢💸",
            },
          ),
          (
            id: 'tpl_b_improved',
            category: 'Shocking Restraint',
            situation: RoastCategory.spendingImproved,
            emoji: '🫡',
            texts: {
              'English':
                  "Spending dropped {percentage} ({amount}) {period}?! Who are you and what did you do with the spender?! 🫡📉",
              'Tamil':
                  "Selavu {period} {percentage} ({amount}) kuraingiducha?! Neenga appadiye maariyirukkinga pola! 🫡📉",
              'Hindi':
                  "Kharch {period} {percentage} ({amount}) gir gaya?! Yeh kaun sa naya disciplined avatar hai?! 🫡📉",
              'Telugu':
                  "Kharchu {period} {percentage} ({amount}) thaggindaa?! Ee kotha avataram evaru?! 🫡📉",
              'Malayalam':
                  "Chelavu {period} {percentage} ({amount}) kuranjoo?! Ithu aaraanu ee disciplined aal?! 🫡📉",
              'Kannada':
                  "Kharchu {period} {percentage} ({amount}) kadime aagidya?! Yaaru ee hosa disciplined manushya?! 🫡📉",
            },
          ),
        ],
      RoastIntensity.savage => const [
          (
            id: 'tpl_s_food',
            category: 'Food & Dining',
            situation: RoastCategory.foodDining,
            emoji: '🍕',
            texts: {
              'English':
                  "{amount} on {category}? Your kitchen must be wondering why it even exists! 🍕📦",
              'Tamil':
                  "{category} ku {amount}! Unga kitchen yedhukku irukkune yosikkum pola! 🍕📦",
              'Hindi':
                  "{category} par {amount}? Aapka kitchen soch raha hoga ki uska kaam kya hai! 🍕📦",
              'Telugu':
                  "{category} meeda {amount}? Mee kitchen assalu enduku undo alochisthuntundi! 🍕📦",
              'Malayalam':
                  "{category}-il {amount}? Ningale adukkala enthinaanennu chindhikkunnuundaakum! 🍕📦",
              'Kannada':
                  "{category} ge {amount}? Nimma kitchen yaake ide antha yochane madtirbeku! 🍕📦",
            },
          ),
          (
            id: 'tpl_s_shopping',
            category: 'Shopping',
            situation: RoastCategory.shopping,
            emoji: '🛒',
            texts: {
              'English':
                  "{amount} on shopping! Your shopping cart is clearly the most hardworking member of this household! 🛒💳",
              'Tamil':
                  "Shopping la {amount}! Veetla unga cart dhaan romba overtime paakkudhu! 🛒💳",
              'Hindi':
                  "Shopping mein {amount}! Ghar mein sabse zyada mehnat aapka cart hi kar raha hai! 🛒💳",
              'Telugu':
                  "Shopping lo {amount}! Intlo andarikante ekkuva work mee cart ye chesthondi! 🛒💳",
              'Malayalam':
                  "Shopping-il {amount}! Veettil ettavum kooduthal pani cheyyunnath ningalude cart aanu! 🛒💳",
              'Kannada':
                  "Shopping nalli {amount}! Maneyalli nimma cart ye atyanta hecchu kelasa madtide! 🛒💳",
            },
          ),
          (
            id: 'tpl_s_budget',
            category: 'Budget Overrun',
            situation: RoastCategory.budgetOverspending,
            emoji: '🛑',
            texts: {
              'English':
                  "Your {category} budget had one job ({budget}). You blew past it by {amount}! 🛑🏖️",
              'Tamil':
                  "{category} budget-oda orey velai {budget} kulla nikkiradhu. Neenga {amount} adhigama thaandittinga! 🛑🏖️",
              'Hindi':
                  "{category} budget ka ek hi kaam tha ({budget}). Aap {amount} aage nikal gaye! 🛑🏖️",
              'Telugu':
                  "{category} budget pani {budget} daggara aagatam. Meeru {amount} ekkuva daatesaru! 🛑🏖️",
              'Malayalam':
                  "{category} budget-inu oru joli undayirunnu ({budget}). Ningal {amount} kadannu poyi! 🛑🏖️",
              'Kannada':
                  "{category} budget kelasa {budget} olage irodu. Neevu {amount} jasti daatibittri! 🛑🏖️",
            },
          ),
          (
            id: 'tpl_s_top',
            category: 'Top Outflow',
            situation: RoastCategory.highSpendingCategories,
            emoji: '👑',
            texts: {
              'English':
                  "{category} took {percentage} of your money ({amount}). You're basically running their company! 👑💸",
              'Tamil':
                  "Unga kaasila {percentage} ({amount}) {category} eduthukichu. Avanga company-ye neenga dhaan nadathuringa! 👑💸",
              'Hindi':
                  "Aapke paise ka {percentage} ({amount}) {category} le gaya. Company aap hi chala rahe ho! 👑💸",
              'Telugu':
                  "Mee dabbulo {percentage} ({amount}) {category} theesukundi. Valla company meere nadipisthunnaru! 👑💸",
              'Malayalam':
                  "Ningale panathil {percentage} ({amount}) {category} kondupoyi. Company ningal thanne nadathunnu! 👑💸",
              'Kannada':
                  "Nimma hanadalli {percentage} ({amount}) {category} tegedukondide. Avara company neeve nadasthidira! 👑💸",
            },
          ),
          (
            id: 'tpl_s_micro',
            category: 'Small Purchases',
            situation: RoastCategory.frequentSmallPurchases,
            emoji: '🪙',
            texts: {
              'English':
                  "Those {count} little purchases formed a team ({amount} {period}) and quietly defeated your budget together! 🪙😅",
              'Tamil':
                  "Antha {count} chinna selavugalum onna sernthu ({amount} {period}) unga budget-ah clean-ah thookiduchu! 🪙😅",
              'Hindi':
                  "Un {count} chhote kharchon ne team banakar ({amount} {period}) chupchap aapke budget ko hara diya! 🪙😅",
              'Telugu':
                  "Aa {count} chinna kharchulu team ayyi ({amount} {period}) mee budget ni calm ga gelichayi! 🪙😅",
              'Malayalam':
                  "Aa {count} cheriya chelavukal orumichu ninnu ({amount} {period}) budget-ne tholpichu! 🪙😅",
              'Kannada':
                  "Aa {count} sanna kharchugalu team maadi ({amount} {period}) nimma budget na solisibittavu! 🪙😅",
            },
          ),
          (
            id: 'tpl_s_impulse',
            category: 'Impulse Splurge',
            situation: RoastCategory.impulsePurchases,
            emoji: '⚡',
            texts: {
              'English':
                  "That {amount} spontaneous buy {period} didn’t even wait for a second thought, did it? ⚡💳",
              'Tamil':
                  "{period} antha {amount} impulse purchase second thought-kooda wait pannala pola! ⚡💳",
              'Hindi':
                  "{period} us {amount} ke impulse kharch ne dobara sochne ka mauka hi nahi diya, hai na? ⚡💳",
              'Telugu':
                  "{period} aa {amount} spontaneous purchase second thought ki kooda time ivvaledu kada! ⚡💳",
              'Malayalam':
                  "{period} aa {amount} impulse vaangal randamathe chinthaykku polum kaathirunnilla! ⚡💳",
              'Kannada':
                  "{period} aa {amount} impulse kharidi eradaneya yochanege time kooda kodlilla alva! ⚡💳",
            },
          ),
          (
            id: 'tpl_s_weekend',
            category: 'Weekend Splurge',
            situation: RoastCategory.weekendSplurge,
            emoji: '🎡',
            texts: {
              'English':
                  "Weekend fun took {amount} of your week. Monday you works hard so Saturday you can celebrate! 🎡💸",
              'Tamil':
                  "Weekend mattum {amount} eduthukichu! Monday hard work, Saturday full celebration pola! 🎡💸",
              'Hindi':
                  "Weekend ne {amount} uda diye. Monday mehnat karta hai aur Saturday party manata hai! 🎡💸",
              'Telugu':
                  "Weekend lone {amount} ayyindi! Monday kashtapadithe Saturday celebrate chesthunnara! 🎡💸",
              'Malayalam':
                  "Weekend-il thanne {amount} chelavayi! Monday pani, Saturday full aaghosham! 🎡💸",
              'Kannada':
                  "Weekend nalle {amount} mugitu! Monday kelasa, Saturday celebration alva! 🎡💸",
            },
          ),
          (
            id: 'tpl_s_improved',
            category: 'Financial Glow-Up',
            situation: RoastCategory.spendingImproved,
            emoji: '😎',
            texts: {
              'English':
                  "Look at you behaving financially! Down {percentage} ({amount}) {period}—we might run out of roast material! 😎📉",
              'Tamil':
                  "Finance-la semma behavior! {period} {percentage} ({amount}) kuraingirukku—roast panna matter kuraidhu! 😎📉",
              'Hindi':
                  "Wah, kya discipline hai! {period} {percentage} ({amount}) kam kharch—roast karne ka mauka hi nahi mil raha! 😎📉",
              'Telugu':
                  "Super control! {period} {percentage} ({amount}) thaggindi—roast cheyataniki matter dorakatledu! 😎📉",
              'Malayalam':
                  "Kollaam! {period} {percentage} ({amount}) chelavu kuranju—roast cheyyaan vishayam kittunnilla! 😎📉",
              'Kannada':
                  "Super control! {period} {percentage} ({amount}) kadime aagide—roast madakke matter sigtilla! 😎📉",
            },
          ),
        ],
    };

    return defs
        .map(
          (d) => RoastItem(
            id: d.id,
            language: canonLang,
            category: d.category,
            situation: d.situation,
            mascotEmoji: d.emoji,
            intensity: intensity,
            text: d.texts[canonLang] ?? d.texts['English']!,
          ),
        )
        .toList();
  }
}
