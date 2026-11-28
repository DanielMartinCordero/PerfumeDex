import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'retail_offer.dart';
import 'tare_info.dart';

class Perfume {
  final String id;
  final String brand;
  final String name;
  final int? nominalMl; // null si no conocemos el tamaño del bote
  final String? concentration;
  final String imageUrl;
  final String genre;
  final List<String> season;
  final Map<String, List<String>> notes;
  final TareInfo? tareInfo;
  final List<RetailOffer> prices;

  const Perfume({
    required this.id,
    required this.brand,
    required this.name,
    required this.nominalMl,
    required this.concentration,
    required this.imageUrl,
    required this.genre,
    required this.season,
    required this.notes,
    this.tareInfo,
    this.prices = const [],
  });

  bool get canBeWeighed => tareInfo != null;

  // Hasta 3 notas sin repetir, priorizando las de corazón.
  List<String> get mainNotes => <String>{
    ...?notes['heart'],
    ...?notes['top'],
    ...?notes['base'],
  }.take(3).toList();

  // Calcula los mililitros restantes basándose en el peso total en gramos.
  // Retorna `null` si este perfume no tiene datos de tara.
  double? calculateRemainingMl(double totalWeightGrams) {
    if (tareInfo == null) return null;

    // 1. Calculamos cuánto pesa solo el líquido
    final liquidWeight = totalWeightGrams - tareInfo!.emptyBottleWeight;

    // Si pesa menos que la botella vacía, asumimos que está vacía (0 ml)
    if (liquidWeight <= 0) return 0.0;

    // 2. Volumen = Masa / Densidad
    double remainingMl = liquidWeight / tareInfo!.liquidDensity;

    // 3. Nos aseguramos de no devolver más ml de los que caben en la botella
    // (solo si conocemos su capacidad). La variable local permite a Dart
    // saber que dentro del if ya no es null, sin usar "!".
    final int? capacity = nominalMl;
    if (capacity != null && remainingMl > capacity) {
      remainingMl = capacity.toDouble();
    }

    // Redondeamos a 1 decimal para que sea más amigable en UI (ej. "45.2 ml")
    return double.parse(remainingMl.toStringAsFixed(1));
  }

  RetailOffer? get bestOffer {
    if (prices.isEmpty) return null;

    final inStockOffers = prices.where((offer) => offer.inStock).toList();
    if (inStockOffers.isEmpty) return null;

    inStockOffers.sort((a, b) => a.price.compareTo(b.price));
    return inStockOffers.first;
  }

  factory Perfume.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
    SnapshotOptions? options,
  ) {
    final data = snapshot.data();
    if (data == null) {
      //No existe ese id en la base de datos
      debugPrint(
        'Error crítico: Documento de Perfume vacío (ID: ${snapshot.id})',
      );
      throw Exception('El documento Firestore no contiene datos.');
    }
    return Perfume.fromMap(snapshot.id, data);
  }

  // Crea el perfume a partir de un mapa con sus campos. Lo usan Firestore
  // (fromFirestore, arriba) y la respuesta JSON de la Cloud Function
  // catalogoHttp (/perfume/<id>), que trae los mismos campos.
  factory Perfume.fromMap(String id, Map<String, dynamic> data) {
    //Revisión previa de que los datos recibidos son los esperados
    Map<String, List<String>> parsedNotes = {};

    if (data['notes'] is Map) {
      final Map<dynamic, dynamic> rawNotes = data['notes'];
      rawNotes.forEach((key, value) {
        if (key is String && value is List) {
          parsedNotes[key] = List<String>.from(value);
        }
      });
    }

    List<String> parsedSeasons = [];
    if (data['season'] is List) {
      parsedSeasons = List<String>.from(data['season']);
    }

    List<RetailOffer> parsedPrices = [];
    if (data['prices'] is List) {
      parsedPrices = (data['prices'] as List)
          .whereType<Map<String, dynamic>>()
          .map((e) => RetailOffer.fromMap(e))
          .toList();
    }
    return Perfume(
      id: id,
      brand: data['brand'] as String? ?? 'Desconocida',
      name: data['name'] as String? ?? 'Desconocido',
      nominalMl: (data['nominalMl'] as num?)?.toInt(),
      concentration: data['concentration'] as String?,
      imageUrl: data['imageUrl'] as String? ?? '',
      genre: data['genre'] as String,
      season: parsedSeasons,
      notes: parsedNotes,
      tareInfo: TareInfo.fromMap(data['tareInfo'] as Map<String, dynamic>?),
      prices: parsedPrices,
    );
  }
  Map<String, dynamic> toFirestore() {
    return {
      'brand': brand,
      'name': name,
      'nominalMl': nominalMl,
      'concentration': concentration,
      'imageUrl': imageUrl,
      'genre': genre,
      'season': season,
      'notes': notes,
      'tareInfo': tareInfo?.toMap(),
      'prices': prices.map((e) => e.toMap()).toList(),
    };
  }
}
