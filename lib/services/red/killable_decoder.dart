import 'dart:async';
import 'dart:isolate';

import '../../models/catalog_entry.dart';
import 'catalog_decoder.dart';
import 'trace_log.dart';

/// Decodifica el catálogo en un isolate que se puede MATAR a mitad.
///
/// Isolate.run es más cómodo, pero no deja cancelar: si el usuario sale de la
/// pantalla, el isolate sigue trabajando hasta acabar. Aquí lo lanzamos a mano
/// con Isolate.spawn para poder llamar a kill() y demostrar que, pase lo que
/// pase, el isolate termina y no quedan puertos abiertos.
///
/// Un ReceivePort es el "buzón" del hilo principal; usamos tres:
///   _resultPort  recibe la lista ya decodificada
///   _exitPort    recibe un aviso cuando el isolate termina (onExit)
///   _errorPort   recibe los errores que no se capturen dentro (onError)
///
/// Solo admite una decodificación por objeto: para otra, se crea otro.
class KillableDecoder {
  /// Puertos abiertos ahora mismo en toda la app. Si al cerrar la pantalla no
  /// vuelve a 0, algo se ha quedado sin cerrar.
  static int openPorts = 0;

  final String id;
  final TraceLog _trace;

  KillableDecoder({required this.id, TraceLog? trace})
      : _trace = trace ?? TraceLog.instance;

  Isolate? _isolate;
  ReceivePort? _resultPort;
  ReceivePort? _exitPort;
  ReceivePort? _errorPort;
  Completer<List<CatalogEntry>>? _completer;

  /// True mientras el isolate está trabajando.
  bool get isRunning => _completer != null && !_completer!.isCompleted;

  Future<List<CatalogEntry>> decode(String body) async {
    if (_completer != null) {
      throw StateError('Este KillableDecoder ya se ha usado.');
    }
    final completer = Completer<List<CatalogEntry>>();
    _completer = completer;

    _resultPort = _openPort();
    _exitPort = _openPort();
    _errorPort = _openPort();

    _resultPort!.listen((message) {
      _trace.log(id, 'isolate: resultado recibido');
      if (!completer.isCompleted) {
        completer.complete(message as List<CatalogEntry>);
      }
    });
    _errorPort!.listen((message) {
      // onError manda una lista [mensaje, traza] como texto.
      final error = (message as List).first;
      _trace.log(id, 'isolate: error $error');
      if (!completer.isCompleted) completer.completeError(Exception(error));
      _closePorts();
    });
    _exitPort!.listen((_) {
      // onExit llega cuando el isolate ha terminado de verdad, sea porque ha
      // acabado bien o porque lo hemos matado.
      _trace.log(id, 'isolate: onExit recibido');
      if (!completer.isCompleted) {
        completer.completeError(StateError('El isolate terminó sin resultado.'));
      }
      _closePorts();
    });

    try {
      _isolate = await Isolate.spawn(
        _decodeEntryPoint,
        (body, _resultPort!.sendPort),
        onExit: _exitPort!.sendPort,
        onError: _errorPort!.sendPort,
        // Un error sin capturar termina el isolate (no la app): llega por
        // onError y después por onExit, y los dos cierran los puertos.
        errorsAreFatal: true,
      );
      _trace.log(id, 'isolate: lanzado');
    } catch (e) {
      _trace.log(id, 'isolate: no se pudo lanzar: $e');
      if (!completer.isCompleted) completer.completeError(e);
      _closePorts();
    }

    // Si se canceló mientras se lanzaba, matamos el isolate que acaba de nacer.
    if (completer.isCompleted && _isolate != null && _resultPort == null) {
      _isolate!.kill(priority: Isolate.immediate);
    }
    return completer.future;
  }

  /// Mata el isolate al momento (aunque esté a mitad de jsonDecode) y cierra
  /// los puertos. El Future de decode() falla con [DecodeCancelled].
  void cancel() {
    if (!isRunning) return;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _trace.log(id, 'isolate: cancelado');
    _completer!.completeError(DecodeCancelled());
    _closePorts();
  }

  ReceivePort _openPort() {
    openPorts++;
    return ReceivePort();
  }

  // Cierra los tres puertos. Se puede llamar varias veces sin problema: los
  // que ya estén cerrados (a null) se saltan, y el contador no baja de más.
  void _closePorts() {
    final ports = [_resultPort, _exitPort, _errorPort];
    if (ports.every((p) => p == null)) return;
    for (final port in ports) {
      if (port != null) {
        port.close();
        openPorts--;
      }
    }
    _resultPort = null;
    _exitPort = null;
    _errorPort = null;
    _trace.log(id, 'puertos abiertos: $openPorts');
  }
}

/// El Future de [KillableDecoder.decode] falla con esto al cancelar.
class DecodeCancelled implements Exception {
  @override
  String toString() => 'Decodificación cancelada';
}

// Lo que ejecuta el isolate. Tiene que ser de nivel superior (o estático):
// Isolate.spawn solo acepta funciones que no dependan de ningún objeto.
// Al acabar de enviar el resultado, la función termina y con ella el
// isolate, y entonces llega el aviso de onExit.
void _decodeEntryPoint((String, SendPort) args) {
  final (body, resultPort) = args;
  resultPort.send(decodeCatalog(body));
}
