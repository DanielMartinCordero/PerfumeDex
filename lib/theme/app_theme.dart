import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'brand_colors.dart';

/// Temas claro y oscuro de Perfuvia.
class AppTheme {
  AppTheme._(); // constructor privado: solo contiene miembros estáticos

  static final ThemeData light = _build(
    colors:
        ColorScheme.fromSeed(
          seedColor: AppColors.seed,
          brightness: Brightness.light,
        ).copyWith(
          primary: AppColorsLight.primary,
          onPrimary: AppColorsLight.onPrimary,
          primaryContainer: AppColorsLight.primaryContainer,
          onPrimaryContainer: AppColorsLight.onPrimaryContainer,
          secondary: AppColorsLight.secondary,
          onSecondary: AppColorsLight.onSecondary,
          secondaryContainer: AppColorsLight.secondaryContainer,
          onSecondaryContainer: AppColorsLight.onSecondaryContainer,
          tertiary: AppColorsLight.tertiary,
          onTertiary: AppColorsLight.onTertiary,
          tertiaryContainer: AppColorsLight.tertiaryContainer,
          onTertiaryContainer: AppColorsLight.onTertiaryContainer,
          surface: AppColorsLight.surface,
          onSurface: AppColorsLight.onSurface,
          onSurfaceVariant: AppColorsLight.onSurfaceVariant,
          surfaceContainerLowest: AppColorsLight.surfaceContainerLowest,
          surfaceContainerLow: AppColorsLight.surfaceContainerLow,
          surfaceContainer: AppColorsLight.surfaceContainer,
          surfaceContainerHigh: AppColorsLight.surfaceContainerHigh,
          surfaceContainerHighest: AppColorsLight.surfaceContainerHighest,
          outline: AppColorsLight.outline,
          outlineVariant: AppColorsLight.outlineVariant,
          error: AppColorsLight.error,
          onError: AppColorsLight.onError,
          errorContainer: AppColorsLight.errorContainer,
          onErrorContainer: AppColorsLight.onErrorContainer,
        ),
    pageBackground: AppColorsLight.pageBackground,
    card: AppColorsLight.card,
    brand: BrandColors.light,
  );

  static final ThemeData dark = _build(
    colors:
        ColorScheme.fromSeed(
          seedColor: AppColors.seed,
          brightness: Brightness.dark,
        ).copyWith(
          primary: AppColorsDark.primary,
          onPrimary: AppColorsDark.onPrimary,
          primaryContainer: AppColorsDark.primaryContainer,
          onPrimaryContainer: AppColorsDark.onPrimaryContainer,
          secondary: AppColorsDark.secondary,
          onSecondary: AppColorsDark.onSecondary,
          secondaryContainer: AppColorsDark.secondaryContainer,
          onSecondaryContainer: AppColorsDark.onSecondaryContainer,
          tertiary: AppColorsDark.tertiary,
          onTertiary: AppColorsDark.onTertiary,
          tertiaryContainer: AppColorsDark.tertiaryContainer,
          onTertiaryContainer: AppColorsDark.onTertiaryContainer,
          surface: AppColorsDark.surface,
          onSurface: AppColorsDark.onSurface,
          onSurfaceVariant: AppColorsDark.onSurfaceVariant,
          surfaceContainerLowest: AppColorsDark.surfaceContainerLowest,
          surfaceContainerLow: AppColorsDark.surfaceContainerLow,
          surfaceContainer: AppColorsDark.surfaceContainer,
          surfaceContainerHigh: AppColorsDark.surfaceContainerHigh,
          surfaceContainerHighest: AppColorsDark.surfaceContainerHighest,
          outline: AppColorsDark.outline,
          outlineVariant: AppColorsDark.outlineVariant,
          error: AppColorsDark.error,
          onError: AppColorsDark.onError,
          errorContainer: AppColorsDark.errorContainer,
          onErrorContainer: AppColorsDark.onErrorContainer,
        ),
    pageBackground: AppColorsDark.pageBackground,
    card: AppColorsDark.card,
    brand: BrandColors.dark,
  );

  static const String _sans = 'Montserrat';
  static const String _serif = 'BodoniModa';

  // Monta el ThemeData común a los dos temas a partir de su paleta.
  static ThemeData _build({
    required ColorScheme colors,
    required Color pageBackground,
    required Color card,
    required BrandColors brand,
  }) {
    // Base tipográfica de Material 3 con Montserrat; títulos grandes en Bodoni.
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      fontFamily: _sans,
    ).textTheme;

    TextStyle? serif(TextStyle? s) => s?.copyWith(
      fontFamily: _serif,
      fontWeight: FontWeight.w400,
      letterSpacing: -0.2,
    );
    TextStyle? title(TextStyle? s) =>
        s?.copyWith(fontFamily: _sans, fontWeight: FontWeight.w600);

    final textTheme = base.copyWith(
      displayLarge: serif(base.displayLarge),
      displayMedium: serif(base.displayMedium),
      displaySmall: serif(base.displaySmall),
      headlineLarge: serif(base.headlineLarge),
      headlineMedium: serif(base.headlineMedium),
      headlineSmall: serif(base.headlineSmall),
      titleLarge: title(base.titleLarge),
      titleMedium: title(base.titleMedium),
      titleSmall: title(base.titleSmall),
    );

    // Estilo compartido por ElevatedButton y FilledButton.
    final filledStyle = ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? colors.onSurface.withValues(alpha: 0.12)
            : colors.primary,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? colors.onSurface.withValues(alpha: 0.38)
            : colors.onPrimary,
      ),
      elevation: const WidgetStatePropertyAll(0),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontFamily: _sans, fontWeight: FontWeight.w600),
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: colors.brightness,
      colorScheme: colors,
      fontFamily: _sans,
      textTheme: textTheme,
      scaffoldBackgroundColor: pageBackground,
      extensions: [brand],

      appBarTheme: AppBarTheme(
        backgroundColor: pageBackground,
        foregroundColor: colors.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: textTheme.titleLarge?.copyWith(color: colors.onSurface),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(style: filledStyle),
      filledButtonTheme: FilledButtonThemeData(style: filledStyle),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.primary,
          shape: const StadiumBorder(),
          side: BorderSide(color: colors.outline),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: colors.primary),
      ),

      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        side: BorderSide(color: colors.outlineVariant),
        selectedColor: colors.primaryContainer,
        checkmarkColor: colors.onPrimaryContainer,
      ),

      cardTheme: CardThemeData(
        elevation: 0,
        color: card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.primary, width: 2),
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),

      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: card,
        selectedItemColor: colors.primary,
        unselectedItemColor: colors.onSurfaceVariant,
        type: BottomNavigationBarType.fixed,
      ),

      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        indicatorColor: colors.primaryContainer,
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(color: colors.primary),

      dividerTheme: DividerThemeData(color: colors.outlineVariant),
    );
  }
}
