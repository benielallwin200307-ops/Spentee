/// Decimal formatting behavior for currency display.
enum CurrencyDecimalMode {
  /// Show 2 decimal places only when there is a non-zero fractional part.
  auto,

  /// Always round/truncate to whole units (no decimal point).
  none,

  /// Always render two decimal places.
  alwaysTwo,
}

/// Supported display currency metadata for Spentee.
class AppCurrency {
  final String code;
  final String name;
  final String symbol;
  final bool usesIndianGrouping;
  final bool defaultSpaceAfterSymbol;

  const AppCurrency({
    required this.code,
    required this.name,
    required this.symbol,
    this.usesIndianGrouping = false,
    this.defaultSpaceAfterSymbol = false,
  });

  /// Compact row badge label shown in Profile settings (e.g. "INR · ₹").
  String get badgeLabel => '$code · $symbol';

  /// Full picker display label (e.g. "Indian rupee — INR (₹)").
  String get pickerLabel => '$name — $code ($symbol)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppCurrency && runtimeType == other.runtimeType && code == other.code;

  @override
  int get hashCode => code.hashCode;
}

/// Central registry and formatting helpers for Spentee's supported currencies.
///
/// This manages display formatting and symbol consistency only (no FX conversion).
class AppCurrencies {
  AppCurrencies._();

  static const String defaultCode = 'INR';

  static const AppCurrency inr = AppCurrency(
    code: 'INR',
    name: 'Indian rupee',
    symbol: '₹',
    usesIndianGrouping: true,
  );

  static const AppCurrency usd = AppCurrency(
    code: 'USD',
    name: 'US dollar',
    symbol: '\$',
  );

  static const AppCurrency gbp = AppCurrency(
    code: 'GBP',
    name: 'British pound',
    symbol: '£',
  );

  static const AppCurrency eur = AppCurrency(
    code: 'EUR',
    name: 'Euro',
    symbol: '€',
  );

  static const AppCurrency aed = AppCurrency(
    code: 'AED',
    name: 'UAE dirham',
    symbol: 'د.إ',
    defaultSpaceAfterSymbol: true,
  );

  static const AppCurrency cad = AppCurrency(
    code: 'CAD',
    name: 'Canadian dollar',
    symbol: 'CA\$',
  );

  static const AppCurrency aud = AppCurrency(
    code: 'AUD',
    name: 'Australian dollar',
    symbol: 'A\$',
  );

  static const AppCurrency sgd = AppCurrency(
    code: 'SGD',
    name: 'Singapore dollar',
    symbol: 'S\$',
  );

  static const List<AppCurrency> supported = <AppCurrency>[
    inr,
    usd,
    gbp,
    eur,
    aed,
    cad,
    aud,
    sgd,
  ];

  static final Map<String, AppCurrency> _byCode = {
    for (final c in supported) c.code: c,
  };

  /// Tracks the active runtime currency for helpers called without an explicit [BuildContext].
  static AppCurrency activeCurrency = inr;

  static AppCurrency get defaultCurrency => inr;

  /// Normalizes any stored currency string to a supported ISO code, defaulting to [defaultCode].
  static String normalizeCode(String? rawCode) {
    final cleaned = (rawCode ?? '').trim().toUpperCase();
    return _byCode.containsKey(cleaned) ? cleaned : defaultCode;
  }

  /// Resolves a currency object from [rawCode], falling back to INR.
  static AppCurrency byCode(String? rawCode) {
    return _byCode[normalizeCode(rawCode)] ?? inr;
  }

  /// Groups integer digits using Indian commas (1,00,000) or standard 3-digit grouping (100,000).
  static String formatIntegerDigits(
    int intPart, {
    AppCurrency? currency,
  }) {
    final c = currency ?? activeCurrency;
    final str = intPart.abs().toString();
    if (str.length <= 3) return str;
    if (!c.usesIndianGrouping) {
      return str.replaceAllMapped(
        RegExp(r'(\d+?)(?=(\d{3})+(?!\d))'),
        (m) => '${m[1]},',
      );
    }
    final lastThree = str.substring(str.length - 3);
    final remaining = str.substring(0, str.length - 3);
    final buffer = StringBuffer();
    for (int i = 0; i < remaining.length; i++) {
      if (i > 0 && (remaining.length - i) % 2 == 0) {
        buffer.write(',');
      }
      buffer.write(remaining[i]);
    }
    buffer.write(',');
    buffer.write(lastThree);
    return buffer.toString();
  }

  /// Formats [amount] using [currency] (or [activeCurrency]) and consistent grouping.
  static String formatAmount(
    double amount, {
    AppCurrency? currency,
    String? symbolOverride,
    CurrencyDecimalMode decimalMode = CurrencyDecimalMode.auto,
    bool spaceAfterSymbol = false,
  }) {
    final c = currency ?? activeCurrency;
    final sym = symbolOverride ?? c.symbol;
    final sep = (spaceAfterSymbol || c.defaultSpaceAfterSymbol) ? ' ' : '';

    if (!amount.isFinite) {
      return '$sym${sep}0';
    }

    final isNeg = amount < -0.005;
    final absVal = amount.abs();
    if (absVal < 0.005) {
      final zeroDec =
          decimalMode == CurrencyDecimalMode.alwaysTwo ? '.00' : '';
      return '$sym${sep}0$zeroDec';
    }

    final String fixedTwo = absVal.toStringAsFixed(2);
    final bool hasDecimals;
    switch (decimalMode) {
      case CurrencyDecimalMode.none:
        hasDecimals = false;
        break;
      case CurrencyDecimalMode.alwaysTwo:
        hasDecimals = true;
        break;
      case CurrencyDecimalMode.auto:
        hasDecimals = !fixedTwo.endsWith('.00');
        break;
    }

    final int intPart;
    final String decPart;
    if (decimalMode == CurrencyDecimalMode.none) {
      intPart = absVal.round();
      decPart = '';
    } else if (!hasDecimals) {
      intPart = absVal.round();
      decPart = '';
    } else {
      final dotSplit = fixedTwo.split('.');
      intPart = int.parse(dotSplit[0]);
      decPart = '.${dotSplit[1]}';
    }

    final formattedInt = formatIntegerDigits(intPart, currency: c);
    return '${isNeg ? '-' : ''}$sym$sep$formattedInt$decPart';
  }

  /// Formats short chart axis values respecting Indian Lakhs (L) for INR and Millions (M) otherwise.
  static String formatCompactValue(
    double value, {
    AppCurrency? currency,
  }) {
    final c = currency ?? activeCurrency;
    if (!value.isFinite || value <= 0) return '0';
    if (c.usesIndianGrouping) {
      if (value >= 100000) {
        final l = (value / 100000).toStringAsFixed(1).replaceAll('.0', '');
        return '${l}L';
      }
    } else {
      if (value >= 1000000) {
        final m = (value / 1000000).toStringAsFixed(1).replaceAll('.0', '');
        return '${m}M';
      }
    }
    if (value >= 1000) {
      final k = (value / 1000).toStringAsFixed(0);
      return '${k}K';
    }
    return value.toStringAsFixed(0);
  }

  /// Adapts static ₹ strings (e.g. roast/motivation/challenge/quiz copy) to [currency].
  static String applyCurrencySymbolToText(
    String text, {
    AppCurrency? currency,
    String? symbolOverride,
  }) {
    final c = currency ?? activeCurrency;
    final sym = symbolOverride ?? c.symbol;
    if (sym == '₹') {
      return text.replaceAll('₹₹', '₹');
    }
    final cleaned = text.replaceAll('₹₹', '₹');
    final replacement = c.defaultSpaceAfterSymbol ? '$sym ' : sym;
    return cleaned.replaceAll('₹', replacement).replaceAll('$sym  ', '$sym ');
  }
}
