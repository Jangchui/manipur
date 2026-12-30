import 'package:flutter/material.dart';

/// Refined, modern design system for Manipur Super-App.
/// Original mobility cobalt + transit teal identity over calm neutral surfaces,
/// tuned for high outdoor contrast, first-time smartphone clarity, and low-data devices.
class ManipurTheme {
  // Core brand identity (mobility cobalt + deep slate navy)
  static const Color navy = Color(0xFF0B1F3A);
  static const Color primaryBlue = Color(0xFF1A56DB);
  static const Color primaryBlueLight = Color(0xFF0D9488);
  static const Color primaryBlueDark = Color(0xFF1E3A8A);
  // Compatibility aliases
  static const Color primaryTeal = Color(0xFF0D9488);
  static const Color primaryDark = primaryBlueDark;

  // Service category accents (cohesive soft tint + legible foreground)
  static const Color rideColor = Color(0xFF1A56DB);
  static const Color rideBg = Color(0xFFEFF4FF);
  static const Color transitColor = Color(0xFF0D9488);
  static const Color transitBg = Color(0xFFECFDF5);
  static const Color foodColor = Color(0xFFC2410C);
  static const Color foodBg = Color(0xFFFFF4ED);
  static const Color parcelColor = Color(0xFFB45309);
  static const Color parcelBg = Color(0xFFFFFBEB);
  static const Color moreColor = Color(0xFF475569);
  static const Color moreBg = Color(0xFFF1F5F9);

  // Neutral surfaces & high-contrast typography
  static const Color surface = Color(0xFFF6F8FB);
  static const Color surfaceSoft = Color(0xFFEFF4FF);
  static const Color surfaceElevated = Color(0xFFFFFFFF);
  static const Color ink = Color(0xFF0F172A);
  static const Color inkSecondary = Color(0xFF334155);
  static const Color muted = Color(0xFF64748B);
  static const Color border = Color(0xFFE6ECF2);
  static const Color borderStrong = Color(0xFFCBD5E1);

  // Spacing & radius tokens (consistent 4pt grid across all apps)
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double radiusSm = 10;
  static const double radiusMd = 14;
  static const double radiusLg = 18;
  static const double radiusXl = 22;
  static const Duration animFast = Duration(milliseconds: 160);
  static const Duration animNormal = Duration(milliseconds: 240);

  // Semantic feedback
  static const Color amber = Color(0xFFB45309);
  static const Color amberBg = Color(0xFFFEF3C7);
  static const Color amberBorder = Color(0xFFFCD34D);
  static const Color danger = Color(0xFFDC2626);
  static const Color dangerBg = Color(0xFFFEE2E2);
  static const Color dangerBorder = Color(0xFFFECACA);
  static const Color okGreen = Color(0xFF15803D);
  static const Color onlineGreen = Color(0xFF16A34A);
  static const Color okBg = Color(0xFFDCFCE7);
  static const Color okBorder = Color(0xFF86EFAC);
  static const Color infoBorder = Color(0xFFBFDBFE);

  static const LinearGradient headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0B1F3A), Color(0xFF1743B5)],
  );

  static const LinearGradient buttonGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFF1A56DB), Color(0xFF1D4ED8)],
  );

  static const LinearGradient foodGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFC2410C), Color(0xFFEA580C)],
  );

  static const LinearGradient parcelGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFB45309), Color(0xFFD97706)],
  );

  static const LinearGradient successGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFF15803D), Color(0xFF16A34A)],
  );

  static const LinearGradient backgroundGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFF6F8FB), Color(0xFFF4F6FA)],
  );

  static Widget gradientAppBarBackground() => const SizedBox.expand(
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: headerGradient),
        ),
      );

  static Widget gradientScaffoldBody({required Widget child}) => SizedBox.expand(
        child: ColoredBox(
          color: surface,
          child: child,
        ),
      );

  /// Reusable circular brand logo backed by `packages/manipur_core/assets/logo.png`.
  static Widget brandLogo({double size = 76, double padding = 4, bool shadow = true}) =>
      Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(padding),
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.5),
          boxShadow: shadow
              ? const [
                  BoxShadow(color: Color(0x260B1F3A), blurRadius: 16, offset: Offset(0, 6)),
                ]
              : const [],
        ),
        child: ClipOval(
          child: Image.asset(
            'packages/manipur_core/assets/logo.png',
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Icon(
              Icons.directions_car_rounded,
              size: size * 0.52,
              color: primaryBlue,
            ),
          ),
        ),
      );

  /// Centers content cleanly on wide desktop windows while filling mobile screens.
  static Widget pageFrame({required Widget child, double maxWidth = 520}) => Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      );

  /// Soft neutral ambient shadow for clean white cards.
  static List<BoxShadow> softShadow({Color color = const Color(0x0D0F172A)}) => [
        BoxShadow(color: color, blurRadius: 18, offset: const Offset(0, 6)),
        const BoxShadow(color: Color(0x060F172A), blurRadius: 3, offset: Offset(0, 1)),
      ];

  /// Subtle floating elevation for map overlays and bottom sheets.
  static List<BoxShadow> floatingShadow() => const [
        BoxShadow(color: Color(0x1C0F172A), blurRadius: 20, offset: Offset(0, 6)),
        BoxShadow(color: Color(0x0A0F172A), blurRadius: 4, offset: Offset(0, 2)),
      ];

  /// Refined primary button (supports disabled + loading states).
  static Widget gradientButton({
    required String label,
    required VoidCallback? onPressed,
    IconData? icon,
    bool loading = false,
    double height = 52,
    Gradient? gradient,
  }) {
    final enabled = onPressed != null && !loading;
    return Opacity(
      opacity: enabled ? 1.0 : 0.55,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: gradient ?? buttonGradient,
          borderRadius: BorderRadius.circular(14),
          boxShadow: enabled
              ? const [
                  BoxShadow(
                    color: Color(0x241A56DB),
                    blurRadius: 12,
                    offset: Offset(0, 5),
                  ),
                ]
              : const [],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: enabled ? onPressed : null,
            child: SizedBox(
              height: height,
              width: double.infinity,
              child: Center(
                child: loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (icon != null) ...[
                            Icon(icon, color: Colors.white, size: 19),
                            const SizedBox(width: 8),
                          ],
                          Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.15,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Visual pickup -> destination vertical indicator.
  static Widget routeTimeline({required String pickup, required String drop}) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              const SizedBox(height: 5),
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(color: Color(0xFF16A34A), shape: BoxShape.circle),
              ),
              Container(width: 1.5, height: 22, color: borderStrong),
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: primaryBlue,
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pickup,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: ink),
                ),
                const SizedBox(height: 12),
                Text(
                  drop,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: ink),
                ),
              ],
            ),
          ),
        ],
      );

  static ThemeData light({bool isMeitei = false}) {
    final fontFamily = isMeitei ? 'NotoSansMeeteiMayek' : null;
    final height = isMeitei ? 1.50 : 1.35;

    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primaryBlue,
        primary: primaryBlue,
        secondary: transitColor,
        error: danger,
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: surface,
      dividerColor: border,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: rideBg,
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? primaryBlue : muted,
            fontFamily: fontFamily,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 23,
            color: selected ? primaryBlue : muted,
          );
        }),
      ),
      fontFamily: fontFamily,
      textTheme: TextTheme(
        headlineSmall: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: ink, height: height, letterSpacing: -0.3),
        titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ink, height: height, letterSpacing: -0.2),
        titleMedium: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: ink, height: height),
        bodyLarge: TextStyle(fontSize: 14.5, color: ink, height: height),
        bodyMedium: TextStyle(fontSize: 13, color: muted, height: height),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryBlue,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size.fromHeight(50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFamily: fontFamily),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primaryBlue,
          side: const BorderSide(color: borderStrong, width: 1.1),
          minimumSize: const Size.fromHeight(46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, fontFamily: fontFamily),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: primaryBlue, width: 1.6),
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: border, width: 1),
        ),
      ),
    );
  }
}

String formatInr(int paise) => '₹${(paise / 100).toStringAsFixed(2)}';

String formatInrCompact(int paise) {
  if (paise % 100 == 0) return '₹${paise ~/ 100}';
  return '₹${(paise / 100).toStringAsFixed(2)}';
}
