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
| `lib/services/red/perfume_repository.dart` | Repositorio compartido con y sin protección contra duplicados; en la app, con cola con prioridad |
| `lib/services/perfume_loader.dart` | Puente entre el repositorio y las pantallas reales (ficha y armario) |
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

## Dónde se usa en la app

Además del laboratorio (que sirve para medir en condiciones controladas), las
mismas clases trabajan en las pantallas de verdad:

| Pantalla | Qué hace | Clase | Parte |
|---|---|---|---|
| Explorar (catálogo) | Descarga el índice por HTTP con `await` y lo decodifica en un isolate | `CatalogSearchService._download` (`lib/services/catalog_search_service.dart:41`) | 1 |
| Ficha del perfume | Pide el perfume con prioridad de **usuario** | `PerfumeLoader.forDetail` (`lib/screens/perfume_detail_screen.dart:41`) | 3 y 4 |
| Armario (cara de atrás de cada tarjeta) | Pide el perfume de cada frasco con prioridad de **fondo** | `PerfumeLoader.forVault` (`lib/widgets/vault_card/vault_card_back.dart:34`) | 2, 3 y 4 |

Las dos últimas pasan por **el mismo** `PerfumeRepository.instance`
(`lib/services/red/perfume_repository.dart:44`), que lleva:

- **Protección contra duplicados** (parte 3): si la ficha y el armario piden
  el mismo perfume a la vez, sale una sola petición. En la traza:
  `ficha reutiliza la petición en curso #rNNN`.
- **Una cola con prioridad compartida** (parte 4) de 4 huecos
  (`appRequestSlots` en `lib/config/red_config.dart`): la ficha pasa delante
  de las cargas del armario y el aging (1,5 s) evita que el armario se quede
  parado. Si la ficha pide algo que el armario ya tenía en cola, esa petición
  sube a prioridad de usuario (`promote`, línea 104).
- **Los 4 huecos hacen de pool** (parte 2): nunca más de 4 peticiones a la
  vez, y cada una se reintenta dentro de su hueco con `withRetry`
  (200/400/800 ms ante 503, 429, timeout o sin red; línea 127). Se usa la cola
  y no el `RequestPool` porque así hay un único sitio que decide cuántas
  peticiones salen y en qué orden: con un pool aparte, el pool y la cola se
  pisarían.

El armario sigue leyendo de Firestore sus propios datos (los frascos del
usuario); solo los datos del perfume pasan por el repositorio.

**Verlo en el móvil:** las líneas `[RED]` salen en la consola de
`flutter run` y en Perfil → Laboratorio de red → Traza. Para que las
peticiones duren lo bastante como para coincidir, pon `appDemoRetrasoMs` a
1500 en `lib/config/red_config.dart` (y vuelve a 0 al acabar).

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

### Resultados (28-nov-2026, móvil Android, `flutter run --profile`)

Pestaña Isolates → Ejecutar todo. 993 perfumes por copia. Traza completa:
`b1_isolates.txt`.

| Modo | Copias | KB | Red (ms) | Decodificación (ms) | Fotogramas lentos | Peor fotograma (ms) | Hueco máx. animación (ms) |
|---|---:|---:|---:|---:|---:|---:|---:|
| Hilo principal     |  1 |  278 | 312 |   65 | 2 |  76,4 |  65 |
| Isolate.run        |  1 |  278 | 113 |  146 | 2 |  56,6 |  14 |
| Isolate cancelable |  1 |  278 |  87 |  117 | 3 |  41,3 |  25 |
| Hilo principal     |  5 | 1397 | 214 |  194 | 1 | 208,0 | 196 |
| Isolate.run        |  5 | 1397 | 206 |  324 | 0 |  14,2 |  16 |
| Isolate cancelable |  5 | 1397 | 229 |  347 | 2 |  38,7 |  42 |
| Hilo principal     | 10 | 2797 | 477 |  396 | 1 | 418,9 | 396 |
| Isolate.run        | 10 | 2797 | 463 |  626 | 1 |  18,7 |  18 |
| Isolate cancelable | 10 | 2797 | 310 |  619 | 3 |  40,5 |  33 |
| Hilo principal     | 20 | 5605 | 765 |  766 | 1 | 809,5 | 767 |
| Isolate.run        | 20 | 5605 | 776 | 1226 | 1 |  45,0 |  19 |
| Isolate cancelable | 20 | 5605 | 668 | 1203 | 2 |  59,0 | 23 |

**Lectura.**

- **Hilo principal: la interfaz se congela todo lo que dura el cálculo.** El
  "hueco" de la animación coincide con la decodificación (65 → 196 → 396 →
  767 ms) y el peor fotograma también (76 → 208 → 419 → 810 ms). Crece en
  línea recta con el tamaño (~0,14 ms por KB). Sale "1 fotograma lento"
  porque es UN fotograma gigante: durante esos 800 ms no se pinta nada. Por
  eso el número de fotogramas lentos, solo, engaña, y hay que mirar el peor
  fotograma o el hueco.
- **Isolate: la animación no se entera.** El hueco máximo se queda en 14-42 ms
  (uno o dos fotogramas normales, de 16,7 ms) sea cual sea el tamaño, incluso
  con 5,6 MB. Los pocos fotogramas lentos que quedan (40-60 ms) son de cuando
  el hilo principal recibe la lista copiada y se repinta la tarjeta nueva, no
  del cálculo.
- **Pero el isolate tarda más en total: ~1,6 veces** (766 → 1226 ms con 20
  copias). Es el coste de arrancar el isolate y de copiar: el texto viaja al
  isolate y los 19 860 objetos vuelven copiados al hilo principal. Mover el trabajo a otro hilo no
  lo hace más rápido; hace que la interfaz no lo pague.
- **Con respuestas pequeñas no compensa tanto**: con 1 copia, el hilo
  principal tarda 65 ms (unos 4 fotogramas perdidos, un tirón pequeño) y el
  isolate 146 ms. Regla práctica: si el cálculo pasa de un fotograma
  (16 ms) mientras hay animación o el usuario toca la pantalla, al isolate.
- **La red, mientras tanto, no congela nunca**: los 765 ms de descarga con 20
  copias son `await`, y la animación siguió fluida durante todos ellos.
- **Keep-alive**: la primera petición (r001) tardó 304 ms y las dos siguientes
  del mismo tamaño 113 y 86 ms. La primera tuvo que abrir la conexión (TCP y
  TLS); las demás reutilizaron la del `http.Client` compartido.
- **El isolate cancelable termina limpio**: en las 4 ejecuciones la traza
  dice `resultado recibido → onExit recibido → puertos abiertos: 0`.
- **Cancelado a mitad** (`b1_cancelacion.txt`, ×20): cancelado 0,6 s después
  de lanzarlo (completo tarda ~1,2 s), el resultado no llega y la traza dice
  `cancelado → kill enviado → onExit recibido (isolate terminado) → puertos
  abiertos: 0`. `cancel()` espera el aviso de `onExit` (máx. 2 s) antes de
  cerrar los puertos: si los cerrara antes, ese aviso no podría llegar y no
  quedaría demostrado que el isolate murió.
- **Saliendo de la pantalla a mitad** (`b1_cierre_pantalla.txt`, ×20): al
  cerrar el laboratorio con el isolate trabajando, `dispose()` lo cancela y la
  traza dice `cancelado → kill enviado → onExit recibido (4 ms después) →
  puertos abiertos: 0 → pantalla cerrada, puertos abiertos: 0`. Si se sale
  antes, durante la descarga, el isolate ni se lanza ("respuesta descartada").

Tamaño de la respuesta de `/catalogo` (993 perfumes en el índice): ~278 KB
con 1 copia y ~5,5 MB con 20 copias.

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

### Resultados (28-nov-2026, consola contra la función desplegada; regenerados tras integrar la cola en la app)

48 peticiones a `/perfume/<id>?retraso=300`, función ya caliente (antes de
medir se piden una vez los 48 perfumes, para que ni el arranque en frío ni la
primera lectura de Firestore entren en la medición). Fichero: `b2_pool_k.txt`.

| K  | rep 1 (ms) | rep 2 (ms) | rep 3 (ms) | mediana (ms) | ideal 48·300/K (ms) | lo que tardó cada petición (mediana) |
|----|-----------:|-----------:|-----------:|-------------:|--------------------:|-------------------------------------:|
| 1  | 15171 | 15190 | 15201 | **15190** | 14400 | 315 ms |
| 4  |  3864 |  3791 |  3806 |  **3806** |  3600 | 315 ms |
| 8  |  2181 |  2124 |  2119 |  **2124** |  1800 | 314 ms |
| 16 |  1861 |  1858 |  1861 |  **1861** |   900 | 607 ms |

**Lectura de la curva.**

- De K=1 a K=8 se cumple la regla: el total baja en proporción a K
  (15,2 s → 3,8 s → 2,1 s; de 1 a 4 entre 4, de 4 a 8 entre 2). Lo que sobra
  respecto al ideal es la latencia de cada petición (~15 ms de ida y vuelta
  sobre los 300 ms del servidor).
- De K=8 a K=16 casi no mejora (2,1 s → 1,9 s). La traza lo explica: con
  K=16 cada petición tarda ~607 ms, el doble de los 300 ms del servidor. Las
  peticiones salen a la vez del móvil, pero **el servidor no las atiende a la
  vez**: la mitad espera a que acabe la otra mitad. Aunque la función está
  configurada con `concurrency=16`, en la práctica atiende unas 8 a la vez
  (lo más probable es que el servidor Python dentro de la función tenga 8
  hilos de trabajo). Ese es el límite que aparece: subir K por encima de lo
  que aguanta el servidor ya no acelera, solo hace cola allí en vez de aquí.

**Reintentos** (`b2_reintentos.txt`): 12 peticiones con K=4; las de índice 0,
4 y 8 llevan `fallos=2`. Las 12 acaban `terminada`; las tres provocadas con 3
intentos. Total 1691 ms. Traza de una de ellas:

```
18:02:26.926  +00000ms  #r1251  [enCola]  encolada
18:02:26.926  +00000ms  #r1251  [enCurso]  trabajador 1, intento 1
18:02:27.145  +00219ms  #r1251  [fallida]  intento 1 falló (HTTP 503)
18:02:27.145  +00219ms  #r1251  [esperandoReintento]  esperando reintento 1 en 200 ms
18:02:27.348  +00422ms  #r1251  [enCurso]  trabajador 1, intento 2
18:02:27.562  +00636ms  #r1251  [fallida]  intento 2 falló (HTTP 503)
18:02:27.562  +00636ms  #r1251  [esperandoReintento]  esperando reintento 2 en 400 ms
18:02:27.979  +01052ms  #r1251  [enCurso]  trabajador 1, intento 3
18:02:28.195  +01269ms  #r1251  [terminada]  tras 3 intento(s)
```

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

### Resultados (28-nov-2026, regenerados con el repositorio actual)

| | Llamadas en el servidor | Duplicadas (servidor, Σ(n−1)) | Peticiones HTTP enviadas (móvil) | Duplicadas (móvil) | Peticiones reutilizadas | Tiempo total |
|---|---:|---:|---:|---:|---:|---:|
| **Antes** (sin protección) | 200 | **100** | 200 | **100** | 0 | 15 659 ms |
| **Después** (con protección) | 100 | **0** | 100 | **0** | 100 | 11 823 ms |

En las 100 ejecuciones sin protección, las dos pantallas lanzaron cada vez su
propia petición: 100 duplicadas, contadas igual en el servidor y en el móvil.
Con la protección, la segunda pantalla reutilizó siempre la petición en curso
de la primera: 0 duplicadas en 100 ejecuciones, y al acabar no quedó ninguna
petición colgada en el mapa (`Peticiones en curso al acabar: 0`).

En `b3_duplicados_despues.txt` cada una de las 100 ejecuciones deja una línea
como esta (la ficha lanza la petición `#r206` y el armario la reutiliza):

```
18:00:18.325  +00000ms  #r206  [compartida]  armario reutiliza la petición en curso #r206 (perfume 485)
``` Además
tarda menos, porque el servidor recibe la mitad de trabajo.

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

### Resultados (28-nov-2026, K=1, regenerados tras integrar la cola en la app)

**El usuario adelanta al fondo** (`b4_prioridad.txt`): 8 de fondo en t=0 y 3
de usuario en t=100 ms (retraso 400 ms). Orden en que empezaron:

```
F#r002 → U#r010 → U#r011 → U#r012 → F#r003 → … → F#r009
```

La primera de fondo ya estaba en curso (no se interrumpe); en cuanto quedó el
hueco libre entraron las tres del usuario, por delante de las 7 de fondo que
esperaban. Espera del usuario: media 721 ms, máxima 1139 ms.

**Inanición y aging** (`b4_aging_off.txt`, `b4_aging_on.txt`): 4 de fondo en
t=0; el usuario encola una cada 150 ms durante 6 s (retraso 300 ms).

| Tarea de fondo | Aging OFF: empezó en | Aging ON: empezó en |
|---|---:|---:|
| 1.ª | 0 ms | 0 ms |
| 2.ª | 12 674 ms | 1 588 ms |
| 3.ª | 12 996 ms | 3 172 ms |
| 4.ª | 13 313 ms | 4 758 ms |
| Espera máxima del fondo | 13 313 ms | 4 758 ms |

Sin aging, el fondo no volvió a salir hasta que el usuario dejó de pedir
(t≈6,1 s) **y** se vació toda la cola del usuario (t≈12,7 s): inanición. Con
aging salió una de fondo cada ~1,6 s (1,5 s de `maxEsperaFondo` más lo que
quedaba de la petición en curso), también mientras el usuario seguía pidiendo.

Nota: en este experimento el usuario pide más rápido de lo que el servidor
responde (una cada 150 ms, y cada una tarda ~320 ms), así que su propia cola
crece sin parar y su espera máxima sube igualmente (6,4 s sin aging, 7,4 s
con aging). Con aging el usuario cedió 3 huecos en total al fondo, ~1 s más
de espera para él, a cambio de que el fondo no se quede parado 13 s.
