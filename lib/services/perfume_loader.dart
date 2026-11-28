import 'package:flutter/foundation.dart';

import '../models/perfume.dart';
import 'red/perfume_repository.dart';

/// Carga un perfume para las pantallas reales a través del repositorio
/// compartido (PerfumeRepository.instance), en vez de leerlo cada pantalla por
/// su cuenta de Firestore.
///
/// Lo que se gana:
/// - si la ficha y el armario piden el mismo perfume a la vez, sale UNA sola
///   petición (protección contra duplicados);
/// - nunca van más de 4 peticiones a la vez (los huecos de la cola);
/// - lo que mira el usuario (la ficha) pasa delante de lo que carga el armario
///   en segundo plano, sin que el armario se quede parado (aging);
/// - los fallos temporales se reintentan solos (200, 400, 800 ms).
///
/// Igual que PerfumesService.getPerfumeById, devuelve null si el perfume no
/// existe o la carga falla: las pantallas ya saben pintar ese caso.
class PerfumeLoader {
  PerfumeLoader._();

  /// Para la ficha de detalle: prioridad de usuario.
  static Future<Perfume?> forDetail(String perfumeId) =>
      _toPerfume(perfumeId, CatalogDetailLoader().load(perfumeId));

  /// Para las tarjetas del armario: prioridad de fondo.
  static Future<Perfume?> forVault(String perfumeId) =>
      _toPerfume(perfumeId, VaultLoader().load(perfumeId));

  static Future<Perfume?> _toPerfume(
    String perfumeId,
    Future<Map<String, dynamic>> request,
  ) async {
    try {
      final Map<String, dynamic> data = await request;
      return Perfume.fromMap(perfumeId, data);
    } catch (e) {
      // 404 (no existe), sin red tras los reintentos, JSON raro...
      debugPrint('No se pudo cargar el perfume $perfumeId: $e');
      return null;
    }
  }
}
