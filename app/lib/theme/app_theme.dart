import 'package:flutter/material.dart';

/// Palette and shared decoration helpers taken from the UI prototype:
/// warm-orange → cool-blue gradient, translucent glass cards, teal primary,
/// red expense amounts, tabular numerals.
class AppColors {
  AppColors._();

  static const Color ink = Color(0xFF1D1D1F);
  static const Color ink2 = Color(0xFF6F6F6C);
  static const Color ink3 = Color(0xFF999792);
  static const Color warmInk = Color(0xFF8A7A6B);

  static const Color primary = Color(0xFF16A6A3);
  static const Color primaryDeep = Color(0xFF0E8F8D);
  static const Color primaryLight = Color(0xFF5BC9BE);
  static const Color expense = Color(0xFFE5483C);
  static const Color income = Color(0xFF1E9E8F);

  static const Color glass = Color(0x94FFFFFF); // 58% white
  static const Color glassStrong = Color(0xDCFFFFFF); // 86% white
  static const Color glassLine = Color(0xB8FFFFFF);
  static const Color shadow = Color(0x33241A10);

  static const Color blueTint = Color(0xFFE5E8F6);
  static const Color purpleTint = Color(0xFFE8E6F6);
  static const Color greenTint = Color(0xFFE8E8CE);
  static const Color violetTint = Color(0xFFEEE2F4);
  static const Color pinkTint = Color(0xFFF6E2E8);
  static const Color greyTint = Color(0xFFECE9E5);

  static const Color blueInk = Color(0xFF6473B6);
  static const Color purpleInk = Color(0xFF6D6FB5);
  static const Color greenInk = Color(0xFF84963E);
  static const Color violetInk = Color(0xFF8A62B0);
  static const Color pinkInk = Color(0xFFC16B80);
  static const Color greyInk = Color(0xFF8A7B6C);
}

class AppTheme {
  AppTheme._();

  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFF3E9DF),
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        primary: AppColors.primary,
        surface: const Color(0xFFF9F4EE),
        brightness: Brightness.light,
      ),
      splashFactory: InkSparkle.splashFactory,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.ink,
        displayColor: AppColors.ink,
        fontFamilyFallback: const ['PingFang SC', 'Microsoft YaHei', 'Noto Sans SC'],
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: AppColors.ink,
        centerTitle: false,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF2C2621),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.glass,
        hintStyle: const TextStyle(color: AppColors.ink3, fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.glassLine),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.4),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: const Color(0x0F463728),
        thickness: 1,
        space: 1,
      ),
    );
  }
}

/// The screen background: warm orange top-left, milky middle, cool blue bottom.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFF8C9A3),
            Color(0xFFF7D6BD),
            Color(0xFFF5E6DA),
            Color(0xFFEEF0E8),
            Color(0xFFE2EEF0),
            Color(0xFFD5E7F0),
          ],
          stops: [0.0, 0.18, 0.36, 0.55, 0.76, 1.0],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0.95, 1.0),
            radius: 1.0,
            colors: [
              const Color(0xFF9ACAE8).withValues(alpha: 0.42),
              Colors.transparent,
            ],
          ),
        ),
        child: child,
      ),
    );
  }
}

/// Glass card: translucent white, 1px highlight border, large radius.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.margin,
    this.blur = 18,
    this.color = AppColors.glass,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final EdgeInsetsGeometry? margin;
  final double blur;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.glassLine, width: 1),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F785032),
            blurRadius: 22,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: content,
      ),
    );
  }
}

/// A round translucent icon button used in page headers.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.size = 40,
    this.iconSize = 19,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: const Color(0x5CFFFFFF),
      shape: const CircleBorder(side: BorderSide(color: AppColors.glassLine)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: iconSize, color: const Color(0xFF31291F)),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Glass capsule used for filter chips and small action buttons.
class GlassPill extends StatelessWidget {
  const GlassPill({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    this.active = false,
    this.height,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final bool active;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppColors.primary : const Color(0x8AFFFFFF),
      shape: StadiumBorder(
        side: BorderSide(color: active ? Colors.transparent : AppColors.glassLine),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: height,
          alignment: Alignment.center,
          padding: padding,
          child: DefaultTextStyle.merge(
            style: TextStyle(
              fontSize: 12.5,
              color: active ? Colors.white : const Color(0xFF392F26),
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Section heading with the small teal bar from the prototype.
class SectionTitle extends StatelessWidget {
  const SectionTitle({super.key, required this.title, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 16, 6, 8),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 14,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 7),
          Text(title,
              style: const TextStyle(
                  fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.ink)),
          const Spacer(),
          if (action != null)
            InkWell(
              onTap: onAction,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Text(action!,
                    style: const TextStyle(fontSize: 12, color: AppColors.warmInk)),
              ),
            ),
        ],
      ),
    );
  }
}