import 'package:flutter/material.dart';

/// Qué versión del logo pintar.
/// - [primary]: P cruzada por PERFUVIA. Splash, login, registro, portada.
/// - [horizontal]: monograma + PERFUVIA en una línea. AppBar y cabeceras.
enum PerfuviaLogoVariant { primary, horizontal }

/// Logo de Perfuvia que elige solo la versión clara u oscura.
///
/// Por defecto mira el brillo del tema ([Theme.of]). Para forzar una
/// versión concreta, se le pasa [dark] explícitamente.
class PerfuviaLogo extends StatelessWidget {
  const PerfuviaLogo({
    super.key,
    this.variant = PerfuviaLogoVariant.primary,
    this.width,
    this.height,
    this.dark,
  });

  final PerfuviaLogoVariant variant;
  final double? width;
  final double? height;

  /// null = según el tema actual.
  final bool? dark;

  /// Ruta del PNG para una variante y un modo.
  static String assetFor(PerfuviaLogoVariant variant, {required bool dark}) {
    final suffix = dark ? '-dark' : '';
    return switch (variant) {
      PerfuviaLogoVariant.primary => 'assets/logo/perfuvia-logo$suffix.png',
      PerfuviaLogoVariant.horizontal =>
        'assets/logo/perfuvia-logo-horizontal$suffix.png',
    };
  }

  @override
  Widget build(BuildContext context) {
    final isDark = dark ?? Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      assetFor(variant, dark: isDark),
      width: width,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Perfuvia',
    );
  }
}
