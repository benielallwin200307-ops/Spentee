import '../models/motivation.dart';
import 'motivation_data_part1.dart';
import 'motivation_data_part2.dart';
import 'roast_library.dart';

/// Repository of 160 unique, localized Spending Motivation definitions across
/// 20 themes, 5 tones, and all 6 supported Spentee languages.
class MotivationLibrary {
  MotivationLibrary._();

  static final List<MotivationDefinition> allDefinitions = [
    ...motivationDefinitionsPart1,
    ...motivationDefinitionsPart2,
  ];

  /// Returns all localized [MotivationItem]s in [language].
  static List<MotivationItem> getAllForLanguage(String language) {
    final canon = RoastLibrary.normalizeLanguage(language);
    return allDefinitions.map((d) => d.toMotivationItem(canon)).toList();
  }

  /// Returns strictly general (context-free) motivation items safe for users
  /// without sufficient transaction history.
  static List<MotivationItem> getGeneralMotivations(String language) {
    final canon = RoastLibrary.normalizeLanguage(language);
    return allDefinitions
        .where((d) => d.contextType == MotivationContextType.general)
        .map((d) => d.toMotivationItem(canon))
        .toList();
  }

  /// Returns motivation items matching any of [allowedContexts] in [language].
  static List<MotivationItem> getForContexts({
    required String language,
    required Set<MotivationContextType> allowedContexts,
  }) {
    final canon = RoastLibrary.normalizeLanguage(language);
    return allDefinitions
        .where((d) => allowedContexts.contains(d.contextType))
        .map((d) => d.toMotivationItem(canon))
        .toList();
  }
}
