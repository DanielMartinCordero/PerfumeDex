import 'dart:async';

import 'trace_log.dart';

/// De quién es la petición.
enum Priority {
  usuario, // lo que el usuario está mirando ahora: tiene prisa
  fondo, // sincronización en segundo plano: puede esperar... pero no siempre
}

/// Una petición dentro de la cola, con sus marcas de tiempo (ms desde que se
/// creó la cola).
class QueuedTask {
  final String id;

  /// No es final: [PriorityRequestQueue.promote] puede subirla a usuario.
  Priority priority;
  final Future<void> Function() run;
  final int enqueuedMs;
  int? startedMs;
  int? endedMs;

  /// Por qué salió de la cola: 'prioridad', 'envejecida', 'turno'.
  String? reason;

  final Completer<void> _done = Completer<void>();

  QueuedTask(this.id, this.priority, this.run, this.enqueuedMs);

  /// Lo que estuvo esperando en la cola antes de empezar.
  int? get waitMs => startedMs == null ? null : startedMs! - enqueuedMs;
}

/// Cola de peticiones con [slots] huecos y dos prioridades.
///
/// REGLA: cuando queda un hueco libre, sale primero la petición de usuario
/// más antigua; las de fondo solo salen si no hay ninguna de usuario.
/// Lo que ya está en curso nunca se interrumpe: la prioridad decide quién
/// ENTRA, no echa a nadie.
///
/// PROBLEMA de esa regla: si el usuario no para de pedir, las de fondo no
/// salen nunca (inanición). ANTI-INANICIÓN ([aging]): si el fondo lleva más de
/// [maxEsperaFondo] sin conseguir un hueco, la siguiente de fondo pasa delante
/// de las de usuario. La espera del fondo se cuenta desde que llegó su tarea
/// más antigua o desde la última vez que una de fondo tuvo hueco (lo más
/// reciente de las dos). Así el fondo recibe un hueco cada [maxEsperaFondo]
/// como poco, y el usuario cede como mucho uno de cada tanto: si contáramos
/// solo desde la llegada, todas las de fondo envejecidas saldrían seguidas y
/// el usuario se quedaría atascado detrás de todas ellas.
///
/// ¿Por qué no un heap (PriorityQueue)? Un heap ordena por una prioridad que
/// no cambia. Aquí la prioridad efectiva de una tarea de fondo SUBE con el
/// tiempo que lleva esperando, así que el orden de ayer ya no vale hoy: habría
/// que reconstruir el heap cada vez. Con pocas tareas pendientes es más
/// sencillo y igual de rápido recorrer la lista al elegir.
class PriorityRequestQueue {
  int slots;
  Duration maxEsperaFondo;
  bool aging;

  final TraceLog _trace;
  final Stopwatch _clock = Stopwatch()..start();

  // Pendientes en orden de llegada: la primera de cada prioridad es la más
  // antigua de esa prioridad.
  final List<QueuedTask> _pending = [];
  int _running = 0;
  int? _lastFondoStartMs;

  /// Todas las tareas que han pasado por la cola, para el resumen.
  final List<QueuedTask> history = [];

  PriorityRequestQueue({
    this.slots = 1,
    this.maxEsperaFondo = const Duration(milliseconds: 1500),
    this.aging = true,
    TraceLog? trace,
  }) : _trace = trace ?? TraceLog.instance;

  int get nowMs => _clock.elapsedMilliseconds;
  int get pendingCount => _pending.length;
  int get runningCount => _running;

  /// Encola [run] y devuelve un Future con lo que devuelva [run] cuando la
  /// tarea se haya ejecutado (o su error, si falla).
  Future<T> add<T>(Priority priority, String id, Future<T> Function() run) {
    final Completer<T> result = Completer<T>();
    // La cola solo necesita saber cuándo acaba la tarea; el resultado (por
    // ejemplo, el JSON de un perfume) se lo pasamos a quien la encoló.
    Future<void> wrapped() async {
      try {
        result.complete(await run());
      } catch (e, st) {
        result.completeError(e, st);
        rethrow; // para que la traza apunte "falla"
      }
    }

    final task = QueuedTask(id, priority, wrapped, nowMs);
    _pending.add(task);
    history.add(task);
    _trace.log(id, 'encolada (pendientes: ${_pending.length})',
        tag: '${priority.name}/enCola');
    _pump();
    return result.future;
  }

  /// Sube a prioridad de usuario una tarea de fondo que aún espera en la
  /// cola. Sirve cuando el usuario pide algo que ya estaba pedido en segundo
  /// plano: sin esto, el usuario esperaría con prioridad de fondo.
  /// Devuelve false si la tarea ya había empezado (o no existe).
  bool promote(String id) {
    for (final QueuedTask t in _pending) {
      if (t.id == id && t.priority == Priority.fondo) {
        t.priority = Priority.usuario;
        _trace.log(id, 'sube a prioridad de usuario', tag: 'usuario/enCola');
        return true;
      }
    }
    return false;
  }

  // Mientras haya huecos libres y tareas pendientes, saca la siguiente.
  void _pump() {
    while (_running < slots && _pending.isNotEmpty) {
      final QueuedTask next = _pickNext();
      _pending.remove(next);
      _start(next);
    }
  }

  QueuedTask _pickNext() {
    final int now = nowMs;
    QueuedTask? firstUser;
    QueuedTask? firstFondo;
    for (final QueuedTask t in _pending) {
      if (t.priority == Priority.usuario) {
        firstUser ??= t;
      } else {
        firstFondo ??= t;
      }
      if (firstUser != null && firstFondo != null) break;
    }

    if (firstFondo != null && firstUser != null && aging) {
      final int since = _lastFondoStartMs == null || _lastFondoStartMs! < firstFondo.enqueuedMs
          ? firstFondo.enqueuedMs
          : _lastFondoStartMs!;
      if (now - since >= maxEsperaFondo.inMilliseconds) {
        firstFondo.reason = 'envejecida (fondo sin hueco desde hace ${now - since} ms)';
        return firstFondo;
      }
    }
    if (firstUser != null) {
      firstUser.reason = firstFondo != null ? 'prioridad (adelanta al fondo)' : 'turno';
      return firstUser;
    }
    firstFondo!.reason = 'turno';
    return firstFondo;
  }

  void _start(QueuedTask task) {
    _running++;
    task.startedMs = nowMs;
    if (task.priority == Priority.fondo) _lastFondoStartMs = task.startedMs;
    _trace.log(task.id, 'empieza tras esperar ${task.waitMs} ms · ${task.reason}',
        tag: '${task.priority.name}/enCurso');

    task.run().then((_) {
      _finish(task, 'termina');
    }, onError: (Object e) {
      _finish(task, 'falla: $e');
    });
  }

  void _finish(QueuedTask task, String what) {
    _running--;
    task.endedMs = nowMs;
    _trace.log(task.id, '$what (${task.endedMs! - task.startedMs!} ms en curso)',
        tag: '${task.priority.name}/hecha');
    task._done.complete();
    _pump();
  }

  /// Resumen: espera media y máxima de cada prioridad.
  String summary() {
    final StringBuffer out = StringBuffer();
    for (final Priority p in Priority.values) {
      final List<int> waits = [
        for (final t in history)
          if (t.priority == p && t.waitMs != null) t.waitMs!,
      ];
      if (waits.isEmpty) continue;
      final int max = waits.reduce((a, b) => a > b ? a : b);
      final int avg = waits.reduce((a, b) => a + b) ~/ waits.length;
      out.writeln('${p.name}: ${waits.length} tareas, espera media $avg ms, máxima $max ms');
    }
    return out.toString().trimRight();
  }
}
