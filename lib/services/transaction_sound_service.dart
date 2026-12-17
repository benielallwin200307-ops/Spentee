import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/transaction.dart';

typedef SoundAssetPlayer = Future<void> Function(String assetPath);

/// Plays optional bundled sound effects after an income or expense
/// transaction is successfully saved. Respects user settings and never fetches
/// audio from the network.
class TransactionSoundService {
  TransactionSoundService._();

  static final TransactionSoundService instance = TransactionSoundService._();

  static const String incomeAssetPath = 'Assets/sounds/income_save.wav';
  static const String expenseAssetPath = 'Assets/sounds/expense_save.wav';
  static const MethodChannel _channel =
      MethodChannel('com.spentee.spentee/sound_effects');

  @visibleForTesting
  SoundAssetPlayer? testPlayer;

  bool _prewarmed = false;

  /// Returns the bundled asset path corresponding to [type], or `null` when
  /// no sound applies (e.g. transfers or debt records).
  static String? assetPathForType(TransactionType type) {
    switch (type) {
      case TransactionType.income:
        return incomeAssetPath;
      case TransactionType.expense:
        return expenseAssetPath;
      case TransactionType.transfer:
      case TransactionType.lent:
      case TransactionType.borrowed:
      case TransactionType.repaymentReceived:
      case TransactionType.repaymentMade:
        return null;
    }
  }

  /// Preloads local sound assets so first playback happens without delay.
  Future<void> prewarm() async {
    if (_prewarmed) return;
    _prewarmed = true;
    try {
      if (testPlayer != null) return;
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _channel.invokeMethod<void>('prewarm', {
          'assetPaths': [incomeAssetPath, expenseAssetPath],
        });
      }
    } catch (e) {
      debugPrint('TransactionSoundService prewarm error: $e');
    }
  }

  /// Plays the appropriate confirmation sound when [enabled] is true and
  /// [type] is income or expense. Safe to fire-and-forget on all platforms.
  Future<void> playForSavedTransaction(
    TransactionType type, {
    required bool enabled,
  }) async {
    if (!enabled) return;
    final assetPath = assetPathForType(type);
    if (assetPath == null) return;
    try {
      if (testPlayer != null) {
        await testPlayer!(assetPath);
        return;
      }
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _channel.invokeMethod<void>('playSoundAsset', {
          'assetPath': assetPath,
        });
      }
    } catch (e) {
      debugPrint('TransactionSoundService play error: $e');
    }
  }
}
