import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Значения тёмной темы. Источник для [VizeTokens.dark]; экраны должны брать цвета
/// через тему (`Theme.of(context).colorScheme` или `context.vize`), а не отсюда.
class VizeColors {
  static const bg = Color(0xFF050A08);
  static const bgElevated = Color(0xFF0B1310);
  static const surface = Color(0xFF13211C);
  static const surfaceHighlight = Color(0xFF1C3029);
  static const stroke = Color(0xFF1A2E28);
  static const accent = Color(0xFF0CB880);
  static const accentMuted = Color(0xFF6CE4B4);
  static const accentDim = Color(0xFF3D7A68);
  static const text = Color(0xFFF4FBF7);
  static const textSecondary = Color(0xFFA7B5AF);
  static const textOnAccent = Color(0xFF05241C);
  static const danger = Color(0xFFE84040);
  static const dangerBg = Color(0xFF2A1212);
  static const warning = Color(0xFFFFA42B);
}

class VizeRadii {
  static const pill = 999.0;
  static const card = 8.0;
  static const cover = 6.0;
  static const field = 8.0;
  static const dialog = 12.0;
}

/// Отступы: шкала 4/8/12/16/24/32, боковое поле экрана 16.
class VizeSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const screenH = 16.0;
}

/// Цвета, которых нет в `ColorScheme`. Доступ: `context.vize`.
@immutable
class VizeTokens extends ThemeExtension<VizeTokens> {
  const VizeTokens({
    required this.bgElevated,
    required this.surface,
    required this.surfaceHighlight,
    required this.stroke,
    required this.accentMuted,
    required this.textSecondary,
    required this.dangerBg,
    required this.warning,
    required this.overlayScrim,
  });

  final Color bgElevated;
  final Color surface;
  final Color surfaceHighlight;
  final Color stroke;
  final Color accentMuted;
  final Color textSecondary;
  final Color dangerBg;
  final Color warning;
  final Color overlayScrim;

  static const dark = VizeTokens(
    bgElevated: VizeColors.bgElevated,
    surface: VizeColors.surface,
    surfaceHighlight: VizeColors.surfaceHighlight,
    stroke: VizeColors.stroke,
    accentMuted: VizeColors.accentMuted,
    textSecondary: VizeColors.textSecondary,
    dangerBg: VizeColors.dangerBg,
    warning: VizeColors.warning,
    overlayScrim: Color(0xB3050A08),
  );

  static const light = VizeTokens(
    bgElevated: Color(0xFFFFFFFF),
    surface: Color(0xFFE8F1ED),
    surfaceHighlight: Color(0xFFDCE9E3),
    stroke: Color(0xFFC9DAD2),
    accentMuted: Color(0xFF0CB880),
    textSecondary: Color(0xFF4E5F58),
    dangerBg: Color(0xFFFBE4E4),
    warning: Color(0xFFB26A00),
    overlayScrim: Color(0x730B1310),
  );

  @override
  VizeTokens copyWith({
    Color? bgElevated,
    Color? surface,
    Color? surfaceHighlight,
    Color? stroke,
    Color? accentMuted,
    Color? textSecondary,
    Color? dangerBg,
    Color? warning,
    Color? overlayScrim,
  }) =>
      VizeTokens(
        bgElevated: bgElevated ?? this.bgElevated,
        surface: surface ?? this.surface,
        surfaceHighlight: surfaceHighlight ?? this.surfaceHighlight,
        stroke: stroke ?? this.stroke,
        accentMuted: accentMuted ?? this.accentMuted,
        textSecondary: textSecondary ?? this.textSecondary,
        dangerBg: dangerBg ?? this.dangerBg,
        warning: warning ?? this.warning,
        overlayScrim: overlayScrim ?? this.overlayScrim,
      );

  @override
  VizeTokens lerp(ThemeExtension<VizeTokens>? other, double t) {
    if (other is! VizeTokens) {
      return this;
    }
    return VizeTokens(
      bgElevated: Color.lerp(bgElevated, other.bgElevated, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHighlight: Color.lerp(surfaceHighlight, other.surfaceHighlight, t)!,
      stroke: Color.lerp(stroke, other.stroke, t)!,
      accentMuted: Color.lerp(accentMuted, other.accentMuted, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      dangerBg: Color.lerp(dangerBg, other.dangerBg, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      overlayScrim: Color.lerp(overlayScrim, other.overlayScrim, t)!,
    );
  }
}

extension VizeContext on BuildContext {
  VizeTokens get vize => Theme.of(this).extension<VizeTokens>() ?? VizeTokens.dark;
}

class VizeTheme {
  static const overlayDark = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: VizeColors.bg,
    systemNavigationBarIconBrightness: Brightness.light,
  );

  static const overlayLight = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFFF6FAF8),
    systemNavigationBarIconBrightness: Brightness.dark,
  );

  /// Совместимость: тёмный overlay. Новый код берёт [overlayFor].
  static const overlay = overlayDark;

  static SystemUiOverlayStyle overlayFor(Brightness b) =>
      b == Brightness.dark ? overlayDark : overlayLight;

  /// Алиас до миграции экранов.
  static ThemeData data() => dark();

  static ThemeData dark() => _build(
        brightness: Brightness.dark,
        tokens: VizeTokens.dark,
        scheme: const ColorScheme.dark(
          primary: VizeColors.accent,
          onPrimary: VizeColors.textOnAccent,
          secondary: VizeColors.accentMuted,
          onSecondary: VizeColors.textOnAccent,
          surface: VizeColors.bg,
          onSurface: VizeColors.text,
          error: VizeColors.danger,
          onError: VizeColors.text,
          outline: VizeColors.stroke,
          outlineVariant: VizeColors.stroke,
          surfaceContainerHighest: VizeColors.surface,
        ),
        bg: VizeColors.bg,
      );

  static ThemeData light() => _build(
        brightness: Brightness.light,
        tokens: VizeTokens.light,
        scheme: const ColorScheme.light(
          primary: Color(0xFF08805A),
          onPrimary: Color(0xFFFFFFFF),
          secondary: Color(0xFF0CB880),
          onSecondary: Color(0xFF05241C),
          surface: Color(0xFFF6FAF8),
          onSurface: Color(0xFF0B1310),
          error: Color(0xFFC62828),
          onError: Color(0xFFFFFFFF),
          outline: Color(0xFFC9DAD2),
          outlineVariant: Color(0xFFC9DAD2),
          surfaceContainerHighest: Color(0xFFE8F1ED),
        ),
        bg: const Color(0xFFF6FAF8),
      );

  static ThemeData _build({
    required Brightness brightness,
    required VizeTokens tokens,
    required ColorScheme scheme,
    required Color bg,
  }) {
    final text = scheme.onSurface;
    final isDark = brightness == Brightness.dark;
    final rounded = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(VizeRadii.card),
    );
    const pill = StadiumBorder();
    const buttonText = TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.14);

    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(VizeRadii.field),
          borderSide: BorderSide(color: c, width: w),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: 'Inter',
      colorScheme: scheme,
      extensions: [tokens],
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      splashFactory: InkRipple.splashFactory,
      appBarTheme: AppBarTheme(
        systemOverlayStyle: overlayFor(brightness),
        backgroundColor: bg,
        foregroundColor: text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: tokens.surfaceHighlight,
        contentTextStyle: TextStyle(fontFamily: 'Inter', color: text, fontSize: 14),
        actionTextColor: scheme.primary,
        behavior: SnackBarBehavior.floating,
        shape: rounded,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.bgElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(VizeRadii.dialog)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: tokens.surface,
          disabledForegroundColor: tokens.textSecondary,
          minimumSize: const Size.fromHeight(48),
          shape: pill,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          minimumSize: const Size.fromHeight(48),
          side: BorderSide(color: tokens.textSecondary),
          shape: pill,
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: isDark ? tokens.accentMuted : scheme.primary,
          textStyle: buttonText,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.bgElevated,
        hintStyle: TextStyle(color: tokens.textSecondary),
        labelStyle: TextStyle(color: tokens.textSecondary),
        floatingLabelStyle: TextStyle(color: isDark ? tokens.accentMuted : scheme.primary),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VizeRadii.field),
          borderSide: BorderSide.none,
        ),
        enabledBorder: border(tokens.stroke),
        focusedBorder: border(scheme.primary),
        errorBorder: border(scheme.error),
        focusedErrorBorder: border(scheme.error, 1.4),
        errorStyle: TextStyle(color: scheme.error, fontSize: 12, height: 1.3),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
      dividerColor: tokens.stroke,
      iconTheme: IconThemeData(color: isDark ? tokens.accentMuted : scheme.primary, size: 22),
      textTheme: TextTheme(
        displaySmall: TextStyle(fontSize: 32, fontWeight: FontWeight.w700, height: 1.15, color: text),
        headlineLarge: TextStyle(fontSize: 32, fontWeight: FontWeight.w700, height: 1.15, color: text),
        headlineSmall: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, height: 1.2, color: text),
        headlineMedium: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, height: 1.2, color: text),
        titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, height: 1.3, color: text),
        titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: text),
        bodyMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w400, height: 1.4, color: text),
        bodySmall: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          height: 1.4,
          color: tokens.textSecondary,
        ),
        labelLarge: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.14),
        labelMedium: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        labelSmall: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.1,
          color: scheme.primary,
        ),
      ),
    );
  }
}
