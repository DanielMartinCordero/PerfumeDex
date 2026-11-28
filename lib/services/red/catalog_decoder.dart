import 'dart:convert';
import 'dart:isolate';

import '../../models/catalog_entry.dart';

/// Convierte la respuesta de /catalogo ({"items": [...]}) en entradas.
///
/// Es una función de nivel superior y no un método a propósito: a un isolate
/// solo se le puede mandar código que no dependa de ningún objeto vivo del
/// hilo principal (ni `this`, ni widgets, ni servicios).
List<CatalogEntry> decodeCatalog(String body) {
  final Object? data = jsonDecode(body);
  if (data is! Map<String, dynamic> || data['items'] is! List) {
    throw const FormatException('La respuesta del catálogo no trae "items".');
  }

  final List<CatalogEntry> entries = [];
  for (final item in data['items'] as List) {
    // Solo nos valen los elementos que son mapas
    if (item is Map<String, dynamic>) {
      final CatalogEntry entry = CatalogEntry.fromMap(item);
      // Sin id no se podría abrir el detalle
      if (entry.id.isNotEmpty) entries.add(entry);
    }
  }
  return entries;
}

/// Lo mismo que [decodeCatalog], pero en otro isolate (otro hilo con su propia
/// memoria): mientras decodifica, el hilo principal sigue pintando la interfaz.
///
/// Ojo con el coste: los isolates no comparten memoria, así que el String se
/// COPIA al isolate y la lista de resultados vuelve COPIADA. Para respuestas
/// pequeñas esa copia puede costar más de lo que se ahorra.
///
/// En web no hay isolates (Isolate.run falla): ahí hay que llamar a
/// [decodeCatalog] directamente en el hilo principal (comprobar kIsWeb).
Future<List<CatalogEntry>> decodeCatalogInIsolate(String body) =>
    Isolate.run(() => decodeCatalog(body));
