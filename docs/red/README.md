# Laboratorio de red y concurrencia

Experimentos sobre cómo se comporta la app cuando habla con un servidor por
HTTP: esperar sin bloquear, limitar cuántas peticiones van a la vez,
reintentar lo que falla, no pedir dos veces lo mismo y dar prioridad a lo que
mira el usuario sin olvidar el trabajo de fondo.

Todo va contra una Cloud Function aparte, `catalogoHttp`
(`functions/catalogo_http.py`), que no toca nada de producción.

## Piezas

| Fichero | Qué hace |
|---|---|
| `functions/catalogo_http.py` | Servidor: `/catalogo?copias=N`, `/perfume/<id>?retraso=ms&fallos=N`, `/contador`, `/contador/reset` |
| `lib/services/red/trace_log.dart` | Traza con hora, ms, id de petición y etiqueta `[prioridad/estado]` |
| `lib/services/red/catalogo_http_client.dart` | Cliente HTTP (un único `http.Client` compartido, keep-alive) |
| `lib/services/red/catalog_decoder.dart` | `jsonDecode` del catálogo, en el hilo principal o con `Isolate.run` |
| `lib/services/red/killable_decoder.dart` | Isolate que se puede matar a mitad, sin dejar puertos abiertos |
| `lib/services/red/request_pool.dart` | Pool de K trabajadores con estados y reintentos |
| `lib/services/red/retry_policy.dart` | Espera creciente 200/400/800 ms y qué errores se reintentan |
| `lib/services/red/perfume_repository.dart` | Repositorio compartido con y sin protección contra duplicados |
| `lib/services/red/priority_queue.dart` | Cola con prioridad usuario/fondo y aging |
| `lib/services/red/experiments.dart` | Los experimentos (los usan el script y la app) |
| `tool/red/experimentos.dart` | Script de consola que guarda las trazas aquí |
| `lib/screens/network_lab_screen.dart` | Pantalla "Laboratorio de red" (perfil → solo en debug/profile) |
| `test/red/red_core_test.dart` | Tests sin red (servidor falso con `MockClient`) |

Todo lo de `lib/services/red/` salvo los decodificadores es **Dart puro**
(sin Flutter): por eso el mismo código corre en el móvil y en la consola.

## Cómo ejecutarlo

```powershell
# Desplegar solo esta función (una vez)
firebase deploy --only functions:catalogoHttp

# Experimentos de consola (escriben los .txt de esta carpeta)
dart run tool/red/experimentos.dart todo
dart run tool/red/experimentos.dart b2 --k=1,4,8,16
dart run tool/red/experimentos.dart b3
dart run tool/red/experimentos.dart b4 --k=1 --max-espera-fondo=1500
dart run tool/red/experimentos.dart b4 --sin-aging

# Tests sin red
flutter test test/red

# En el móvil: medir de verdad en modo profile (en debug el JIT infla jsonDecode)
flutter run --profile
```

En la app: Perfil → **Laboratorio de red**. Pestañas Isolates, Pool,
Duplicados, Prioridad y Traza. En Isolates, **Ejecutar todo** recorre los
3 modos × 1, 5, 10 y 20 copias y deja una tabla al final de la traza
(botón **Copiar traza**).

Cuando ya no haga falta: `firebase functions:delete catalogoHttp`.

## 1. Esperar no es calcular (isolates)

- La red se espera con `await`: mientras llega la respuesta, el hilo
  principal está libre y la animación sigue fluida.
- `jsonDecode` de una respuesta grande es CÁLCULO: ocupa el hilo. En el hilo
  principal la animación se para (fotogramas de más de 16,7 ms y un "hueco"
  grande entre pasos de la animación). Con `Isolate.run` va en otro hilo y la
  animación no se entera.
- Coste del isolate: el texto se copia al isolate y la lista vuelve copiada.
  Con respuestas pequeñas puede no compensar.
- `KillableDecoder` usa `Isolate.spawn` con tres `ReceivePort` (resultado,
  `onExit`, `onError`) y un contador `openPorts`. Al terminar, cancelar o
  fallar se cierran los tres; la traza termina con `puertos abiertos: 0`.

Resultados: los da el móvil (pestaña Isolates → Ejecutar todo → Copiar
traza). _Pendiente de medir en el dispositivo._

## 2. Pool limitado a K y reintentos

**Pool.** Cola FIFO y K "trabajadores": cada uno es un bucle
`while (cola no vacía) { saca; await ejecuta; }`. No son hilos: todos van en
el mismo isolate y se turnan cada vez que uno hace `await`. Estados de cada
tarea: `enCola → enCurso → terminada` (o `fallida`), y `esperandoReintento`
entre intentos. Cada cambio queda en la traza.

**La curva de K.** Con n peticiones que tardan r en el servidor, lo ideal es
`total ≈ ⌈n/K⌉ · r`: con K=1 van de una en una (48 × 300 ms ≈ 14,4 s más la
latencia de cada una), y cada vez que se dobla K el total se divide más o
menos entre dos. Deja de mejorar cuando aparece otro límite:

- la función atiende **16 peticiones a la vez** (`concurrency=16` y una sola
  copia, `max_instances=1`): con K>16 las de más esperan en el servidor;
- la latencia fija de cada petición (ida y vuelta, TLS) no se reduce con K;
- el ancho de banda y las conexiones del móvil.

Con K=16 y 48 peticiones son 3 "rondas" de 300 ms: el mínimo teórico es
~900 ms más la latencia.

**Reintentos.** Solo errores temporales: 503, 429, timeout o sin conexión
(el paquete `http` envuelve el `SocketException` en un `ClientException`).
Un 404 no se reintenta: repetirlo daría lo mismo. Espera creciente: 200 ms,
400 ms, 800 ms, máximo 3 reintentos. Cada intento manda `X-Intento`; con
`fallos=2` la función responde 503 a los intentos 1 y 2 y 200 al 3.
El trabajador que espera un reintento no coge otra tarea: el reintento
también cuenta dentro del límite K.

Ojo con el timeout: solo deja de **esperar** en el móvil. La petición ya
salió y el servidor la sigue atendiendo: reintentar tras un timeout puede
duplicar trabajo en el servidor.

Resultados: _pendientes de ejecutar contra la función desplegada_
(`b2_pool_k.txt`, `b2_reintentos.txt`).

## 3. Peticiones duplicadas

La ficha del catálogo y el armario piden a la vez el mismo perfume al mismo
repositorio. Sin protección salen dos peticiones idénticas.

**Protección:** un mapa compartido de peticiones **en curso**
(`Map<String, Future<...>>`). Si ya hay una para ese id, la segunda pantalla
recibe el mismo `Future`. Al terminar (bien o mal) se quita del mapa. **No es
una caché**: si lo fuera, el "después" daría 0 duplicados por la caché y no
por la protección.

**¿Por qué no hace falta un cerrojo en Dart?** Un isolate es un solo hilo con
un bucle de eventos: el código entre dos `await` se ejecuta seguido. Entre
mirar el mapa y guardar en él no hay `await`, así que nadie se cuela. En el
servidor Python sí hay `threading.Lock`, porque allí cada petición va en un
hilo de verdad.

Medición: `POST /contador/reset`, 100 ejecuciones con 100 perfumes distintos
(las dos cargas con `Future.wait`, `retraso=100`), `GET /contador` y
duplicadas = Σ(n−1). También se cuentan en el móvil (peticiones HTTP
enviadas − perfumes pedidos).

Resultados: _pendientes_ (`b3_duplicados_antes.txt`, `b3_duplicados_despues.txt`).

## 4. Cola con prioridad y anti-inanición

Cola con K huecos (1 por defecto) y dos prioridades. **Regla:** al quedar un
hueco libre sale la petición de usuario más antigua; las de fondo solo si no
hay de usuario. Lo que ya está en curso no se interrumpe.

**Inanición:** si el usuario no para, el fondo no sale nunca.

**Aging:** si el fondo lleva más de `maxEsperaFondo` (1500 ms) sin conseguir
hueco, la siguiente de fondo pasa delante. La espera se cuenta desde que llegó
la tarea de fondo más antigua **o desde la última vez que una de fondo tuvo
hueco** (lo más reciente). Así el fondo sale como poco una vez cada
`maxEsperaFondo`, y no todas seguidas: si se contara solo desde la llegada,
todas las de fondo envejecidas saldrían de golpe y el usuario quedaría detrás
de todas.

**¿Por qué no un heap?** Un heap ordena por una prioridad fija. Aquí la
prioridad efectiva del fondo sube con el tiempo, así que habría que
reordenarlo cada vez. Con pocas pendientes es más simple recorrer la lista.

**Peor caso de la regla** (lo que más puede esperar una petición de usuario):

- Sin aging: llega justo cuando los K huecos acaban de coger tareas de fondo
  largas. Como no se interrumpen, espera hasta que termine la más corta de
  ellas: hasta `r_fondo` (la duración de una de fondo).
- Con aging, además, puede tocarle ceder el hueco a una de fondo envejecida.
  Como el aging deja salir como mucho una de fondo cada `maxEsperaFondo`, la
  espera extra está acotada: en el peor caso ≈ `r_fondo` (la que estaba en
  curso) + `r_fondo` (la envejecida que pasa delante) con K=1, y en general
  depende de K, de lo que tarda cada tarea de fondo y de cuántas de fondo
  hayan envejecido a la vez.
- El fondo, con aging, espera como mucho ≈ `maxEsperaFondo` + lo que tarde la
  tarea en curso.

Resultados: _pendientes_ (`b4_prioridad.txt`, `b4_aging_off.txt`,
`b4_aging_on.txt`).
