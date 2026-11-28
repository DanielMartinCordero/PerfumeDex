import 'catalogo_http_client.dart';
import 'trace_log.dart';

/// Cómo se comporta el repositorio cuando dos pantallas piden lo mismo a la
/// vez.
enum DedupMode {
  /// Cada llamada hace su propia petición HTTP: si dos pantallas piden el
  /// mismo perfume a la vez, el servidor lo recibe dos veces.
  sinProteccion,

  /// Si ya hay una petición en curso para ese perfume, se reutiliza.
  conProteccion,
}

/// Repositorio compartido de perfumes (`/perfume/<id>`), usado a la vez por
/// varias "pantallas".
///
/// El problema: la ficha del catálogo y el armario se abren a la vez y las
/// dos piden el mismo perfume. Sin protección salen dos peticiones idénticas
/// por la red: doble espera para el servidor, doble gasto, doble batería.
///
/// La solución (conProteccion): un mapa de peticiones EN CURSO. La segunda
/// pantalla no lanza otra petición, sino que recibe el mismo Future que la
/// primera, y las dos reciben la misma respuesta cuando llegue.
///
/// OJO: esto NO es una caché. Cuando la petición termina se borra del mapa, y
/// la siguiente vez se vuelve a pedir. Si guardáramos los resultados, en el
/// experimento el "después" saldría 0 duplicados por culpa de la caché y no
/// de la protección.
class PerfumeRepository {
  /// La instancia que usa la app: la ficha y el armario tienen que compartir
  /// el mismo mapa. Si cada una tuviera su repositorio, cada una tendría su
  /// mapa y no se verían.
  static final PerfumeRepository instance = PerfumeRepository();

  /// El laboratorio crea los suyos con este constructor, para que sus
  /// experimentos (cambiar el modo o el retraso) no toquen la app.
  PerfumeRepository();

  DedupMode mode = DedupMode.conProteccion;

  /// Espera artificial que pide al servidor (para que las dos peticiones
  /// coincidan en el tiempo).
  int retraso = 0;

  CatalogoHttpClient client = CatalogoHttpClient();
  final TraceLog _trace = TraceLog.instance;

  /// Peticiones en curso: id del perfume -> Future de su respuesta.
  final Map<String, Future<Map<String, dynamic>>> _enCurso = {};

  /// Cuántas veces se reutilizó una petición en curso (en vez de lanzar otra).
  int sharedHits = 0;

  /// [who]: quién lo pide, solo para la traza ("ficha", "armario").
  Future<Map<String, dynamic>> getPerfume(String perfumeId, {required String who}) {
    if (mode == DedupMode.sinProteccion) {
      return _fetch(perfumeId, who);
    }

    // ¿Por qué no hace falta un cerrojo (lock) aquí?
    // Un isolate de Dart es UN hilo con un bucle de eventos: el código entre
    // dos await se ejecuta de principio a fin sin que nada se cuele. Entre
    // mirar el mapa (línea 1) y guardar en él (línea 3) no hay ningún await,
    // así que es imposible que otra pantalla mire el mapa justo en medio.
    // En el servidor Python sí hay un Lock porque allí cada petición va en
    // un hilo de verdad, y dos hilos sí pueden tocar el diccionario a la vez.
    final Future<Map<String, dynamic>>? pending = _enCurso[perfumeId]; // 1
    if (pending != null) {
      sharedHits++;
      _trace.log(perfumeId, '$who reutiliza la petición en curso', tag: 'compartida');
      return pending;
    }
    final Future<Map<String, dynamic>> future = _fetch(perfumeId, who);
    _enCurso[perfumeId] = future; // 3
    // Al acabar (bien o mal) se quita del mapa: la próxima vez se pedirá de
    // nuevo. ignore() evita que, si falla, el error salga también por aquí
    // como "error sin capturar"; quien lo pidió lo recibe por su Future.
    future.whenComplete(() => _enCurso.remove(perfumeId)).ignore();
    return future;
  }

  Future<Map<String, dynamic>> _fetch(String perfumeId, String who) {
    _trace.log(perfumeId, '$who lanza petición HTTP', tag: 'nueva');
    return client.getPerfume(perfumeId, retraso: retraso);
  }

  /// Peticiones en curso ahora mismo (0 cuando todo ha terminado).
  int get inFlight => _enCurso.length;
}

/// "Pantalla" 1: la ficha de detalle del perfume en el Catálogo.
///
/// Es la lógica de carga sin widgets, para poder usarla también desde el
/// script de consola. La pantalla del laboratorio la pinta como una tarjeta.
class CatalogDetailLoader {
  static const String name = 'ficha';
  final PerfumeRepository repo;
  CatalogDetailLoader([PerfumeRepository? repo]) : repo = repo ?? PerfumeRepository.instance;

  Future<Map<String, dynamic>> load(String perfumeId) =>
      repo.getPerfume(perfumeId, who: name);
}

/// "Pantalla" 2: el Armario, que también muestra ese perfume.
class VaultLoader {
  static const String name = 'armario';
  final PerfumeRepository repo;
  VaultLoader([PerfumeRepository? repo]) : repo = repo ?? PerfumeRepository.instance;

  Future<Map<String, dynamic>> load(String perfumeId) =>
      repo.getPerfume(perfumeId, who: name);
}
