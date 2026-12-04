import 'package:flutter/material.dart';

import '../services/preferences_service.dart';

/// Guarda qué tema usa la app (sistema, claro u oscuro) y avisa al
/// MaterialApp cuando cambia. Se recuerda entre sesiones.
class ThemeController extends ChangeNotifier {
  ThemeController._();

  static final ThemeController instance = ThemeController._();

  ThemeMode _mode = ThemeMode.system;

  ThemeMode get mode => _mode;

  /// Lee el modo guardado. Llamar tras PreferencesService.init().
  void load() {
    _mode = _parse(PreferencesService.themeMode);
  }

  /// Cambia el modo, lo guarda y repinta la app.
  Future<void> setMode(ThemeMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    notifyListeners();
    await PreferencesService.setThemeMode(mode.name);
  }

  /// Alterna entre claro y oscuro partiendo del brillo que se ve ahora
  /// (útil cuando el modo es "sistema").
  Future<void> toggle(Brightness current) {
    return setMode(
      current == Brightness.dark ? ThemeMode.light : ThemeMode.dark,
    );
  }

  //pasamos a texto el modo de tema
  static ThemeMode _parse(String? value) {
    return ThemeMode.values.firstWhere(
      (m) => m.name == value,
      orElse: () => ThemeMode.system,
    );
  }
}
