import 'dart:async';

/// Registro de lo que pasa en las peticiones de red, con hora y milisegundos.
///
/// Cada línea queda así:
///   14:03:21.512  +01834ms  #r003  [usuario/enCurso]  fin red 200 (312 ms)
/// - la hora real, para cruzarla con los logs de la Cloud Function
/// - los ms desde que se creó o se limpió el log, para ver qué va antes
/// - el id de la petición, que también viaja en la cabecera X-Request-Id
/// - una etiqueta opcional (prioridad, estado...) entre corchetes
///
/// Es Dart puro (nada de Flutter) para poder usarlo también desde el script
/// de consola tool/red/experimentos.dart. Por eso no es un ChangeNotifier:
/// avisa de los cambios con un Stream, y la pantalla se suscribe a él.
///
/// Las trazas solo llevan ids de perfume y tiempos: ningún dato personal.
class TraceLog {
  // Singleton: todos los servicios escriben en el mismo registro.
  TraceLog._();
  static final TraceLog instance = TraceLog._();

  // Reloj que mide el tiempo desde el inicio (o desde el último clear()).
  final Stopwatch _clock = Stopwatch()..start();
  final List<String> _lines = [];
  final StreamController<void> _changes = StreamController<void>.broadcast();
  int _nextId = 1;

  /// Dónde imprimir cada línea además de guardarla (null = en ningún sitio).
  /// La app pone debugPrint y el script de consola pone print.
  void Function(String line)? echo;

  /// Avisa cada vez que cambia el registro (línea nueva o clear()).
  Stream<void> get changes => _changes.stream;

  // Copia de solo lectura: así nadie puede tocar la lista desde fuera.
  List<String> get lines => List.unmodifiable(_lines);

  /// Milisegundos desde que se creó o se limpió el registro.
  int get elapsedMs => _clock.elapsedMilliseconds;

  /// Id corto y legible para una petición: r001, r002...
  String newId() => 'r${(_nextId++).toString().padLeft(3, '0')}';

  void log(String id, String evento, {String? tag}) {
    final DateTime now = DateTime.now();
    final String hora = '${_two(now.hour)}:${_two(now.minute)}:${_two(now.second)}'
        '.${now.millisecond.toString().padLeft(3, '0')}';
    final String desde = '+${_clock.elapsedMilliseconds.toString().padLeft(5, '0')}ms';
    final String etiqueta = tag == null ? '' : '  [$tag]';
    final String line = '$hora  $desde  #$id$etiqueta  $evento';

    _lines.add(line);
    echo?.call('[RED] $line');
    _changes.add(null);
  }

  /// Todo el registro como un único texto (para copiarlo o guardarlo).
  String dump() => _lines.join('\n');

  void clear() {
    _lines.clear();
    _clock.reset();
    // _nextId NO vuelve a 1: así un id nunca se repite en la misma sesión y
    // se puede buscar sin dudas en los logs de la función.
    _changes.add(null);
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
}
