import 'dart:async';
import 'dart:convert';

import 'catalogo_http_client.dart';
import 'perfume_repository.dart';
import 'priority_queue.dart';
import 'request_pool.dart';
import 'retry_policy.dart';
import 'trace_log.dart';

/// Los experimentos de red, en Dart puro: los lanza tanto el script de
/// consola (tool/red/experimentos.dart, que guarda los resultados en
/// docs/red/) como la pantalla "Laboratorio de red" del móvil. Así los dos
/// miden exactamente lo mismo con el mismo código.
///
/// Cada experimento limpia la traza al empezar y devuelve un informe con el
/// resumen y la traza completa.

/// Resultado de un experimento.
class ExperimentReport {
  final String title;
  final String summary;
  final List<String> trace;

  const ExperimentReport(this.title, this.summary, this.trace);

  /// Texto para guardar en un .txt: resumen arriba, traza debajo.
  String toText() => [
        '# $title',
        '',
        summary,
        '',
        '## Traza',
        '',
        ...trace,
        '',
      ].join('\n');
}

final TraceLog _trace = TraceLog.instance;

/// Ids reales de perfumes, sacados del índice (/catalogo?copias=1).
Future<List<String>> fetchIndexIds(CatalogoHttpClient client) async {
  final String body = await client.getRaw('/catalogo', query: {'copias': '1'});
  final List items = (jsonDecode(body) as Map<String, dynamic>)['items'] as List;
  return [
    for (final item in items)
      if (item is Map && item['id'] is String && (item['id'] as String).isNotEmpty)
        item['id'] as String,
  ];
}

/// Calienta la función: la primera petición tras un rato sin uso tiene que
/// arrancar el servidor (arranque en frío) y tarda segundos. Además, la
/// función guarda cada perfume en memoria la primera vez que lo lee de
/// Firestore. Pidiendo todos los ids una vez antes de medir, ni el arranque
/// ni las lecturas de Firestore ensucian las mediciones.
Future<void> warmUp(CatalogoHttpClient client, List<String> ids) async {
  final pool = RequestPool(k: 16, retry: RetryPolicy());
  await pool.runAll([
    for (final id in ids)
      PoolTask<void>(_trace.newId(), (attempt) => client.getPerfume(id, intento: attempt)),
  ]);
}

int _median(List<int> values) {
  final sorted = [...values]..sort();
  return sorted[sorted.length ~/ 2];
}

// ─────────────────────────── Pool limitado a K ───────────────────────────

/// Pide [n] perfumes (cada uno tarda [retraso] ms en el servidor) con un pool
/// de K a la vez, para cada K de [ks], [reps] veces cada uno.
Future<ExperimentReport> runPoolK({
  List<int> ks = const [1, 4, 8, 16],
  int reps = 3,
  int n = 48,
  int retraso = 300,
  void Function(String)? progress,
}) async {
  final client = CatalogoHttpClient();
  _trace.clear();
  final List<String> ids = (await fetchIndexIds(client)).take(n).toList();
  progress?.call('Calentando la función con ${ids.length} perfumes...');
  await warmUp(client, ids);

  final StringBuffer table = StringBuffer()
    ..writeln('${ids.length} peticiones a /perfume/<id>?retraso=$retraso')
    ..writeln()
    ..writeln('| K  | rep 1 (ms) | rep 2 (ms) | rep 3 (ms) | mediana (ms) | ideal n·retraso/K (ms) |')
    ..writeln('|----|-----------:|-----------:|-----------:|-------------:|-----------------------:|');
  // De cada K guardamos la traza de la 1.ª repetición (todas serían miles de
  // líneas iguales).
  final List<String> keptTrace = [];

  for (final int k in ks) {
    final List<int> totals = [];
    for (int rep = 1; rep <= reps; rep++) {
      progress?.call('K=$k, repetición $rep de $reps...');
      _trace.clear();
      final pool = RequestPool(k: k);
      final tasks = [
        for (final id in ids)
          PoolTask<void>(
            _trace.newId(),
            (attempt) => client.getPerfume(id, retraso: retraso, intento: attempt),
          ),
      ];
      final Stopwatch sw = Stopwatch()..start();
      await pool.runAll(tasks);
      totals.add(sw.elapsedMilliseconds);
      final int failed = tasks.where((t) => t.state == TaskState.fallida).length;
      if (rep == 1) {
        keptTrace
          ..add('--- K=$k, repetición 1: ${sw.elapsedMilliseconds} ms, fallidas: $failed ---')
          ..addAll(_trace.lines);
      }
    }
    final String reps3 = [for (int i = 0; i < 3; i++) i < totals.length ? '${totals[i]}' : '-']
        .map((t) => t.padLeft(10))
        .join(' | ');
    final int ideal = (ids.length * retraso / k).round();
    table.writeln('| ${'$k'.padRight(2)} | $reps3 | ${'${_median(totals)}'.padLeft(12)} '
        '| ${'$ideal'.padLeft(22)} |');
  }
  return ExperimentReport('Pool de peticiones concurrentes limitado a K', table.toString(), keptTrace);
}

/// 12 peticiones con K=4; las de índice múltiplo de 4 (0, 4, 8) fallan con
/// 503 los dos primeros intentos y salen bien al tercero.
Future<ExperimentReport> runRetries({int n = 12, int k = 4, int retraso = 200}) async {
  final client = CatalogoHttpClient();
  _trace.clear();
  final List<String> ids = (await fetchIndexIds(client)).take(n).toList();
  _trace.clear();

  final pool = RequestPool(k: k);
  final tasks = [
    for (int i = 0; i < ids.length; i++)
      PoolTask<void>(
        _trace.newId(),
        (attempt) => client.getPerfume(
          ids[i],
          retraso: retraso,
          fallos: i % 4 == 0 ? 2 : 0,
          intento: attempt,
        ),
      ),
  ];
  final Stopwatch sw = Stopwatch()..start();
  await pool.runAll(tasks);

  final StringBuffer out = StringBuffer()
    ..writeln('${tasks.length} peticiones, K=$k, retraso=$retraso ms; las de índice '
        'múltiplo de 4 llevan fallos=2 (503 en los intentos 1 y 2).')
    ..writeln('Esperas entre reintentos: 200 ms, 400 ms, 800 ms (máx. 3 reintentos).')
    ..writeln('Total: ${sw.elapsedMilliseconds} ms')
    ..writeln();
  for (int i = 0; i < tasks.length; i++) {
    final t = tasks[i];
    out.writeln('#${t.id}  índice $i  ${t.state.name}  intentos: ${t.attempts}');
  }
  return ExperimentReport('Reintentos con espera creciente', out.toString().trimRight(), _trace.lines);
}

// ───────────────────────── Peticiones duplicadas ─────────────────────────

/// [runs] veces: la ficha y el armario piden a la vez el mismo perfume.
/// Cuenta los duplicados en el servidor (/contador) y en el móvil
/// (peticiones HTTP que salieron de verdad).
Future<ExperimentReport> runDuplicates(
  DedupMode mode, {
  int runs = 100,
  int retraso = 100,
  void Function(String)? progress,
}) async {
  final setupClient = CatalogoHttpClient();
  _trace.clear();
  final List<String> all = await fetchIndexIds(setupClient);
  final List<String> ids = [for (int i = 0; i < runs; i++) all[i % all.length]];
  final int distinct = ids.toSet().length;
  await setupClient.resetCounter();
  _trace.clear();

  // Un cliente solo para el repositorio: así sentRequests cuenta únicamente
  // las peticiones de perfumes, no las del contador.
  // Repositorio propio del experimento: no toca el de la app.
  final repo = PerfumeRepository()
    ..mode = mode
    ..retraso = retraso
    ..client = CatalogoHttpClient()
    ..sharedHits = 0;
  final detail = CatalogDetailLoader(repo);
  final vault = VaultLoader(repo);

  final Stopwatch sw = Stopwatch()..start();
  for (int i = 0; i < ids.length; i++) {
    if (i % 20 == 0) progress?.call('Ejecución ${i + 1} de ${ids.length}...');
    // Las dos "pantallas" a la vez: ninguna espera a la otra.
    await Future.wait([detail.load(ids[i]), vault.load(ids[i])]);
  }
  final int elapsed = sw.elapsedMilliseconds;

  final Map<String, int> counter = await setupClient.getCounter();
  int serverCalls = 0;
  int serverDuplicates = 0;
  counter.forEach((resource, calls) {
    if (resource.startsWith('perfume/')) {
      serverCalls += calls;
      serverDuplicates += calls - 1;
    }
  });
  final int sent = repo.client.sentRequests;

  // Si hay menos perfumes que ejecuciones, algunos se repiten y el servidor
  // los cuenta más de una vez sin ser duplicados "a la vez". Lo restamos.
  final int repeatsByDesign = ids.length - distinct;
  final String summary = [
    'Modo: ${mode.name}',
    '$runs ejecuciones (ficha + armario a la vez), retraso=$retraso ms, '
        '$distinct perfumes distintos, $elapsed ms en total',
    '',
    'Servidor (/contador): $serverCalls llamadas a perfumes, '
        'duplicadas = suma(n-1) = ${serverDuplicates - repeatsByDesign}',
    'Móvil: $sent peticiones HTTP enviadas para ${ids.length} perfumes '
        '-> duplicadas = ${sent - ids.length}',
    'Peticiones reutilizadas en curso: ${repo.sharedHits}',
    'Peticiones en curso al acabar: ${repo.inFlight}',
  ].join('\n');
  return ExperimentReport('Peticiones duplicadas (${mode.name})', summary, _trace.lines);
}

// ───────────────────────── Cola con prioridad ─────────────────────────

/// 8 peticiones de fondo; a los 100 ms llegan 3 del usuario, que deben
/// adelantar a las de fondo que aún esperan.
Future<ExperimentReport> runPriority({
  int slots = 1,
  Duration maxEsperaFondo = const Duration(milliseconds: 1500),
  bool aging = true,
  int retraso = 400,
}) async {
  final client = CatalogoHttpClient();
  _trace.clear();
  final List<String> ids = (await fetchIndexIds(client)).take(11).toList();
  _trace.clear();

  final queue = PriorityRequestQueue(slots: slots, maxEsperaFondo: maxEsperaFondo, aging: aging);
  final List<Future<void>> all = [];
  for (int i = 0; i < 8; i++) {
    final String id = _trace.newId();
    all.add(queue.add(Priority.fondo, id,
        () => client.getPerfume(ids[i], retraso: retraso, id: id)));
  }
  await Future<void>.delayed(const Duration(milliseconds: 100));
  for (int i = 8; i < 11; i++) {
    final String id = _trace.newId();
    all.add(queue.add(Priority.usuario, id,
        () => client.getPerfume(ids[i], retraso: retraso, id: id)));
  }
  await Future.wait(all);

  return ExperimentReport(
    'Cola con prioridad: el usuario adelanta al fondo',
    [
      'K=$slots, aging=${aging ? 'sí' : 'no'} (maxEsperaFondo=${maxEsperaFondo.inMilliseconds} ms), '
          'retraso=$retraso ms',
      '8 de fondo encoladas en t=0; 3 de usuario en t=100 ms.',
      '',
      'Orden en que empezaron:',
      _startOrder(queue),
      '',
      queue.summary(),
    ].join('\n'),
    _trace.lines,
  );
}

/// El usuario encola una petición cada 150 ms durante 6 s, con 4 de fondo
/// pendientes desde el principio. Sin aging el fondo no sale hasta que el
/// usuario para; con aging sale cada ~maxEsperaFondo.
Future<ExperimentReport> runAging({
  required bool aging,
  int slots = 1,
  Duration maxEsperaFondo = const Duration(milliseconds: 1500),
  int retraso = 300,
  Duration userEvery = const Duration(milliseconds: 150),
  Duration userFor = const Duration(seconds: 6),
}) async {
  final client = CatalogoHttpClient();
  _trace.clear();
  final List<String> ids = await fetchIndexIds(client);
  _trace.clear();

  final queue = PriorityRequestQueue(slots: slots, maxEsperaFondo: maxEsperaFondo, aging: aging);
  final List<Future<void>> all = [];
  int next = 0;
  String nextPerfume() => ids[next++ % ids.length];

  for (int i = 0; i < 4; i++) {
    final String id = _trace.newId();
    final String perfume = nextPerfume();
    all.add(queue.add(Priority.fondo, id,
        () => client.getPerfume(perfume, retraso: retraso, id: id)));
  }
  final Stopwatch sw = Stopwatch()..start();
  while (sw.elapsed < userFor) {
    final String id = _trace.newId();
    final String perfume = nextPerfume();
    all.add(queue.add(Priority.usuario, id,
        () => client.getPerfume(perfume, retraso: retraso, id: id)));
    await Future<void>.delayed(userEvery);
  }
  final int userStoppedMs = queue.nowMs;
  await Future.wait(all);

  final List<QueuedTask> fondo = [
    for (final t in queue.history)
      if (t.priority == Priority.fondo) t,
  ];
  return ExperimentReport(
    'Anti-inanición (aging ${aging ? 'ON' : 'OFF'})',
    [
      'K=$slots, aging=${aging ? 'sí' : 'no'}, maxEsperaFondo=${maxEsperaFondo.inMilliseconds} ms, '
          'retraso=$retraso ms',
      '4 de fondo encoladas en t=0; el usuario encola una cada ${userEvery.inMilliseconds} ms '
          'durante ${userFor.inSeconds} s (dejó de pedir en t=$userStoppedMs ms).',
      '',
      'Cuándo empezó cada tarea de fondo:',
      for (final t in fondo) '  #${t.id}: t=${t.startedMs} ms (esperó ${t.waitMs} ms)',
      '',
      queue.summary(),
    ].join('\n'),
    _trace.lines,
  );
}

String _startOrder(PriorityRequestQueue queue) {
  final started = [...queue.history]..sort((a, b) => a.startedMs!.compareTo(b.startedMs!));
  return started
      .map((t) => '${t.priority == Priority.usuario ? 'U' : 'F'}#${t.id}')
      .join(' → ');
}
