import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Error categories produced when parsing and validating currency amounts.
enum AmountValidationError {
  empty,
  invalidFormat,
  nonPositive,
  tooManyDecimals,
  exceedsMax,
}

/// Result of parsing and validating a user-entered currency amount.
class AmountParseResult {
  final double? amount;
  final AmountValidationError? error;
  final String? errorMessage;
  final bool isModifiedFromHistorical;

  const AmountParseResult._({
    this.amount,
    this.error,
    this.errorMessage,
    this.isModifiedFromHistorical = true,
  });

  factory AmountParseResult.valid(
    double amount, {
    bool isModifiedFromHistorical = true,
  }) {
    return AmountParseResult._(
      amount: amount,
      isModifiedFromHistorical: isModifiedFromHistorical,
    );
  }

  factory AmountParseResult.invalid(
    AmountValidationError error,
    String message,
  ) {
    return AmountParseResult._(
      error: error,
      errorMessage: message,
    );
  }

  bool get isValid => amount != null && error == null;

  bool get requiresConfirmation =>
      isValid &&
      isModifiedFromHistorical &&
      amount! >= AmountValidation.largeAmountConfirmationThreshold;
}

/// TextInputFormatter restricting amount inputs to digits, at most one decimal
/// point, and at most [maxDecimalPlaces] digits after the decimal point.
/// Blocks NaN, Infinity, scientific notation (`e`/`E`), and signs (`+`/`-`).
class AmountTextInputFormatter extends TextInputFormatter {
  final int maxIntegerDigits;
  final int maxDecimalPlaces;

  const AmountTextInputFormatter({
    this.maxIntegerDigits = AmountValidation.maxFormatterIntegerDigits,
    this.maxDecimalPlaces = AmountValidation.maxDecimalPlaces,
  });

  static final RegExp _numericPattern = RegExp(r'^\d*(\.\d*)?$');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty || text == oldValue.text) {
      return newValue;
    }

    if (!_numericPattern.hasMatch(text)) {
      return oldValue;
    }

    final dotIndex = text.indexOf('.');
    if (dotIndex >= 0) {
      final intPart = text.substring(0, dotIndex);
      final fracPart = text.substring(dotIndex + 1);
      if (fracPart.length > maxDecimalPlaces) {
        return oldValue;
      }
      if (intPart.length > maxIntegerDigits &&
          text.length > oldValue.text.length) {
        return oldValue;
      }
    } else {
      if (text.length > maxIntegerDigits &&
          text.length > oldValue.text.length) {
        return oldValue;
      }
    }

    return newValue;
  }
}

/// Centralized amount parsing, formatting, hard-cap enforcement (₹1 crore),
/// and large-amount confirmation helper (₹1 lakh and above).
class AmountValidation {
  AmountValidation._();

  /// Hard maximum for new/edited entries: ₹1,00,00,000 (₹1 crore).
  static const double maxAmount = 10000000.0;

  /// Soft confirmation threshold: ₹1,00,000 (₹1 lakh) and above.
  static const double largeAmountConfirmationThreshold = 100000.0;

  /// Maximum allowed decimal places.
  static const int maxDecimalPlaces = 2;

  /// Upper bound on integer digits permitted in text formatters so users can
  /// enter > ₹1 crore and see an explicit limit message without absurd overflow.
  static const int maxFormatterIntegerDigits = 12;

  static const String exceedsMaxMessage =
      'Amount cannot exceed ₹1,00,00,000 (₹1 crore).';

  static final RegExp _strictDecimalPattern = RegExp(r'^(?:\d+(?:\.\d*)?|\.\d+)$');
  static final RegExp _signedNegativePattern = RegExp(r'^-\d*(?:\.\d*)?$');

  /// Validates a raw numeric `double` value (finite, positive unless
  /// [allowZero] is true, and within [maxAmount] unless preserved from an
  /// untouched [historicalAllowedAmount]).
  static bool isValidAmountValue(
    double amount, {
    bool allowZero = false,
    double? historicalAllowedAmount,
  }) {
    if (!amount.isFinite) return false;
    if (allowZero ? amount < 0 : amount <= 0) return false;
    if (amount > maxAmount) {
      if (historicalAllowedAmount != null &&
          historicalAllowedAmount.isFinite &&
          historicalAllowedAmount > maxAmount &&
          (amount - historicalAllowedAmount).abs() < 0.000001) {
        return true;
      }
      return false;
    }
    return true;
  }

  /// Parses and validates a raw user input string.
  /// Preserves untouched historical values even if they exceed [maxAmount]
  /// when matching [historicalAllowedAmount].
  static AmountParseResult parseAndValidate(
    String raw, {
    bool allowZero = false,
    double? historicalAllowedAmount,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return AmountParseResult.invalid(
        AmountValidationError.empty,
        allowZero
            ? 'Please enter an amount of ₹0 or more.'
            : 'Please enter an amount greater than ₹0!',
      );
    }

    // Reject scientific notation, NaN, Infinity, signs, or malformed text.
    final lower = trimmed.toLowerCase();
    if (lower.contains('e') || lower.contains('nan') || lower.contains('inf')) {
      return AmountParseResult.invalid(
        AmountValidationError.invalidFormat,
        'Please enter a valid numeric amount (scientific notation and non-numeric values are not allowed).',
      );
    }

    if (_signedNegativePattern.hasMatch(trimmed)) {
      return AmountParseResult.invalid(
        AmountValidationError.nonPositive,
        allowZero
            ? 'Amount cannot be negative.'
            : 'Please enter an amount greater than ₹0!',
      );
    }

    if (!_strictDecimalPattern.hasMatch(trimmed)) {
      return AmountParseResult.invalid(
        AmountValidationError.invalidFormat,
        'Please enter a valid numeric amount.',
      );
    }

    final dotIndex = trimmed.indexOf('.');
    if (dotIndex >= 0) {
      final frac = trimmed.substring(dotIndex + 1);
      if (frac.length > maxDecimalPlaces) {
        return AmountParseResult.invalid(
          AmountValidationError.tooManyDecimals,
          'Amount can have at most $maxDecimalPlaces decimal places.',
        );
      }
    }

    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) {
      return AmountParseResult.invalid(
        AmountValidationError.invalidFormat,
        'Please enter a valid numeric amount.',
      );
    }

    if (!allowZero && parsed <= 0) {
      return AmountParseResult.invalid(
        AmountValidationError.nonPositive,
        'Please enter an amount greater than ₹0!',
      );
    }
    if (allowZero && parsed < 0) {
      return AmountParseResult.invalid(
        AmountValidationError.nonPositive,
        'Amount cannot be negative.',
      );
    }

    final bool matchesHistorical = historicalAllowedAmount != null &&
        historicalAllowedAmount.isFinite &&
        (parsed - historicalAllowedAmount).abs() < 0.000001;

    if (parsed > maxAmount && !(matchesHistorical && historicalAllowedAmount > maxAmount)) {
      return AmountParseResult.invalid(
        AmountValidationError.exceedsMax,
        exceedsMaxMessage,
      );
    }

    return AmountParseResult.valid(
      parsed,
      isModifiedFromHistorical: historicalAllowedAmount == null || !matchesHistorical,
    );
  }

  /// Applies custom numeric keypad input for AddTransactionScreen while
  /// enforcing single decimal point and up to [maxDecimalPlaces] decimals.
  static String applyKeypadInput(
    String current,
    String key, {
    int maxIntegerDigits = 9,
  }) {
    if (key == 'backspace') {
      if (current.isEmpty) return '0';
      final next = current.substring(0, current.length - 1);
      return next.isEmpty ? '0' : next;
    }
    if (key == '.') {
      if (current.contains('.')) return current;
      return '${current.isEmpty ? '0' : current}.';
    }
    if (key.length != 1 || key.codeUnitAt(0) < 48 || key.codeUnitAt(0) > 57) {
      return current;
    }
    if (current == '0') {
      return key;
    }
    if (current.contains('.')) {
      final parts = current.split('.');
      if (parts.length > 1 && parts[1].length >= maxDecimalPlaces) {
        return current;
      }
    } else if (current.length >= maxIntegerDigits) {
      return current;
    }
    return '$current$key';
  }

  /// Formats an existing double cleanly for editable text fields without
  /// altering legitimate historical values or emitting scientific notation.
  static String formatEditableAmount(double amount) {
    if (!amount.isFinite) return '0';
    if ((amount - amount.roundToDouble()).abs() < 1e-9 &&
        amount.abs() < 1e15) {
      return amount.round().toString();
    }
    if ((amount * 100 - (amount * 100).roundToDouble()).abs() < 1e-6 &&
        amount.abs() < 1e13) {
      return amount
          .toStringAsFixed(2)
          .replaceFirst(RegExp(r'\.?0+$'), '');
    }
    return amount.toString();
  }

  /// Formats a rupee amount using Indian numbering commas (e.g. ₹1,00,000).
  static String formatIndianRupees(double amount) {
    if (!amount.isFinite) return '₹0';
    final isNeg = amount < 0;
    final absVal = amount.abs();
    final isWhole = (absVal - absVal.truncateToDouble()).abs() < 1e-9;
    final raw = isWhole ? absVal.truncate().toString() : absVal.toStringAsFixed(2);
    final parts = raw.split('.');
    final intStr = parts[0];
    String formattedInt;
    if (intStr.length <= 3) {
      formattedInt = intStr;
    } else {
      final lastThree = intStr.substring(intStr.length - 3);
      var prefix = intStr.substring(0, intStr.length - 3);
      final groups = <String>[];
      while (prefix.length > 2) {
        groups.insert(0, prefix.substring(prefix.length - 2));
        prefix = prefix.substring(0, prefix.length - 2);
      }
      if (prefix.isNotEmpty) {
        groups.insert(0, prefix);
      }
      formattedInt = '${groups.join(',')},$lastThree';
    }
    final prefix = isNeg ? '-₹' : '₹';
    if (parts.length > 1) {
      return '$prefix$formattedInt.${parts[1]}';
    }
    return '$prefix$formattedInt';
  }

  /// Shows a soft confirmation dialog when [amount] is at or above ₹1,00,000,
  /// unless [historicalAllowedAmount] matches the unchanged historical amount.
  static Future<bool> confirmLargeAmountIfNeeded(
    BuildContext context, {
    required double amount,
    required String itemLabel,
    double? historicalAllowedAmount,
  }) async {
    if (!amount.isFinite || amount < largeAmountConfirmationThreshold) {
      return true;
    }
    if (historicalAllowedAmount != null &&
        historicalAllowedAmount.isFinite &&
        (amount - historicalAllowedAmount).abs() < 0.000001) {
      return true;
    }

    final formatted = formatIndianRupees(amount);
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.75),
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: const Color(0xFF0C1B22),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Color(0xFF1E3842), width: 1.2),
        ),
        contentPadding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.accentAmber.withValues(alpha: 0.16),
              ),
              child: const Icon(
                Icons.info_outline_rounded,
                color: AppTheme.accentAmber,
                size: 28,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Confirm Large Amount',
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'You entered $formatted for this $itemLabel. Please confirm this amount is intentional.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFF88A8B6),
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(dialogCtx).pop(false),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFF1E3842), width: 1.2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: const Text(
                      'Edit',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(dialogCtx).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryMint,
                      foregroundColor: const Color(0xFF00241D),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      elevation: 0,
                    ),
                    child: const Text(
                      'Confirm',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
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
    return confirmed == true;
  }
}
