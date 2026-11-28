import 'dart:async';
import 'dart:collection';

import 'catalogo_http_client.dart';
import 'retry_policy.dart';
import 'trace_log.dart';

/// Estado de una tarea dentro del pool.
enum TaskState {
  enCola, // esperando a que quede un trabajador libre
  enCurso, // un trabajador la está ejecutando
  esperandoReintento, // falló con un error temporal y va a repetirse
  terminada, // acabó bien
  fallida, // acabó mal (error permanente o sin más reintentos)
}

/// Una petición dentro del pool: qué hacer, en qué estado está y cuántos
/// intentos lleva.
class PoolTask<T> {
  final String id;

  /// Lo que hay que ejecutar. Recibe el número de intento (1, 2, 3...), que
  /// el cliente manda al servidor en la cabecera X-Intento.
  final Future<T> Function(int attempt) run;

  TaskState state = TaskState.enCola;
  int attempts = 0;
  T? result;
  Object? error;

  PoolTask(this.id, this.run);
}

/// Pool de peticiones concurrentes limitado a [k] a la vez.
///
/// Cómo funciona: una cola FIFO (la primera que entra es la primera que sale)
/// y [k] "trabajadores". Cada trabajador es un bucle que saca una tarea de la
/// cola, la ejecuta con await y vuelve a por otra, hasta que la cola se vacía.
/// Así nunca hay más de [k] peticiones en vuelo.
///
/// Los trabajadores NO son hilos: todo va en el mismo isolate. Mientras una
/// petición espera la red (await), el bucle de eventos atiende a los demás
/// trabajadores. Para esperar la red no hacen falta hilos, solo no bloquear.
///
/// ¿Por qué limitar? Lanzar 1000 peticiones a la vez satura la conexión, la
/// memoria y el servidor (que puede responder 429). Con k se elige cuántas.
class RequestPool {
  final int k;
  final RetryPolicy retry;
  final TraceLog _trace;

  /// Se puede cambiar en los tests para no esperar de verdad.
  final Future<void> Function(Duration) _sleep;

  RequestPool({
    required this.k,
    RetryPolicy? retry,
    TraceLog? trace,
    Future<void> Function(Duration)? sleep,
  })  : assert(k >= 1),
        retry = retry ?? RetryPolicy(),
        _trace = trace ?? TraceLog.instance,
        _sleep = sleep ?? ((d) => Future<void>.delayed(d));

  /// Ejecuta todas las [tasks] con como mucho [k] a la vez. Termina cuando
  /// todas han acabado (bien o mal). Nunca lanza: los errores se quedan en
  /// cada tarea (state = fallida, error = ...).
  Future<List<PoolTask<T>>> runAll<T>(List<PoolTask<T>> tasks) async {
    final Queue<PoolTask<T>> queue = Queue.of(tasks);
    for (final task in tasks) {
      _setState(task, TaskState.enCola, 'encolada');
    }

    // k bucles a la vez; si hay menos tareas que k, sobran trabajadores.
    final int workers = k < tasks.length ? k : tasks.length;
    await Future.wait([
      for (int w = 1; w <= workers; w++) _worker(w, queue),
    ]);
    return tasks;
  }

  Future<void> _worker<T>(int worker, Queue<PoolTask<T>> queue) async {
    // Entre comprobar isNotEmpty y removeFirst no hay ningún await, así que
    // ningún otro trabajador puede colarse en medio y vaciar la cola: en Dart
    // el código entre dos await se ejecuta sin interrupciones.
    while (queue.isNotEmpty) {
      final PoolTask<T> task = queue.removeFirst();
      await _execute(worker, task);
    }
  }

  Future<void> _execute<T>(int worker, PoolTask<T> task) async {
    while (true) {
      task.attempts++;
      _setState(task, TaskState.enCurso, 'trabajador $worker, intento ${task.attempts}');
      try {
        task.result = await task.run(task.attempts);
        _setState(task, TaskState.terminada, 'tras ${task.attempts} intento(s)');
        return;
      } catch (e) {
        task.error = e;
        final int retryNumber = task.attempts; // el reintento que tocaría
        if (!isRetryable(e)) {
          _setState(task, TaskState.fallida, 'error permanente: $e');
          return;
        }
        if (retryNumber > retry.maxRetries) {
          _setState(task, TaskState.fallida,
              'sin más reintentos (${retry.maxRetries}): ${_short(e)}');
          return;
        }
        final Duration wait = retry.delayBefore(retryNumber);
        _trace.log(task.id, 'intento ${task.attempts} falló (${_short(e)})',
            tag: 'fallida');
        _setState(task, TaskState.esperandoReintento,
            'esperando reintento $retryNumber en ${wait.inMilliseconds} ms');
        // El trabajador espera aquí y no coge otra tarea: así el reintento
        // también cuenta dentro del límite de k.
        await _sleep(wait);
      }
    }
  }

  void _setState(PoolTask task, TaskState state, String detail) {
    task.state = state;
    _trace.log(task.id, detail, tag: state.name);
  }

  static String _short(Object e) {
    if (e is HttpStatusException) return 'HTTP ${e.statusCode}';
    if (e is TimeoutException) return 'timeout';
    return e.runtimeType.toString();
  }
}
