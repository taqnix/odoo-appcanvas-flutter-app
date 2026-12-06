// Tokens → Material ThemeData (+ TokenExtension so blocks read `context.tokens`).
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/json.dart';
import '../contracts.dart';
import '../icons.dart';
import 'tokens.dart';

final Set<String> _badFamilies = {};

/// google_fonts loader with graceful fallback: unknown families and offline devices keep the system font.
TextStyle googleFont(String family, TextStyle base) {
  if (_badFamilies.contains(family)) return base;
  try {
    return GoogleFonts.getFont(family, textStyle: base);
  } catch (_) {
    _badFamilies.add(family);
    if (kDebugMode) debugPrint('[appcanvas] font "$family" unavailable, using the system font');
    return base;
  }
}

ThemeData buildThemeData(AppTokens t) {
  final dark = t.dark;
  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: t.primary,
    onPrimary: t.onPrimary,
    secondary: t.secondary,
    onSecondary: t.onSecondary,
    error: t.error,
    onError: onColor(t.error),
    surface: t.background,
    onSurface: t.textColor,
    onSurfaceVariant: t.textMuted,
    surfaceContainerLowest: t.background,
    surfaceContainerLow: t.surface,
    surfaceContainer: t.surface,
    surfaceContainerHigh: t.surfaceAlt,
    surfaceContainerHighest: t.surfaceAlt,
    outline: t.border,
    outlineVariant: t.border,
  );
  final textTheme = TextTheme(
    displayLarge: t.text('displayLarge'),
    displayMedium: t.text('displayMedium'),
    headlineSmall: t.text('headline'),
    titleLarge: t.text('title'),
    titleMedium: t.text('subtitle'),
    titleSmall: t.text('label'),
    bodyLarge: t.text('body'),
    bodyMedium: t.text('body'),
    bodySmall: t.text('bodySmall'),
    labelLarge: t.text('button'),
    labelMedium: t.text('label'),
    labelSmall: t.text('caption'),
  );
  final appBar = t.component('appBar');
  final input = t.component('input');
  final inputRadius = BorderRadius.circular(t.inputRadius);
  final filled = str(input['variant']) == 'filled';
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius));
  final buttonSize = Size(64, t.buttonHeight);
  return ThemeData(
    useMaterial3: true,
    brightness: scheme.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.background,
    canvasColor: t.background,
    dividerColor: t.border,
    fontFamily: t.text('body').fontFamily,
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    iconTheme: IconThemeData(color: t.textColor),
    appBarTheme: AppBarTheme(
      backgroundColor: t.background,
      foregroundColor: t.textColor,
      surfaceTintColor: Colors.transparent,
      elevation: dblOf(appBar['elevation']),
      scrolledUnderElevation: dblOf(appBar['elevation']),
      centerTitle: boolOf(appBar['centerTitle']),
      titleTextStyle: t.text('title'),
    ),
    dividerTheme: DividerThemeData(color: t.border, thickness: 1, space: 1),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: buttonSize, shape: buttonShape, textStyle: t.text('button'))),
    elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(minimumSize: buttonSize, shape: buttonShape, textStyle: t.text('button'))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: buttonSize, shape: buttonShape, textStyle: t.text('button'), side: BorderSide(color: t.border))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(textStyle: t.text('label'))),
    inputDecorationTheme: InputDecorationTheme(
      filled: filled,
      fillColor: filled ? t.surfaceAlt : t.background,
      border: OutlineInputBorder(borderRadius: inputRadius, borderSide: filled ? BorderSide.none : BorderSide(color: t.border)),
      enabledBorder: OutlineInputBorder(borderRadius: inputRadius, borderSide: filled ? BorderSide.none : BorderSide(color: t.border)),
      focusedBorder: OutlineInputBorder(borderRadius: inputRadius, borderSide: BorderSide(color: t.primary, width: 1.5)),
      errorBorder: OutlineInputBorder(borderRadius: inputRadius, borderSide: BorderSide(color: t.error)),
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: (dblOf(input['height'], 48) - 20) / 2),
      hintStyle: t.text('body').copyWith(color: t.textMuted),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: t.background, surfaceTintColor: Colors.transparent, showDragHandle: false),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.primary),
    extensions: [TokenExtension(t), IconSetExtension(t.iconSet)],
  );
}
