import 'package:flutter/material.dart';

/// Colores propios de Perfuvia que no existen en el ColorScheme de Material.
/// Se leen con `context.brand` (ver theme_context.dart).
@immutable
class BrandColors extends ThemeExtension<BrandColors> {
  const BrandColors({
    required this.photoBackground,
    required this.success,
    required this.onSuccess,
    required this.warning,
    required this.onWarning,
    required this.mapMarker,
    required this.mutedOnAura,
    required this.auraBase,
    required this.auraBlobs,
  });

  /// Fondo detrás de las fotos de perfume (suelen venir con fondo blanco).
  final Color photoBackground;

  /// Mensajes y estados de éxito.
  final Color success;

  /// Texto e iconos encima de [success].
  final Color onSuccess;

  /// Avisos.
  final Color warning;

  /// Texto e iconos encima de [warning].
  final Color onWarning;

  /// Marcadores del mapa. Es igual en los dos temas porque el mapa OSM
  /// siempre se pinta claro.
  final Color mapMarker;

  /// Texto secundario sobre la nube de color (aura).
  final Color mutedOnAura;

  /// Los 3 colores del degradado base del aura.
  final List<Color> auraBase;

  /// Los 4 colores de las manchas del aura.
  final List<Color> auraBlobs;

  static const BrandColors light = BrandColors(
    photoBackground: Color(0xFFFFFFFF),
    success: Color(0xFF2E7D32),
    onSuccess: Color(0xFFFFFFFF),
    warning: Color(0xFFB26A00),
    onWarning: Color(0xFFFFFFFF),
    mapMarker: Color(0xFF0E5361),
    mutedOnAura: Color(0xFF3F4A4C),
    auraBase: [Color(0xFFD6EAEE), Color(0xFFEEF3F5), Color(0xFFEBE2F8)],
    auraBlobs: [
      Color(0xD97D46F0), // 85 %
      Color(0xC70F87A0), // 78 %
      Color(0xF2FFFFFF), // 95 %
      Color(0xB846BED2), // 72 %
    ],
  );

  static const BrandColors dark = BrandColors(
    photoBackground: Color(0xFFE7ECEC),
    success: Color(0xFF81C784),
    onSuccess: Color(0xFF0B0E0F), // en oscuro el fondo es claro: texto oscuro
    warning: Color(0xFFFFB74D),
    onWarning: Color(0xFF0B0E0F),
    mapMarker: Color(0xFF0E5361),
    mutedOnAura: Color(0xFFC2CCCE),
    auraBase: [Color(0xFF061B1F), Color(0xFF0A1417), Color(0xFF1A1033)],
    auraBlobs: [
      Color(0xE68C55F0), // 90 %
      Color(0xCC1EA5BE), // 80 %
      Color(0x616EC8D7), // 38 %
      Color(0xB36E3CC8), // 70 %
    ],
  );

  @override
  BrandColors copyWith({
    Color? photoBackground,
    Color? success,
    Color? onSuccess,
    Color? warning,
    Color? onWarning,
    Color? mapMarker,
    Color? mutedOnAura,
    List<Color>? auraBase,
    List<Color>? auraBlobs,
  }) {
    return BrandColors(
      photoBackground: photoBackground ?? this.photoBackground,
      success: success ?? this.success,
      onSuccess: onSuccess ?? this.onSuccess,
      warning: warning ?? this.warning,
      onWarning: onWarning ?? this.onWarning,
      mapMarker: mapMarker ?? this.mapMarker,
      mutedOnAura: mutedOnAura ?? this.mutedOnAura,
      auraBase: auraBase ?? this.auraBase,
      auraBlobs: auraBlobs ?? this.auraBlobs,
    );
  }

  @override
  BrandColors lerp(ThemeExtension<BrandColors>? other, double t) {
    if (other is! BrandColors) return this;
    return BrandColors(
      photoBackground: Color.lerp(photoBackground, other.photoBackground, t)!,
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      mapMarker: Color.lerp(mapMarker, other.mapMarker, t)!,
      mutedOnAura: Color.lerp(mutedOnAura, other.mutedOnAura, t)!,
      auraBase: _lerpList(auraBase, other.auraBase, t),
      auraBlobs: _lerpList(auraBlobs, other.auraBlobs, t),
    );
  }

  // Interpola dos listas elemento a elemento. Si no miden lo mismo,
  // salta de una a otra a mitad de la transición.
  static List<Color> _lerpList(List<Color> a, List<Color> b, double t) {
    if (a.length != b.length) return t < 0.5 ? a : b;
    return List<Color>.generate(a.length, (i) => Color.lerp(a[i], b[i], t)!);
  }
}
