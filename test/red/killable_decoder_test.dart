import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:perfume_dex/services/red/killable_decoder.dart';
import 'package:perfume_dex/services/red/trace_log.dart';

// JSON grande, parecido al de /catalogo, para que decodificar tarde un rato y
// dé tiempo a cancelar a mitad.
String _bigCatalog(int n) => jsonEncode({
      'items': [
        for (int i = 0; i < n; i++)
          {
            'id': 'p$i',
            'brand': 'Marca $i',
            'name': 'Perfume número $i',
            'notes': ['vainilla', 'bergamota', 'ámbar', 'cedro'],
          },
      ],
    });

void main() {
  final TraceLog trace = TraceLog.instance;

  setUp(trace.clear);

  // Índice de la primera línea de la traza que contiene [text].
  int at(String text) => trace.lines.indexWhere((l) => l.contains(text));

  test('al acabar bien, cierra los puertos después de onExit', () async {
    final decoder = KillableDecoder(id: 'ok');
    final entries = await decoder.decode(_bigCatalog(50));
    expect(entries, hasLength(50));

    // onExit llega un poco después del resultado.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(KillableDecoder.openPorts, 0);
    expect(at('onExit recibido'), greaterThan(at('resultado recibido')));
    expect(at('puertos abiertos: 0'), greaterThan(at('onExit recibido')));
  });

  test('al cancelar a mitad: kill enviado -> onExit recibido -> puertos 0', () async {
    final decoder = KillableDecoder(id: 'cancelar');
    final Future<void> result = decoder.decode(_bigCatalog(200000));
    // Esperamos a que el isolate esté lanzado y trabajando.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(decoder.isRunning, isTrue);

    // Escuchamos el error ANTES de cancelar: si no, saldría como error sin
    // capturar en cuanto cancel() complete el Future.
    final Future<void> failed = expectLater(result, throwsA(isA<DecodeCancelled>()));
    await decoder.cancel();
    await failed;
    expect(KillableDecoder.openPorts, 0);
    final int kill = at('kill enviado');
    final int exit = at('onExit recibido (isolate terminado)');
    final int ports = at('puertos abiertos: 0');
    expect(kill, isNonNegative);
    expect(exit, greaterThan(kill));
    expect(ports, greaterThan(exit));
    // Nunca llegó el resultado: lo matamos antes de que acabara.
    expect(at('resultado recibido'), -1);
  });

  test('cancelar justo al lanzar también espera a onExit', () async {
    final decoder = KillableDecoder(id: 'pronto');
    final Future<void> result = decoder.decode(_bigCatalog(200000));
    final Future<void> failed = expectLater(result, throwsA(isA<DecodeCancelled>()));
    // Sin esperar: el isolate todavía se está creando.
    await decoder.cancel();
    await failed;
    expect(KillableDecoder.openPorts, 0);
    expect(at('onExit recibido'), greaterThan(at('kill enviado')));
  });
}
