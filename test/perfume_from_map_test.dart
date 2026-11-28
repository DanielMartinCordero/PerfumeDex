import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:perfume_dex/models/perfume.dart';

void main() {
  test('Perfume.fromMap entiende el JSON de /perfume/<id>', () {
    // Respuesta real de la función catalogoHttp (perfume 485).
    const String body = '{"id": "485", "nominalMl": null, "notes": {"top": '
        '["Sicilian Lemon", "Apple"], "base": ["Cedar", "Musk"], "heart": '
        '["Bamboo", "Jasmine"]}, "concentration": null, "brand": '
        '"Dolce&Gabbana", "prices": [{"storeName": "Tienda", "price": 59.9, '
        '"productUrl": "", "inStock": true}], "genre": "female", "season": '
        '["summer"], "name": "Light Blue", "tareInfo": {"emptyBottleWeight": '
        '120}, "imageUrl": "https://example.com/485.jpg"}';
    final Map<String, dynamic> map = jsonDecode(body) as Map<String, dynamic>;

    final Perfume p = Perfume.fromMap(map['id'] as String, map);

    expect(p.id, '485');
    expect(p.brand, 'Dolce&Gabbana');
    expect(p.name, 'Light Blue');
    expect(p.nominalMl, isNull);
    expect(p.season, ['summer']);
    expect(p.notes['heart'], ['Bamboo', 'Jasmine']);
    expect(p.mainNotes, ['Bamboo', 'Jasmine', 'Sicilian Lemon']);
    expect(p.prices.single.price, 59.9);
    expect(p.tareInfo?.emptyBottleWeight, 120);
    expect(p.tareInfo?.liquidDensity, 0.85);
  });
}
