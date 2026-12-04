import 'package:flutter/material.dart';

import '../theme/brand_colors.dart';

/// Avisos inferiores con los colores del tema.
///
/// Uso normal: `AppSnackBar.success(context, 'Guardado')`.
/// Si el código guarda el ScaffoldMessenger antes de un `await` (porque el
/// context puede dejar de valer), usa las variantes `...On`:
/// `AppSnackBar.errorOn(messenger, 'No se pudo guardar')`.
class AppSnackBar {
  AppSnackBar._(); // constructor privado: solo contiene miembros estáticos

  static void success(BuildContext context, String message) =>
      successOn(ScaffoldMessenger.of(context), message);

  static void error(BuildContext context, String message) =>
      errorOn(ScaffoldMessenger.of(context), message);

  static void warning(BuildContext context, String message) =>
      warningOn(ScaffoldMessenger.of(context), message);

  /// Aviso neutro: usa los colores por defecto del SnackBarTheme.
  static void info(BuildContext context, String message) =>
      infoOn(ScaffoldMessenger.of(context), message);

  static void successOn(ScaffoldMessengerState messenger, String message) {
    final brand = _brand(messenger);
    _show(messenger, message, brand.success, brand.onSuccess);
  }

  static void errorOn(ScaffoldMessengerState messenger, String message) {
    final colors = Theme.of(messenger.context).colorScheme;
    _show(messenger, message, colors.error, colors.onError);
  }

  static void warningOn(ScaffoldMessengerState messenger, String message) {
    final brand = _brand(messenger);
    _show(messenger, message, brand.warning, brand.onWarning);
  }

  static void infoOn(ScaffoldMessengerState messenger, String message) {
    _show(messenger, message, null, null);
  }

  static BrandColors _brand(ScaffoldMessengerState messenger) =>
      Theme.of(messenger.context).extension<BrandColors>() ?? BrandColors.light;

  static void _show(
    ScaffoldMessengerState messenger,
    String message,
    Color? background,
    Color? foreground,
  ) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: foreground == null ? null : TextStyle(color: foreground),
        ),
        backgroundColor: background,
      ),
    );
  }
}
