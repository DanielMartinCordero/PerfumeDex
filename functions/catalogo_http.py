"""Cloud Function `catalogoHttp`: el catálogo servido por HTTP + JSON.

Va aparte de nearbyStores: tiene sus propias opciones y su propio límite, y
se despliega sola con

    firebase deploy --only functions:catalogoHttp

así que desplegarla no cambia nada de lo que ya está en producción. Cuando
deje de hacer falta: firebase functions:delete catalogoHttp

Rutas:
  GET  /catalogo?copias=N   Índice del catálogo (catalog/searchIndex)
                            repetido N veces (1-20): una respuesta grande
                            para medir jsonDecode.
  GET  /perfume/<id>        Un perfume (perfumes/<id>). Parámetros:
                              retraso=ms  espera artificial antes de responder
                              fallos=N    responde 503 mientras el intento
                                          (cabecera X-Intento) sea <= N
  GET  /contador            Llamadas recibidas a cada recurso desde el
                            último reinicio (para contar duplicados).
  POST /contador/reset      Pone el contador a cero.

La app manda en cada petición la cabecera X-Request-Id; la función la
devuelve y la escribe en el log, para poder cruzar las trazas de los dos
lados.
"""

import json
import threading
import time

from firebase_admin import firestore
from firebase_functions import https_fn, options

import rate_limit

# Límites de la URL: es pública y no pide sesión, así que lleva un tope fijo
# de llamadas por minuto para todos (no por usuario).
MAX_CALLS_PER_MIN = 1200
MAX_COPIES = 20
MAX_DELAY_MS = 5000
MAX_FAILURES = 10

# Estado compartido por todas las peticiones que atiende esta copia de la
# función. Con concurrency > 1 varias peticiones se ejecutan a la vez, cada
# una en su hilo: el cerrojo (_lock) hace que solo un hilo a la vez toque
# estos diccionarios, para que dos sumas al contador no se pisen.
_lock = threading.Lock()
_counter = {}        # {"perfume/abc": 3, "catalogo": 1}
_recent_calls = {}   # historial para rate_limit
_index_cache = None  # lista del índice, se lee de Firestore una vez
_perfume_cache = {}  # {id: perfume}, cada perfume se lee una vez


@https_fn.on_request(
    region="europe-southwest1",
    # UNA sola copia: así el contador en memoria ve todas las llamadas y el
    # recuento de duplicados es exacto.
    max_instances=1,
    min_instances=0,
    # Esa única copia atiende hasta 16 peticiones a la vez. Cloud Run solo
    # permite concurrency > 1 con al menos 1 CPU entera (con 256 MB y menos
    # de 1 CPU, como nearbyStores, atiende de una en una).
    concurrency=16,
    cpu=1,
    memory=options.MemoryOption.MB_512,
    timeout_sec=30,
)
def catalogoHttp(req: https_fn.Request) -> https_fn.Response:  # noqa: N802
    request_id = req.headers.get("X-Request-Id", "sin-id")[:64]
    path = req.path.rstrip("/") or "/"

    with _lock:
        allowed = rate_limit.allow_call(
            _recent_calls, "todos", time.monotonic(),
            max_calls=MAX_CALLS_PER_MIN, window_sec=60,
        )
    if not allowed:
        return _json({"error": "Demasiadas llamadas"}, 429, request_id)

    if path == "/catalogo" and req.method == "GET":
        return _catalog(req, request_id)
    if path.startswith("/perfume/") and req.method == "GET":
        return _perfume(req, request_id, path[len("/perfume/"):])
    if path == "/contador" and req.method == "GET":
        with _lock:
            snapshot = dict(_counter)
        return _json({"llamadas": snapshot}, 200, request_id)
    if path == "/contador/reset" and req.method == "POST":
        with _lock:
            _counter.clear()
        return _json({"ok": True}, 200, request_id)

    return _json({"error": "Ruta desconocida"}, 404, request_id)


def _catalog(req, request_id):
    copies = _int_arg(req, "copias", 1, 1, MAX_COPIES)
    n = _count("catalogo")
    print(f"RED req={request_id} recurso=catalogo copias={copies} n={n}")

    items = _load_index()
    out = []
    for copy in range(copies):
        for item in items:
            # Las copias llevan otro id (abc~1, abc~2...) para no repetir ids.
            out.append(item if copy == 0 else {**item, "id": f"{item.get('id')}~{copy}"})
    return _json({"copias": copies, "total": len(out), "items": out}, 200, request_id)


def _perfume(req, request_id, perfume_id):
    if not perfume_id or "/" in perfume_id:
        return _json({"error": "id no válido"}, 400, request_id)

    resource = f"perfume/{perfume_id}"
    n = _count(resource)
    attempt = _attempt(req)
    delay_ms = _int_arg(req, "retraso", 0, 0, MAX_DELAY_MS)
    fail_until = _int_arg(req, "fallos", 0, 0, MAX_FAILURES)
    print(f"RED req={request_id} recurso={resource} intento={attempt} retraso={delay_ms} n={n}")

    # Espera artificial: simula una red o un servidor lentos. Solo duerme
    # este hilo; las demás peticiones siguen atendiéndose.
    if delay_ms:
        time.sleep(delay_ms / 1000)

    # Fallo provocado: los primeros `fallos` intentos reciben 503 (servicio
    # no disponible), que es un error temporal y por tanto reintentable.
    if attempt <= fail_until:
        return _json({"error": "Fallo provocado", "intento": attempt}, 503, request_id)

    perfume = _load_perfume(perfume_id)
    if perfume is None:
        return _json({"error": "No existe"}, 404, request_id)
    return _json(perfume, 200, request_id)


def _load_index():
    """catalog/searchIndex, leído de Firestore la primera vez y luego de memoria."""
    global _index_cache
    if _index_cache is None:
        snap = firestore.client().collection("catalog").document("searchIndex").get()
        _index_cache = (snap.to_dict() or {}).get("items", [])
    return _index_cache


def _load_perfume(perfume_id):
    """perfumes/<id>, leído de Firestore la primera vez y luego de memoria."""
    if perfume_id not in _perfume_cache:
        snap = firestore.client().collection("perfumes").document(perfume_id).get()
        if not snap.exists:
            return None
        _perfume_cache[perfume_id] = {"id": snap.id, **snap.to_dict()}
    return _perfume_cache[perfume_id]


def _count(resource):
    with _lock:
        _counter[resource] = _counter.get(resource, 0) + 1
        return _counter[resource]


def _attempt(req):
    """Número de intento que manda la app: 1 la primera vez, 2 el primer reintento..."""
    try:
        return max(1, int(req.headers.get("X-Intento", "1")))
    except ValueError:
        return 1


def _int_arg(req, name, default, low, high):
    """Parámetro entero de la URL, acotado entre low y high."""
    try:
        value = int(req.args.get(name, default))
    except (TypeError, ValueError):
        value = default
    return max(low, min(high, value))


def _json(data, status, request_id):
    # default=str: los Timestamp de Firestore no son JSON; se mandan como texto.
    body = json.dumps(data, ensure_ascii=False, default=str)
    return https_fn.Response(
        body,
        status=status,
        content_type="application/json; charset=utf-8",
        headers={"X-Request-Id": request_id},
    )
