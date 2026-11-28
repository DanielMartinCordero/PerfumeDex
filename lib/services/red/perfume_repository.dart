import '../../config/red_config.dart';
import 'catalogo_http_client.dart';
import 'priority_queue.dart';
import 'retry_policy.dart';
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
///
/// Si tiene [queue], cada petición nueva entra en esa cola con prioridad: la
/// ficha como usuario y el armario como fondo. La cola tiene K huecos, así
/// que hace también de pool (nunca más de K peticiones a la vez). Dentro de
/// cada hueco la petición se reintenta con [withRetry] si falla con un error
/// temporal.
class PerfumeRepository {
  /// La instancia que usa la app: la ficha y el armario tienen que compartir
  /// el mismo mapa. Si cada una tuviera su repositorio, cada una tendría su
  /// mapa y no se verían. Lleva una cola con prioridad de [appRequestSlots]
  /// huecos y aging (ver lib/config/red_config.dart).
  static final PerfumeRepository instance = PerfumeRepository(
    queue: PriorityRequestQueue(
      slots: appRequestSlots,
      maxEsperaFondo: const Duration(milliseconds: appMaxEsperaFondoMs),
    ),
  )..retraso = appDemoRetrasoMs;

  /// El laboratorio crea los suyos con este constructor, para que sus
  /// experimentos (cambiar el modo o el retraso) no toquen la app.
  PerfumeRepository({this.queue});

  /// Cola con prioridad por la que pasan las peticiones nuevas (null = se
  /// mandan directamente, como en el laboratorio).
  PriorityRequestQueue? queue;

  RetryPolicy retryPolicy = RetryPolicy();

  DedupMode mode = DedupMode.conProteccion;

  /// Espera artificial que pide al servidor (para que las dos peticiones
  /// coincidan en el tiempo).
  int retraso = 0;

  CatalogoHttpClient client = CatalogoHttpClient();
  final TraceLog _trace = TraceLog.instance;

  /// Peticiones en curso: id del perfume -> petición (su id y su Future).
  /// Una petición que espera en la cola también cuenta como "en curso": ya
  /// está pedida, solo falta que le toque.
  final Map<String, _InFlight> _enCurso = {};

  /// Cuántas veces se reutilizó una petición en curso (en vez de lanzar otra).
  int sharedHits = 0;

  /// [who]: quién lo pide, solo para la traza ("ficha", "armario").
  /// [priority]: con qué prioridad entra en la [queue] (si hay cola).
  Future<Map<String, dynamic>> getPerfume(
    String perfumeId, {
    required String who,
    Priority priority = Priority.usuario,
  }) {
    if (mode == DedupMode.sinProteccion) {
      return _fetch(perfumeId, who, priority, _trace.newId());
    }

    // ¿Por qué no hace falta un cerrojo (lock) aquí?
    // Un isolate de Dart es UN hilo con un bucle de eventos: el código entre
    // dos await se ejecuta de principio a fin sin que nada se cuele. Entre
    // mirar el mapa (línea 1) y guardar en él (línea 3) no hay ningún await,
    // así que es imposible que otra pantalla mire el mapa justo en medio.
    // En el servidor Python sí hay un Lock porque allí cada petición va en
    // un hilo de verdad, y dos hilos sí pueden tocar el diccionario a la vez.
    final _InFlight? pending = _enCurso[perfumeId]; // 1
    if (pending != null) {
      sharedHits++;
      _trace.log(pending.requestId,
          '$who reutiliza la petición en curso #${pending.requestId} (perfume $perfumeId)',
          tag: 'compartida');
      // Si el usuario pide algo que el fondo ya tenía en la cola, lo subimos
      // a su prioridad: si no, el usuario esperaría como si fuera de fondo.
      if (priority == Priority.usuario) queue?.promote(pending.requestId);
      return pending.future;
    }
    final String requestId = _trace.newId();
    final Future<Map<String, dynamic>> future = _fetch(perfumeId, who, priority, requestId);
    _enCurso[perfumeId] = _InFlight(requestId, future); // 3
    // Al acabar (bien o mal) se quita del mapa: la próxima vez se pedirá de
    // nuevo. ignore() evita que, si falla, el error salga también por aquí
    // como "error sin capturar"; quien lo pidió lo recibe por su Future.
    future.whenComplete(() => _enCurso.remove(perfumeId)).ignore();
    return future;
  }

  Future<Map<String, dynamic>> _fetch(
    String perfumeId,
    String who,
    Priority priority,
    String requestId,
  ) {
    _trace.log(requestId, '$who pide el perfume $perfumeId', tag: 'nueva');

    // La petición HTTP con sus reintentos. Todos los intentos llevan el mismo
    // id: en la traza se ve que es la misma petición repetida.
    Future<Map<String, dynamic>> send() => withRetry(
          (attempt) => client.getPerfume(perfumeId,
              retraso: retraso, intento: attempt, id: requestId),
          policy: retryPolicy,
          onRetry: (attempt, error, wait) => _trace.log(
              requestId,
              'intento $attempt falló (${_short(error)}); reintento en ${wait.inMilliseconds} ms',
              tag: 'esperandoReintento'),
        );

    final PriorityRequestQueue? q = queue;
    return q == null ? send() : q.add(priority, requestId, send);
  }

  static String _short(Object e) =>
      e is HttpStatusException ? 'HTTP ${e.statusCode}' : e.runtimeType.toString();

  /// Peticiones en curso ahora mismo (0 cuando todo ha terminado).
  int get inFlight => _enCurso.length;
}

/// Una petición en curso: su id (el de la traza) y el Future de su respuesta.
class _InFlight {
  final String requestId;
  final Future<Map<String, dynamic>> future;
  const _InFlight(this.requestId, this.future);
}

/// "Pantalla" 1: la ficha de detalle del perfume en el Catálogo.
///
/// Es la lógica de carga sin widgets, para poder usarla también desde el
/// script de consola. La usan la ficha de verdad (perfume_detail_screen) y la
/// tarjeta del laboratorio. Pide con prioridad de USUARIO: es lo que el
/// usuario acaba de tocar y está esperando ver.
class CatalogDetailLoader {
  static const String name = 'ficha';
  final PerfumeRepository repo;
  CatalogDetailLoader([PerfumeRepository? repo]) : repo = repo ?? PerfumeRepository.instance;

  Future<Map<String, dynamic>> load(String perfumeId) =>
      repo.getPerfume(perfumeId, who: name, priority: Priority.usuario);
}

/// "Pantalla" 2: el Armario, que también muestra ese perfume.
///
/// Lo usa la cara de atrás de cada tarjeta del armario (vault_card_back).
/// Pide con prioridad de FONDO: al abrir el armario se cargan los datos de
/// todos los frascos a la vez, aunque el usuario aún no los esté mirando.
class VaultLoader {
  static const String name = 'armario';
  final PerfumeRepository repo;
  VaultLoader([PerfumeRepository? repo]) : repo = repo ?? PerfumeRepository.instance;

  Future<Map<String, dynamic>> load(String perfumeId) =>
      repo.getPerfume(perfumeId, who: name, priority: Priority.fondo);
}
