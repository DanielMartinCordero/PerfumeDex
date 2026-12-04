import 'package:flutter/material.dart';

/// Paleta de Perfuvia. Valores fijos de los temas claro y oscuro.
/// Los widgets no deben usarla directamente: que lean el tema con
/// `context.colors` o `context.brand` (ver theme_context.dart).
class AppColors {
  AppColors._(); // constructor privado: solo contiene miembros estáticos

  // Color semilla del ColorScheme (el petróleo de la marca).
  static const Color seed = Color(0xFF0E5361);
}

/// Colores del tema claro.
class AppColorsLight {
  AppColorsLight._(); // constructor privado: solo contiene miembros estáticos

  static const Color primary = Color(0xFF0E5361);
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color primaryContainer = Color(0xFFCFE6EA);
  static const Color onPrimaryContainer = Color(0xFF062E36);

  static const Color secondary = Color(0xFF4F6367);
  static const Color onSecondary = Color(0xFFFFFFFF);
  static const Color secondaryContainer = Color(0xFFDCE6E8);
  static const Color onSecondaryContainer = Color(0xFF0E1F23);

  static const Color tertiary = Color(0xFF673AB7);
  static const Color onTertiary = Color(0xFFFFFFFF);
  static const Color tertiaryContainer = Color(0xFFEADDFF);
  static const Color onTertiaryContainer = Color(0xFF22005D);

  static const Color surface = Color(0xFFFBFCFC);
  static const Color onSurface = Color(0xFF101617);
  static const Color onSurfaceVariant = Color(0xFF626D6F);
  static const Color surfaceContainerLowest = Color(0xFFFFFFFF);
  static const Color surfaceContainerLow = Color(0xFFF4F7F7);
  static const Color surfaceContainer = Color(0xFFEFF3F3);
  static const Color surfaceContainerHigh = Color(0xFFE8EDED);
  static const Color surfaceContainerHighest = Color(0xFFE0E6E6);

  static const Color outline = Color(0xFF8A9597);
  static const Color outlineVariant = Color(0xFFE0E6E6);

  static const Color error = Color(0xFFB3261E);
  static const Color onError = Color(0xFFFFFFFF);
  static const Color errorContainer = Color(0xFFF9DEDC);
  static const Color onErrorContainer = Color(0xFF410E0B);

  // Fondo de página (Scaffold) y de las tarjetas.
  static const Color pageBackground = Color(0xFFF4F7F7);
  static const Color card = Color(0xFFFFFFFF);
}

/// Colores del tema oscuro.
class AppColorsDark {
  AppColorsDark._(); // constructor privado: solo contiene miembros estáticos

  static const Color primary = Color(0xFF62B6C4);
  static const Color onPrimary = Color(0xFF00343D);
  static const Color primaryContainer = Color(0xFF0E4D59);
  static const Color onPrimaryContainer = Color(0xFFCFE6EA);

  static const Color secondary = Color(0xFFB3C7CB);
  static const Color onSecondary = Color(0xFF1E3337);
  static const Color secondaryContainer = Color(0xFF26373A);
  static const Color onSecondaryContainer = Color(0xFFDCE6E8);

  static const Color tertiary = Color(0xFFB39DDB);
  static const Color onTertiary = Color(0xFF381E72);
  static const Color tertiaryContainer = Color(0xFF4F2B9A);
  static const Color onTertiaryContainer = Color(0xFFEADDFF);

  static const Color surface = Color(0xFF0B0E0F);
  static const Color onSurface = Color(0xFFEEF3F3);
  static const Color onSurfaceVariant = Color(0xFF94A0A2);
  static const Color surfaceContainerLowest = Color(0xFF0B0E0F);
  static const Color surfaceContainerLow = Color(0xFF101516);
  static const Color surfaceContainer = Color(0xFF151B1C);
  static const Color surfaceContainerHigh = Color(0xFF1D2527);
  static const Color surfaceContainerHighest = Color(0xFF243032);

  static const Color outline = Color(0xFF6F7B7D);
  static const Color outlineVariant = Color(0xFF243032);

  static const Color error = Color(0xFFF2B8B5);
  static const Color onError = Color(0xFF601410);
  static const Color errorContainer = Color(0xFF8C1D18);
  static const Color onErrorContainer = Color(0xFFF9DEDC);

  // Fondo de página (Scaffold) y de las tarjetas.
  static const Color pageBackground = Color(0xFF0B0E0F);
  static const Color card = Color(0xFF151B1C);
}
