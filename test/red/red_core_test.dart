import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:perfume_dex/services/red/catalogo_http_client.dart';
import 'package:perfume_dex/services/red/perfume_repository.dart';
import 'package:perfume_dex/services/red/priority_queue.dart';
import 'package:perfume_dex/services/red/request_pool.dart';
import 'package:perfume_dex/services/red/retry_policy.dart';

// Servidor falso: responde /perfume/<id> tras [delay], cuenta las llamadas y
// apunta cuántas había a la vez como máximo. Con fallos=N responde 503
// mientras la cabecera X-Intento sea <= N, igual que la función de verdad.
class FakeServer {
  final Duration delay;
  final Map<String, int> calls = {};
  final List<String> order = []; // orden en que llegan las peticiones
  int inFlight = 0;
  int maxInFlight = 0;

  FakeServer({this.delay = const Duration(milliseconds: 20)});

  late final http.Client client = MockClient((request) async {
    final String id = request.url.pathSegments.last;
    calls[id] = (calls[id] ?? 0) + 1;
    order.add(id);
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    await Future<void>.delayed(delay);
    inFlight--;

    // Los ids "falla2-..." fallan los dos primeros intentos, como fallos=2.
    final int fallos = id.startsWith('falla2-')
        ? 2
        : int.tryParse(request.url.queryParameters['fallos'] ?? '') ?? 0;
    final int intento = int.parse(request.headers['X-Intento'] ?? '1');
    if (intento <= fallos) return http.Response('{"error":"Fallo provocado"}', 503);
    if (id == 'no-existe') return http.Response('{"error":"No existe"}', 404);
    return http.Response(jsonEncode({'id': id, 'name': 'Perfume $id'}), 200);
  });
}

Future<void> _noWait(Duration _) async {}

void main() {
  group('RetryPolicy', () {
    test('espera 200, 400 y 800 ms', () {
      final policy = RetryPolicy();
      expect([1, 2, 3].map((r) => policy.delayBefore(r).inMilliseconds), [200, 400, 800]);
      expect(policy.maxAttempts, 4);
    });

    test('solo reintenta errores temporales', () {
      expect(isRetryable(HttpStatusException(503, '')), isTrue);
      expect(isRetryable(HttpStatusException(429, '')), isTrue);
      expect(isRetryable(TimeoutException('lento')), isTrue);
      expect(isRetryable(http.ClientException('sin red')), isTrue);
      expect(isRetryable(HttpStatusException(404, '')), isFalse);
      expect(isRetryable(const FormatException('json roto')), isFalse);
    });
  });

  group('withRetry', () {
    test('repite un 503 y devuelve el resultado del 3.er intento', () async {
      final List<int> waits = [];
      final int result = await withRetry<int>(
        (attempt) async {
          if (attempt < 3) throw HttpStatusException(503, '');
          return attempt;
        },
        onRetry: (attempt, e, wait) => waits.add(wait.inMilliseconds),
        sleep: _noWait,
      );
      expect(result, 3);
      expect(waits, [200, 400]);
    });

    test('un 404 sale a la primera, sin reintentar', () async {
      int calls = 0;
      await expectLater(
        withRetry<void>((_) async {
          calls++;
          throw HttpStatusException(404, '');
        }, sleep: _noWait),
        throwsA(isA<HttpStatusException>()),
      );
      expect(calls, 1);
    });

    test('se rinde tras 3 reintentos', () async {
      int calls = 0;
      await expectLater(
        withRetry<void>((_) async {
          calls++;
          throw TimeoutException('lento');
        }, sleep: _noWait),
        throwsA(isA<TimeoutException>()),
      );
      expect(calls, 4);
    });
  });

  group('RequestPool', () {
    test('nunca hay más de K peticiones a la vez', () async {
      final server = FakeServer();
      final client = CatalogoHttpClient(client: server.client);
      final pool = RequestPool(k: 3);
      final tasks = [
        for (int i = 0; i < 12; i++)
          PoolTask<void>('t$i', (a) => client.getPerfume('p$i', intento: a)),
      ];
      await pool.runAll(tasks);

      expect(server.maxInFlight, 3);
      expect(tasks.every((t) => t.state == TaskState.terminada), isTrue);
    });

    test('reintenta un 503 y acaba terminada al tercer intento', () async {
      final server = FakeServer();
      final client = CatalogoHttpClient(client: server.client);
      final pool = RequestPool(k: 2, sleep: _noWait);
      final task = PoolTask<void>('t', (a) => client.getPerfume('p', fallos: 2, intento: a));
      await pool.runAll([task]);

      expect(task.state, TaskState.terminada);
      expect(task.attempts, 3);
      expect(server.calls['p'], 3);
    });

    test('un 404 no se reintenta', () async {
      final server = FakeServer();
      final client = CatalogoHttpClient(client: server.client);
      final pool = RequestPool(k: 1, sleep: _noWait);
      final task = PoolTask<void>('t', (a) => client.getPerfume('no-existe', intento: a));
      await pool.runAll([task]);

      expect(task.state, TaskState.fallida);
      expect(task.attempts, 1);
    });

    test('tras 3 reintentos se rinde', () async {
      final server = FakeServer();
      final client = CatalogoHttpClient(client: server.client);
      final pool = RequestPool(k: 1, sleep: _noWait);
      final task = PoolTask<void>('t', (a) => client.getPerfume('p', fallos: 10, intento: a));
      await pool.runAll([task]);

      expect(task.state, TaskState.fallida);
      expect(task.attempts, 4);
    });
  });

  group('PerfumeRepository', () {
    Future<int> duplicatesIn(DedupMode mode) async {
      final server = FakeServer();
      final repo = PerfumeRepository()
        ..mode = mode
        ..client = CatalogoHttpClient(client: server.client);
      final detail = CatalogDetailLoader(repo);
      final vault = VaultLoader(repo);
      for (int i = 0; i < 100; i++) {
        await Future.wait([detail.load('p$i'), vault.load('p$i')]);
      }
      expect(repo.inFlight, 0);
      return server.calls.values.fold<int>(0, (sum, n) => sum + n - 1);
    }

    test('sin protección: 100 duplicadas en 100 ejecuciones', () async {
      expect(await duplicatesIn(DedupMode.sinProteccion), 100);
    });

    test('con protección: 0 duplicadas en 100 ejecuciones', () async {
      expect(await duplicatesIn(DedupMode.conProteccion), 0);
    });

    test('no es una caché: al acabar, la siguiente vez se vuelve a pedir', () async {
      final server = FakeServer();
      final repo = PerfumeRepository()
        ..mode = DedupMode.conProteccion
        ..client = CatalogoHttpClient(client: server.client);
      await repo.getPerfume('p', who: 'ficha');
      await repo.getPerfume('p', who: 'armario');
      expect(server.calls['p'], 2);
    });
  });

  group('Repositorio de la app (cola + protección)', () {
    // Igual que PerfumeRepository.instance, pero con el servidor falso.
    ({PerfumeRepository repo, FakeServer server}) appRepo({int slots = 4}) {
      final server = FakeServer();
      final repo = PerfumeRepository(queue: PriorityRequestQueue(slots: slots))
        ..client = CatalogoHttpClient(client: server.client)
        ..retryPolicy = RetryPolicy(baseDelay: const Duration(milliseconds: 1));
      return (repo: repo, server: server);
    }

    test('ficha y armario a la vez: una sola petición HTTP por la cola', () async {
      final (:repo, :server) = appRepo();
      final results = await Future.wait([
        CatalogDetailLoader(repo).load('p1'),
        VaultLoader(repo).load('p1'),
      ]);
      expect(server.calls['p1'], 1);
      expect(results[0]['name'], results[1]['name']);
      expect(repo.sharedHits, 1);
      expect(repo.inFlight, 0);
    });

    test('nunca más de K peticiones a la vez (la cola hace de pool)', () async {
      final (:repo, :server) = appRepo(slots: 2);
      await Future.wait([for (int i = 0; i < 8; i++) VaultLoader(repo).load('p$i')]);
      expect(server.maxInFlight, 2);
    });

    test('la ficha adelanta a las cargas de fondo del armario', () async {
      final (:repo, :server) = appRepo(slots: 1);
      final all = [for (int i = 1; i <= 4; i++) VaultLoader(repo).load('a$i')];
      all.add(CatalogDetailLoader(repo).load('ficha'));
      await Future.wait(all);
      // a1 ya estaba en curso; la ficha va justo después.
      expect(server.order, ['a1', 'ficha', 'a2', 'a3', 'a4']);
    });

    test('si la ficha pide algo que el armario tenía en cola, lo sube', () async {
      final (:repo, :server) = appRepo(slots: 1);
      final all = [for (int i = 1; i <= 3; i++) VaultLoader(repo).load('a$i')];
      all.add(CatalogDetailLoader(repo).load('a3')); // ya pedido por el armario
      await Future.wait(all);
      expect(server.order, ['a1', 'a3', 'a2']);
      expect(server.calls['a3'], 1); // reutilizada, no duplicada
    });

    test('reintenta dentro de la cola un fallo temporal', () async {
      final (:repo, :server) = appRepo();
      final data = await CatalogDetailLoader(repo).load('falla2-x');
      expect(data['id'], 'falla2-x');
      expect(server.calls['falla2-x'], 3);
    });
  });

  group('PriorityRequestQueue', () {
    // Tarea falsa que tarda [ms] y apunta su id al empezar.
    Future<void> Function() job(List<String> order, String id, int ms) => () async {
          order.add(id);
          await Future<void>.delayed(Duration(milliseconds: ms));
        };

    test('el usuario adelanta a las de fondo pendientes', () async {
      final queue = PriorityRequestQueue(slots: 1, aging: false);
      final order = <String>[];
      final all = [
        for (int i = 1; i <= 4; i++) queue.add(Priority.fondo, 'f$i', job(order, 'f$i', 30)),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 10));
      all.add(queue.add(Priority.usuario, 'u1', job(order, 'u1', 30)));
      await Future.wait(all);

      // f1 ya estaba en curso (no se interrumpe); u1 va justo después.
      expect(order, ['f1', 'u1', 'f2', 'f3', 'f4']);
    });

    test('devuelve el resultado de la tarea', () async {
      final queue = PriorityRequestQueue(slots: 1);
      final int value = await queue.add(Priority.usuario, 'u', () async => 42);
      expect(value, 42);
    });

    test('promote sube una de fondo pendiente por delante de las demás', () async {
      final queue = PriorityRequestQueue(slots: 1, aging: false);
      final order = <String>[];
      final all = [
        for (int i = 1; i <= 3; i++) queue.add(Priority.fondo, 'f$i', job(order, 'f$i', 20)),
      ];
      expect(queue.promote('f3'), isTrue);
      expect(queue.promote('f1'), isFalse); // ya estaba en curso
      await Future.wait(all);
      expect(order, ['f1', 'f3', 'f2']);
    });

    test('sin aging el fondo espera mientras el usuario no pare; con aging no',
        () async {
      Future<int> fondoStart(bool aging) async {
        final queue = PriorityRequestQueue(
          slots: 1,
          aging: aging,
          maxEsperaFondo: const Duration(milliseconds: 100),
        );
        final all = [queue.add(Priority.usuario, 'u0', job([], 'u0', 20))];
        all.add(queue.add(Priority.fondo, 'f1', job([], 'f1', 20)));
        // El usuario no para de pedir durante 400 ms.
        for (int i = 1; i <= 20; i++) {
          all.add(queue.add(Priority.usuario, 'u$i', job([], 'u$i', 20)));
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        await Future.wait(all);
        return queue.history.firstWhere((t) => t.id == 'f1').startedMs!;
      }

      final int withoutAging = await fondoStart(false);
      final int withAging = await fondoStart(true);
      expect(withoutAging, greaterThan(380));
      expect(withAging, lessThan(250));
    });
  });
}
