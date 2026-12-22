import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Maps the semantic category key to an icon + tint. Kept in one place so the
/// home list, add-entry grid and stats page all look identical.
class CategoryVisual {
  const CategoryVisual(this.icon, this.tint, this.ink);
  final IconData icon;
  final Color tint;
  final Color ink;

  static CategoryVisual of(String key) {
    switch (key) {
      case 'food':
        return const CategoryVisual(Icons.restaurant, AppColors.blueTint, AppColors.blueInk);
      case 'shopping':
        return const CategoryVisual(Icons.shopping_bag_outlined, AppColors.purpleTint, AppColors.purpleInk);
      case 'daily':
        return const CategoryVisual(Icons.local_cafe_outlined, AppColors.blueTint, AppColors.blueInk);
      case 'housing':
        return const CategoryVisual(Icons.bolt_outlined, AppColors.greenTint, AppColors.greenInk);
      case 'transport':
        return const CategoryVisual(Icons.directions_car_outlined, AppColors.violetTint, AppColors.violetInk);
      case 'medical':
        return const CategoryVisual(Icons.favorite_border, AppColors.pinkTint, AppColors.pinkInk);
      case 'education':
        return const CategoryVisual(Icons.menu_book_outlined, AppColors.blueTint, AppColors.blueInk);
      case 'entertain':
        return const CategoryVisual(Icons.movie_outlined, AppColors.purpleTint, AppColors.purpleInk);
      case 'pet':
        // 宠物：温暖的橙色系，和分类网格里其他青蓝/紫/粉区分开
        return const CategoryVisual(Icons.pets_outlined, Color(0xFFFFE9D2), Color(0xFFD97B36));
      case 'social':
        return const CategoryVisual(Icons.card_giftcard_outlined, AppColors.pinkTint, AppColors.pinkInk);
      case 'salary':
        return const CategoryVisual(Icons.account_balance_wallet_outlined, AppColors.greenTint, AppColors.greenInk);
      case 'bonus':
        return const CategoryVisual(Icons.emoji_events_outlined, AppColors.greenTint, AppColors.greenInk);
      case 'refund':
        return const CategoryVisual(Icons.currency_exchange, AppColors.blueTint, AppColors.blueInk);
      default:
        return const CategoryVisual(Icons.more_horiz, AppColors.greyTint, AppColors.greyInk);
    }
  }
}

/// Round category icon, 40px by default.
class CategoryIcon extends StatelessWidget {
  const CategoryIcon({super.key, required this.category, this.size = 40, this.iconSize = 20});

  final String category;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final v = CategoryVisual.of(category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: v.tint, shape: BoxShape.circle),
      child: Icon(v.icon, size: iconSize, color: v.ink),
    );
  }
}
