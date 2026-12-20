import 'package:flutter/material.dart';

/// Cohesive, modern blue-gradient design system for Manipur Super-App.
/// Outdoor-readable high contrast with centered responsive layout on desktop & mobile.
class ManipurTheme {
  static const Color navy = Color(0xFF0F2B5B);
  static const Color primaryBlue = Color(0xFF1D4ED8);
  static const Color primaryBlueLight = Color(0xFF0EA5E9);
  static const Color primaryBlueDark = Color(0xFF1E3A8A);
  // Compatibility aliases
  static const Color primaryTeal = primaryBlue;
  static const Color primaryDark = primaryBlueDark;

  static const Color surface = Color(0xFFF1F5F9);
  static const Color surfaceSoft = Color(0xFFEFF6FF);
  static const Color ink = Color(0xFF0F172A);
  static const Color muted = Color(0xFF64748B);
  static const Color border = Color(0xFFE2E8F0);
  static const Color amber = Color(0xFFB45309);
  static const Color amberBg = Color(0xFFFEF3C7);
  static const Color danger = Color(0xFFDC2626);
  static const Color dangerBg = Color(0xFFFEE2E2);
  static const Color okGreen = Color(0xFF15803D);
  static const Color okBg = Color(0xFFDCFCE7);

  static const LinearGradient headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0F2B5B), Color(0xFF1D4ED8), Color(0xFF0EA5E9)],
  );

  static const LinearGradient buttonGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFF1E40AF), Color(0xFF0284C7)],
  );

  static const LinearGradient backgroundGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFEBF3FF), Color(0xFFF8FAFC), Color(0xFFF1F5F9)],
  );

  static Widget gradientAppBarBackground() => const SizedBox.expand(
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: headerGradient),
        ),
      );

  static Widget gradientScaffoldBody({required Widget child}) => SizedBox.expand(
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: backgroundGradient),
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
          border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 1.5),
          boxShadow: shadow
              ? const [
                  BoxShadow(color: Color(0x330F2B5B), blurRadius: 14, offset: Offset(0, 6)),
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
  static Widget pageFrame({required Widget child, double maxWidth = 480}) => Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      );

  /// Sleek card shadow tuned for crisp white surfaces over cool light canvas.
  static List<BoxShadow> softShadow({Color color = const Color(0x141D4ED8)}) => [
        BoxShadow(color: color, blurRadius: 20, offset: const Offset(0, 8)),
        const BoxShadow(color: Color(0x080F172A), blurRadius: 4, offset: Offset(0, 1)),
      ];

  /// Reusable true-gradient primary button (supports disabled + loading states).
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
              ? [
                  const BoxShadow(
                    color: Color(0x331D4ED8),
                    blurRadius: 14,
                    offset: Offset(0, 6),
                  ),
                ]
              : [],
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
                            Icon(icon, color: Colors.white, size: 20),
                            const SizedBox(width: 8),
                          ],
                          Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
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
              const SizedBox(height: 4),
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(color: Color(0xFF16A34A), shape: BoxShape.circle),
              ),
              Container(width: 2, height: 22, color: const Color(0xFFCBD5E1)),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: primaryBlue,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(pickup, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: ink)),
                const SizedBox(height: 14),
                Text(drop, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: ink)),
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
        secondary: primaryBlueLight,
        error: danger,
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: surface,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Colors.white),
      ),
      fontFamily: fontFamily,
      textTheme: TextTheme(
        headlineSmall: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: ink, height: height),
        titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ink, height: height),
        bodyLarge: TextStyle(fontSize: 15, color: ink, height: height),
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
          side: const BorderSide(color: Color(0xFFBFDBFE), width: 1.2),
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
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: border, width: 1),
        ),
      ),
    );
  }
}

String formatInr(int paise) => '₹${(paise / 100).toStringAsFixed(2)}';
