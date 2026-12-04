import 'package:flutter/material.dart';

import 'brand_colors.dart';

/// Atajos para leer el tema: `context.colors.primary`,
/// `context.brand.success`, `context.text.titleLarge`.
extension ThemeContext on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;

  BrandColors get brand =>
      Theme.of(this).extension<BrandColors>() ?? BrandColors.light;

  TextTheme get text => Theme.of(this).textTheme;
}
