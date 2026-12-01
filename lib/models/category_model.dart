// ignore_for_file: non_const_argument_for_const_parameter
import 'package:flutter/material.dart';
import 'transaction.dart';

/// Category model representing default or custom categories.
class CategoryItem {
  /// Curated compile-time constant icons offered to users when creating or
  /// editing custom categories (also ensures release-build icon tree shaking
  /// retains them as constant IconData instances).
  static const List<IconData> curatedIcons = [
    Icons.label_rounded,
    Icons.pets_rounded,
    Icons.fitness_center_rounded,
    Icons.subscriptions_rounded,
    Icons.local_cafe_rounded,
    Icons.flight_rounded,
    Icons.school_rounded,
    Icons.home_rounded,
    Icons.family_restroom_rounded,
    Icons.child_care_rounded,
    Icons.directions_car_rounded,
    Icons.work_rounded,
    Icons.savings_rounded,
    Icons.sports_esports_rounded,
    Icons.music_note_rounded,
    Icons.movie_rounded,
    Icons.shopping_bag_rounded,
    Icons.restaurant_rounded,
    Icons.local_grocery_store_rounded,
    Icons.medical_services_rounded,
    Icons.bolt_rounded,
    Icons.wifi_rounded,
    Icons.palette_rounded,
    Icons.card_giftcard_rounded,
    Icons.trending_up_rounded,
    Icons.account_balance_wallet_rounded,
    Icons.laptop_mac_rounded,
    Icons.phone_android_rounded,
    Icons.book_rounded,
    Icons.spa_rounded,
  ];

  /// Additional default/built-in icons kept as compile-time constants so
  /// code-point resolution returns const IconData whenever possible.
  static const List<IconData> _knownConstantIcons = [
    ...curatedIcons,
    Icons.receipt_long_rounded,
    Icons.more_horiz_rounded,
    Icons.account_balance_rounded,
    Icons.person_rounded,
    Icons.lock_clock_rounded,
    Icons.wallet_rounded,
    Icons.swap_horiz_rounded,
    Icons.monetization_on_rounded,
    Icons.auto_graph_rounded,
    Icons.shield_rounded,
    Icons.arrow_upward_rounded,
    Icons.arrow_downward_rounded,
    Icons.call_received_rounded,
    Icons.call_made_rounded,
    Icons.receipt_rounded,
    Icons.sports_rounded,
    Icons.currency_bitcoin_rounded,
    Icons.attach_money_rounded,
  ];

  /// Resolves a stored icon codePoint against known constant Material icons
  /// first, falling back to constructing an [IconData] for custom/legacy codes.
  static IconData resolveIcon(
    int codePoint, {
    String? fontFamily,
    String? fontPackage,
  }) {
    final targetFamily = fontFamily ?? 'MaterialIcons';
    for (final icon in _knownConstantIcons) {
      if (icon.codePoint == codePoint &&
          (icon.fontFamily ?? 'MaterialIcons') == targetFamily &&
          icon.fontPackage == fontPackage) {
        return icon;
      }
    }
    return IconData(
      codePoint,
      fontFamily: targetFamily,
      fontPackage: fontPackage,
    );
  }

  final String id;
  final String name;
  final bool isExpense;
  final bool isCustom;
  final IconData icon;
  final Color color;
  final DateTime updatedAt;
  final bool isDeleted;
  final String? userId;

  CategoryItem({
    required this.id,
    required this.name,
    required this.isExpense,
    this.isCustom = false,
    required this.icon,
    required this.color,
    DateTime? updatedAt,
    this.isDeleted = false,
    this.userId,
  }) : updatedAt = updatedAt ?? DateTime.now();

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'isExpense': isExpense,
      'isCustom': isCustom,
      'colorValue': color.toARGB32(),
      'iconCodePoint': icon.codePoint,
      'iconFontFamily': icon.fontFamily,
      'iconFontPackage': icon.fontPackage,
      'updatedAt': updatedAt.toIso8601String(),
      'isDeleted': isDeleted,
      if (userId != null) 'userId': userId,
    };
  }

  factory CategoryItem.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String? ?? 'General';
    final isExpense = json['isExpense'] as bool? ?? true;
    final isCustom = json['isCustom'] as bool? ?? false;
    final colorVal = json['colorValue'] as int?;
    final iconCodePoint = json['iconCodePoint'] as int?;
    final iconFontFamily = json['iconFontFamily'] as String?;
    final iconFontPackage = json['iconFontPackage'] as String?;

    final IconData icon;
    if (iconCodePoint != null) {
      icon = resolveIcon(
        iconCodePoint,
        fontFamily: iconFontFamily,
        fontPackage: iconFontPackage,
      );
    } else if (isCustom) {
      icon = Icons.label_rounded;
    } else {
      icon = Transaction.iconForCategory(name);
    }

    return CategoryItem(
      id: json['id'] as String? ?? 'cat_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      isExpense: isExpense,
      isCustom: isCustom,
      icon: icon,
      color: colorVal != null ? Color(colorVal) : Transaction.colorForCategory(name),
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'] as String) ?? DateTime.now()
          : DateTime.now(),
      isDeleted: json['isDeleted'] as bool? ?? false,
      userId: json['userId'] as String?,
    );
  }

  CategoryItem copyWith({
    String? id,
    String? name,
    bool? isExpense,
    bool? isCustom,
    IconData? icon,
    Color? color,
    DateTime? updatedAt,
    bool? isDeleted,
    String? userId,
  }) {
    return CategoryItem(
      id: id ?? this.id,
      name: name ?? this.name,
      isExpense: isExpense ?? this.isExpense,
      isCustom: isCustom ?? this.isCustom,
      icon: icon ?? this.icon,
      color: color ?? this.color,
      updatedAt: updatedAt ?? this.updatedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      userId: userId ?? this.userId,
    );
  }
}
