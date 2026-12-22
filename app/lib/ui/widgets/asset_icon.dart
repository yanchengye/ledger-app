import 'package:flutter/material.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../theme/app_theme.dart';

/// Icon + tint for an asset category key. Shared by the asset page and the
/// asset card on the "我的" page.
class AssetVisual {
  const AssetVisual(this.icon, this.tint, this.ink);
  final IconData icon;
  final Color tint;
  final Color ink;

  static AssetVisual of(String key) {
    switch (key) {
      case 'cash':
        return const AssetVisual(
            Icons.payments_outlined, Color(0xFFE4F3EE), Color(0xFF23856F));
      case 'deposit':
        return const AssetVisual(
            Icons.account_balance_outlined, Color(0xFFE5E8F6), AppColors.blueInk);
      case 'fund':
        return const AssetVisual(
            Icons.pie_chart_outline_rounded, Color(0xFFEEE2F4), AppColors.violetInk);
      case 'stock':
        return const AssetVisual(
            Icons.show_chart_rounded, Color(0xFFF6E2E8), AppColors.pinkInk);
      case 'gold':
        return const AssetVisual(
            Icons.workspace_premium_outlined, Color(0xFFFFEFD2), Color(0xFFB67A1F));
      case 'house':
        return const AssetVisual(
            Icons.home_outlined, Color(0xFFFFE8DD), Color(0xFFC06A45));
      case 'car':
        return const AssetVisual(
            Icons.directions_car_outlined, Color(0xFFE5E8F6), AppColors.blueInk);
      case 'jewelry':
        return const AssetVisual(
            Icons.diamond_outlined, Color(0xFFEEE2F4), AppColors.violetInk);
      case 'receivable':
        return const AssetVisual(
            Icons.handshake_outlined, Color(0xFFE8E8CE), AppColors.greenInk);
      case 'other_asset':
        return const AssetVisual(
            Icons.savings_outlined, Color(0xFFECE9E5), AppColors.greyInk);
      case 'credit_card':
        return const AssetVisual(
            Icons.credit_card_rounded, Color(0xFFFFE4E1), Color(0xFFB5463E));
      case 'loan':
        return const AssetVisual(
            Icons.account_balance_wallet_outlined, Color(0xFFFFE4E1), Color(0xFFB5463E));
      case 'payable':
        return const AssetVisual(
            Icons.receipt_long_outlined, Color(0xFFFFE9D2), Color(0xFFC0722F));
      default:
        return const AssetVisual(
            Icons.more_horiz_rounded, Color(0xFFECE9E5), AppColors.greyInk);
    }
  }
}

/// Round icon for an asset category.
class AssetCategoryIcon extends StatelessWidget {
  const AssetCategoryIcon({
    super.key,
    required this.category,
    this.size = 40,
    this.iconSize = 20,
  });

  final String category;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final v = AssetVisual.of(category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: v.tint, shape: BoxShape.circle),
      child: Icon(v.icon, size: iconSize, color: v.ink),
    );
  }
}

/// Formats an asset amount with a proper minus sign for negative values.
String formatAssetMoney(int cents) {
  if (cents < 0) return '−¥${formatCents(cents.abs())}';
  return '¥${formatCents(cents)}';
}
