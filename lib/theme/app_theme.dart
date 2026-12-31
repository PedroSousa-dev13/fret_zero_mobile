import 'package:flutter/material.dart';

/// Studio/rack design tokens: flat, matte, high-contrast neutral greys.
/// No gradients and no shadows anywhere in the UI.
abstract final class AppColors {
  /// Main window background.
  static const background = Color(0xFF0B0C0E);

  /// Top and bottom bars (and sheets).
  static const panel = Color(0xFF13151A);
  static const panelBorder = Color(0xFF232730);

  /// Inactive buttons and secondary surfaces.
  static const surface = Color(0xFF191C23);
  static const surfaceBorder = Color(0xFF262A34);

  static const textPrimary = Color(0xFFF2F4F7);
  static const textSecondary = Color(0xFF8A909E);
  static const textDisabled = Color(0xFF5A6170);

  /// Active/selected UI state: solid white with dark ink.
  static const active = Color(0xFFF2F4F7);
  static const onActive = Color(0xFF0B0C0E);

  // Functional colours — used exclusively for tuning state.
  static const inTune = Color(0xFF22C55E);
  static const close = Color(0xFFF59E0B);
  static const outOfTune = Color(0xFFE5484D);
  static const tickInactive = Color(0xFF2C313C);
}

/// Small, consistent corner radii (4–8px).
abstract final class AppRadius {
  static const sm = 4.0;
  static const md = 6.0;
  static const lg = 8.0;
}

abstract final class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
}

/// Functional tuning-state colours: solid green inside the in-tune window,
/// solid amber within ±15 cents (and for the wrong-string warning), solid
/// red beyond that.
abstract final class AppTuningColors {
  static const closeBandCents = 15.0;

  static Color forCents(
    double? cents, {
    required bool inTune,
    required bool wrongString,
  }) {
    if (inTune) return AppColors.inTune;
    if (wrongString) return AppColors.close;
    final abs = cents?.abs();
    if (abs != null && abs <= closeBandCents) return AppColors.close;
    return AppColors.outOfTune;
  }
}

/// Typography helpers. The UI uses the system sans-serif everywhere; numeric
/// readouts use a monospaced stack with tabular figures so digits never
/// shift horizontally while updating.
abstract final class AppTypography {
  static const _monoFamily = 'Consolas';
  static const _monoFallback = <String>[
    'SF Mono',
    'Menlo',
    'Roboto Mono',
    'monospace',
  ];

  static const tabular = <FontFeature>[FontFeature.tabularFigures()];

  static TextStyle mono({
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w500,
    Color? color,
    double? letterSpacing,
    double? height,
  }) {
    return TextStyle(
      fontFamily: _monoFamily,
      fontFamilyFallback: _monoFallback,
      fontFeatures: tabular,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    );
  }
}

ThemeData buildAppTheme() {
  const scheme = ColorScheme.dark(
    primary: AppColors.textPrimary,
    onPrimary: AppColors.onActive,
    secondary: AppColors.textSecondary,
    onSecondary: AppColors.onActive,
    surface: AppColors.surface,
    onSurface: AppColors.textPrimary,
    onSurfaceVariant: AppColors.textSecondary,
    error: AppColors.outOfTune,
    onError: AppColors.onActive,
    outline: AppColors.surfaceBorder,
    outlineVariant: AppColors.panelBorder,
    surfaceTint: Colors.transparent,
    surfaceContainerLowest: AppColors.panel,
    surfaceContainerLow: AppColors.panel,
    surfaceContainer: AppColors.surface,
    surfaceContainerHigh: AppColors.surface,
    surfaceContainerHighest: AppColors.surface,
  );

  final textTheme = ThemeData.dark(useMaterial3: true).textTheme.apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    canvasColor: AppColors.surface,
    textTheme: textTheme,
    // Flat, instant feedback: no ripple splash, just a subtle hover tint.
    splashColor: Colors.transparent,
    highlightColor: const Color(0x14F2F4F7),
    hoverColor: const Color(0x0DF2F4F7),
    focusColor: const Color(0x1AF2F4F7),
    iconTheme: const IconThemeData(color: AppColors.textSecondary, size: 18),
    dividerTheme: const DividerThemeData(
      color: AppColors.panelBorder,
      thickness: 1,
      space: 1,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.panel,
      foregroundColor: AppColors.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 52,
      titleSpacing: 16,
      titleTextStyle: const TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.4,
        color: AppColors.textPrimary,
      ),
      shape: const Border(
        bottom: BorderSide(color: AppColors.panelBorder, width: 1),
      ),
      iconTheme: const IconThemeData(color: AppColors.textSecondary, size: 20),
    ),
    cardTheme: CardThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shadowColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: const BorderSide(color: AppColors.surfaceBorder),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.panel,
      modalBackgroundColor: AppColors.panel,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
        side: BorderSide(color: AppColors.panelBorder),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: const BorderSide(color: AppColors.surfaceBorder),
      ),
      textStyle: const TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: AppColors.textPrimary,
      inactiveTrackColor: AppColors.tickInactive,
      thumbColor: AppColors.textPrimary,
      overlayColor: Color(0x14F2F4F7),
      valueIndicatorColor: AppColors.surface,
      valueIndicatorTextStyle: TextStyle(
        color: AppColors.textPrimary,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      activeTickMarkColor: Colors.transparent,
      inactiveTickMarkColor: Colors.transparent,
      trackHeight: 3,
      thumbShape: RoundSliderThumbShape(
        enabledThumbRadius: 6,
        elevation: 0,
        pressedElevation: 0,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.onActive
            : AppColors.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.textPrimary
            : AppColors.tickInactive,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.textPrimary
            : AppColors.surfaceBorder,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.textPrimary,
        foregroundColor: AppColors.onActive,
        disabledBackgroundColor: AppColors.surface,
        disabledForegroundColor: AppColors.textDisabled,
        elevation: 0,
        shadowColor: Colors.transparent,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        textStyle: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.1,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.textPrimary,
        disabledForegroundColor: AppColors.textDisabled,
        backgroundColor: AppColors.surface,
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        side: const BorderSide(color: AppColors.surfaceBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.textPrimary,
        disabledForegroundColor: AppColors.textDisabled,
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
      floatingLabelStyle: const TextStyle(color: AppColors.textPrimary),
      hintStyle: const TextStyle(color: AppColors.textDisabled),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: const BorderSide(color: AppColors.surfaceBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: const BorderSide(color: AppColors.surfaceBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: const BorderSide(color: AppColors.textPrimary, width: 1.5),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      textColor: AppColors.textPrimary,
      iconColor: AppColors.textSecondary,
      titleTextStyle: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: AppColors.textPrimary,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.surface,
      elevation: 0,
      contentTextStyle: const TextStyle(
        color: AppColors.textPrimary,
        fontSize: 13,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: const BorderSide(color: AppColors.surfaceBorder),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.surfaceBorder),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      textStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 12),
      waitDuration: const Duration(milliseconds: 400),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: AppColors.textPrimary,
      selectionColor: Color(0x33F2F4F7),
      selectionHandleColor: AppColors.textPrimary,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      thumbColor: const WidgetStatePropertyAll(AppColors.tickInactive),
    ),
  );
}
