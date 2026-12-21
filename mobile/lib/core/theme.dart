import 'package:flutter/material.dart';

/// Brand red is for actions only. Money and status have their own colours, so
/// a red button is never mistaken for a debt.
abstract final class AppColors {
  static const brand = Color(0xFFD0004B);
  static const brandSoft = Color(0xFFFDEBF1);
  static const ink = Color(0xFF211A1E);
  static const muted = Color(0xFF665D62);
  static const line = Color(0xFFE6E1E3);
  static const page = Color(0xFFF6F4F5);
  static const neutralSoft = Color(0xFFEFEBED);
  static const good = Color(0xFF1B7340);
  static const goodSoft = Color(0xFFE4F4EA);
  static const waiting = Color(0xFF9A4B00);
  static const waitingSoft = Color(0xFFFFF0DC);
  static const error = Color(0xFFB3261E);
  static const errorSoft = Color(0xFFFCE9E7);
}

const _font = 'NotoSansSinhala';
const _radius = BorderRadius.all(Radius.circular(12));

OutlineInputBorder _inputBorder(Color color, [double width = 1]) =>
    OutlineInputBorder(
      borderRadius: _radius,
      borderSide: BorderSide(color: color, width: width),
    );

ThemeData appTheme() {
  TextStyle style(double size, FontWeight weight, {Color? color}) => TextStyle(
    // Buttons and bars do not take the font of the theme by themselves.
    fontFamily: _font,
    fontSize: size,
    fontWeight: weight,
    height: 1.35,
    letterSpacing: 0,
    wordSpacing: -size * 0.1, // the spaces of this font are wide
    color: color ?? AppColors.ink,
  );
  const regular = FontWeight.w400;
  const semiBold = FontWeight.w600;
  const bold = FontWeight.w700;
  final text = TextTheme(
    headlineMedium: style(28, bold),
    headlineSmall: style(24, bold),
    titleLarge: style(20, bold),
    titleMedium: style(16, semiBold),
    titleSmall: style(14, semiBold),
    bodyLarge: style(16, regular),
    bodyMedium: style(14, regular),
    bodySmall: style(13, regular, color: AppColors.muted),
    labelLarge: style(16, semiBold),
    labelMedium: style(13, semiBold),
    labelSmall: style(12, semiBold),
  );
  const buttonShape = RoundedRectangleBorder(borderRadius: _radius);
  const buttonSize = Size(64, 48);
  const buttonPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 10);
  return ThemeData(
    fontFamily: _font,
    colorScheme: ColorScheme.fromSeed(seedColor: AppColors.brand).copyWith(
      primary: AppColors.brand,
      onPrimary: Colors.white,
      primaryContainer: AppColors.brandSoft,
      onPrimaryContainer: AppColors.brand,
      secondaryContainer: AppColors.brandSoft,
      onSecondaryContainer: AppColors.brand,
      surface: Colors.white,
      onSurface: AppColors.ink,
      onSurfaceVariant: AppColors.muted,
      outline: const Color(0xFF8D8389),
      outlineVariant: AppColors.line,
      error: AppColors.error,
    ),
    scaffoldBackgroundColor: AppColors.page,
    textTheme: text,
    appBarTheme: AppBarThemeData(
      backgroundColor: Colors.white,
      foregroundColor: AppColors.ink,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 60,
      titleTextStyle: text.titleLarge,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      errorMaxLines: 3,
      helperMaxLines: 3,
      border: _inputBorder(AppColors.line),
      enabledBorder: _inputBorder(const Color(0xFFCFC7CB)),
      focusedBorder: _inputBorder(AppColors.brand, 2),
      errorBorder: _inputBorder(AppColors.error),
      focusedErrorBorder: _inputBorder(AppColors.error, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: buttonShape,
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: buttonShape,
        backgroundColor: Colors.white,
        foregroundColor: AppColors.ink,
        side: const BorderSide(color: Color(0xFFCFC7CB)),
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: buttonSize,
        shape: buttonShape,
        textStyle: text.labelLarge,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        minimumSize: buttonSize,
        backgroundColor: Colors.white,
        foregroundColor: AppColors.ink,
        selectedBackgroundColor: AppColors.brandSoft,
        selectedForegroundColor: AppColors.brand,
        side: const BorderSide(color: Color(0xFFCFC7CB)),
        shape: buttonShape,
        textStyle: text.titleSmall,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: AppColors.brand,
      foregroundColor: Colors.white,
      extendedTextStyle: text.labelLarge,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppColors.brandSoft,
      height: 72,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 26,
          color: states.contains(WidgetState.selected)
              ? AppColors.brand
              : AppColors.muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelSmall?.copyWith(
          color: states.contains(WidgetState.selected)
              ? AppColors.brand
              : AppColors.muted,
        ),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: AppColors.brand,
      unselectedLabelColor: AppColors.muted,
      labelStyle: text.titleSmall,
      unselectedLabelStyle: text.titleSmall,
      labelPadding: const EdgeInsets.symmetric(horizontal: 6),
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: AppColors.line,
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: _radius),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      shape: buttonShape,
      contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.line,
      thickness: 1,
      space: 1,
    ),
  );
}
