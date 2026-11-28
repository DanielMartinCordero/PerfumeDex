import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../config/red_config.dart';
import 'trace_log.dart';

/// La función respondió, pero con un código distinto de 200 (404, 429, 503...).
/// Guardamos el código para poder decidir después si merece la pena reintentar.
class HttpStatusException implements Exception {
  final int statusCode;
  final String body;

  HttpStatusException(this.statusCode, this.body);

  @override
  String toString() => 'HttpStatusException($statusCode): $body';
}

/// Un único http.Client para toda la app y el script.
///
/// El cliente guarda las conexiones abiertas (keep-alive): la segunda
/// petición al mismo servidor se ahorra abrir la conexión TCP y el saludo TLS,
/// que pueden costar más que la propia petición. Si cada petición creara su
/// propio cliente, pagaríamos ese coste siempre. Por eso no se cierra nunca.
final http.Client sharedHttpClient = http.Client();

/// Cliente mínimo para la Cloud Function `catalogoHttp`.
///
/// getRaw devuelve el cuerpo de la respuesta como String SIN decodificar.
/// Así medimos por separado lo que tarda la red y lo que tarda jsonDecode,
/// que se hace después (en el hilo principal o en un isolate).
///
/// Es Dart puro: lo usan la app y el script de consola.
class CatalogoHttpClient {
  static const Duration defaultTimeout = Duration(seconds: 15);

  final http.Client _http;
  final TraceLog _trace;

  /// Cuántas peticiones HTTP ha mandado de verdad este cliente. Sirve para
  /// contar duplicados también desde el lado del móvil.
  int sentRequests = 0;

  // Se puede pasar otro http.Client (por ejemplo, uno falso en los tests).
  CatalogoHttpClient({http.Client? client, TraceLog? trace})
      : _http = client ?? sharedHttpClient,
        _trace = trace ?? TraceLog.instance;

  /// GET a [path] (p. ej. '/catalogo'). [intento] viaja en la cabecera
  /// X-Intento y [id] en X-Request-Id; si no se da id, se genera uno.
  ///
  /// [timeout]: si la respuesta tarda más, se lanza TimeoutException. OJO: el
  /// timeout solo deja de ESPERAR en el móvil; la petición ya ha salido y el
  /// servidor la sigue atendiendo igual.
  Future<String> getRaw(
    String path, {
    Map<String, String>? query,
    int intento = 1,
    String? id,
    Duration timeout = defaultTimeout,
  }) {
    return _send('GET', path, query: query, intento: intento, id: id, timeout: timeout);
  }

  /// POST sin cuerpo (lo usa /contador/reset).
  Future<String> postRaw(String path, {String? id}) {
    return _send('POST', path, id: id, timeout: defaultTimeout);
  }

  /// Un perfume de `/perfume/<id>`, ya decodificado (es pequeño: no hace falta
  /// isolate). [retraso] y [fallos] los usa la función para simular un
  /// servidor lento o que falla (ver functions/catalogo_http.py).
  Future<Map<String, dynamic>> getPerfume(
    String perfumeId, {
    int retraso = 0,
    int fallos = 0,
    int intento = 1,
    String? id,
    Duration timeout = defaultTimeout,
  }) async {
    final String body = await getRaw(
      '/perfume/${Uri.encodeComponent(perfumeId)}',
      query: {
        if (retraso > 0) 'retraso': '$retraso',
        if (fallos > 0) 'fallos': '$fallos',
      },
      intento: intento,
      id: id,
      timeout: timeout,
    );
    return jsonDecode(body) as Map<String, dynamic>;
  }

  /// Cuántas veces ha recibido la función cada recurso desde el último reset.
  Future<Map<String, int>> getCounter({String? id}) async {
    final String body = await getRaw('/contador', id: id);
    final Map<String, dynamic> calls =
        (jsonDecode(body) as Map<String, dynamic>)['llamadas'] as Map<String, dynamic>;
    return calls.map((key, value) => MapEntry(key, value as int));
  }

  Future<void> resetCounter({String? id}) => postRaw('/contador/reset', id: id);

  Future<String> _send(
    String method,
    String path, {
    Map<String, String>? query,
    int intento = 1,
    String? id,
    required Duration timeout,
  }) async {
    final String requestId = id ?? _trace.newId();
    // Sin parámetros no ponemos "?" al final de la URL.
    final Uri base = Uri.parse('$catalogoHttpBaseUrl$path');
    final Uri uri =
        query == null || query.isEmpty ? base : base.replace(queryParameters: query);
    final Map<String, String> headers = {
      'X-Request-Id': requestId,
      'X-Intento': '$intento',
    };

    _trace.log(requestId, 'inicio $method $path${_queryText(query)} (intento $intento)');

    // El cronómetro mide SOLO la red: desde que sale la petición hasta tener
    // el cuerpo entero como String. La decodificación no entra aquí.
    final Stopwatch sw = Stopwatch()..start();
    sentRequests++;
    final http.Response response;
    try {
      final Future<http.Response> request = method == 'POST'
          ? _http.post(uri, headers: headers)
          : _http.get(uri, headers: headers);
      response = await request.timeout(timeout);
    } catch (e) {
      _trace.log(requestId, 'error de red tras ${sw.elapsedMilliseconds} ms: $e');
      rethrow;
    }
    // Decodificamos los bytes como UTF-8 a mano: si la respuesta no dijera el
    // charset, response.body usaría latin1 y estropearía las tildes.
    final String body = utf8.decode(response.bodyBytes);
    sw.stop();

    final int kb = (response.bodyBytes.length / 1024).round();
    _trace.log(requestId,
        'fin red ${response.statusCode} (${sw.elapsedMilliseconds} ms, $kb KB)');

    if (response.statusCode != 200) {
      throw HttpStatusException(response.statusCode, body);
    }
    return body;
  }

  static String _queryText(Map<String, String>? query) {
    if (query == null || query.isEmpty) return '';
    return '?${query.entries.map((e) => '${e.key}=${e.value}').join('&')}';
  }
}
