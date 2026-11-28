import 'dart:async';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'catalogo_http_client.dart';

/// Cuándo y cuánto esperar antes de repetir una petición que ha fallado.
///
/// Espera creciente (exponencial): 200 ms, 400 ms, 800 ms... Doblar la espera
/// da tiempo al servidor a recuperarse en vez de machacarlo justo cuando peor
/// está.
///
/// [jitter] añade un trozo al azar. En una app real conviene: si mil móviles
/// fallan a la vez, sin azar reintentarían todos a la vez otra vez. En los
/// experimentos va apagado para que las trazas salgan con números redondos.
class RetryPolicy {
  /// Reintentos como mucho (sin contar el primer intento).
  final int maxRetries;
  final Duration baseDelay;
  final bool jitter;
  final Random _random;

  RetryPolicy({
    this.maxRetries = 3,
    this.baseDelay = const Duration(milliseconds: 200),
    this.jitter = false,
    Random? random,
  }) : _random = random ?? Random();

  /// Sin reintentos: un solo intento.
  factory RetryPolicy.none() => RetryPolicy(maxRetries: 0);

  /// Intentos en total, contando el primero.
  int get maxAttempts => maxRetries + 1;

  /// Espera antes del reintento número [retry] (1, 2, 3...).
  /// Con jitter: la mitad fija y la otra mitad al azar.
  Duration delayBefore(int retry) {
    final int ms = baseDelay.inMilliseconds * pow(2, retry - 1).toInt();
    if (!jitter) return Duration(milliseconds: ms);
    return Duration(milliseconds: ms ~/ 2 + _random.nextInt(ms ~/ 2 + 1));
  }
}

/// ¿Merece la pena repetir la petición tras este error?
///
/// Sí, si el fallo es TEMPORAL: puede que a la próxima funcione.
///   - 503 (servicio no disponible) y 429 (demasiadas llamadas)
///   - timeout: la respuesta no llegó a tiempo
///   - sin conexión: el paquete http envuelve el SocketException de dart:io en
///     un ClientException (así este fichero no depende de dart:io y compila
///     también en web)
/// No, si es PERMANENTE: repetir daría lo mismo y solo gastaría.
///   - 400 (petición mal hecha), 404 (no existe), 403...
bool isRetryable(Object error) {
  if (error is TimeoutException) return true;
  if (error is http.ClientException) return true;
  if (error is HttpStatusException) {
    return error.statusCode == 503 || error.statusCode == 429;
  }
  return false;
}

/// Ejecuta [action] y, si falla con un error temporal ([isRetryable]), la
/// repite según [policy]: 200 ms, 400 ms, 800 ms... [action] recibe el número
/// de intento (1, 2, 3...), que el cliente manda en la cabecera X-Intento.
///
/// Es lo mismo que hace el RequestPool con cada tarea, pero suelto, para
/// usarlo donde no hay pool (por ejemplo, dentro de la cola con prioridad de
/// la app). [onRetry] avisa antes de cada espera, para la traza.
/// [sleep] se puede cambiar en los tests para no esperar de verdad.
Future<T> withRetry<T>(
  Future<T> Function(int attempt) action, {
  RetryPolicy? policy,
  void Function(int attempt, Object error, Duration wait)? onRetry,
  Future<void> Function(Duration)? sleep,
}) async {
  final RetryPolicy p = policy ?? RetryPolicy();
  final Future<void> Function(Duration) wait =
      sleep ?? ((d) => Future<void>.delayed(d));
  for (int attempt = 1;; attempt++) {
    try {
      return await action(attempt);
    } catch (e) {
      // Error permanente o sin reintentos: se lo pasamos a quien llamó.
      if (!isRetryable(e) || attempt > p.maxRetries) rethrow;
      final Duration delay = p.delayBefore(attempt);
      onRetry?.call(attempt, e, delay);
      await wait(delay);
    }
  }
}
