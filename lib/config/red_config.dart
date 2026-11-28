/// Dirección de la Cloud Function `catalogoHttp` (functions/catalogo_http.py).
///
/// Es la URL que pone Firebase a las funciones HTTP de la región de Madrid.
/// HAY QUE CONFIRMARLA tras desplegar: `firebase deploy --only
/// functions:catalogoHttp` imprime la URL real al terminar.
const String catalogoHttpBaseUrl =
    'https://europe-southwest1-parfumdex.cloudfunctions.net/catalogoHttp';

/// Peticiones de perfumes que la app manda a la vez como mucho (los "huecos"
/// de la cola con prioridad, que hacen de pool). Con 4, el armario (como
/// mucho 5 frascos en el plan gratis) carga 4 a la vez y deja el resto en
/// cola, y una ficha que se abra mientras tanto pasa delante.
const int appRequestSlots = 4;

/// Tiempo máximo que las cargas de fondo (el armario) ceden su turno a las
/// del usuario antes de que el aging les dé un hueco.
const int appMaxEsperaFondoMs = 1500;

/// Espera artificial que la app pide al servidor en cada perfume. En 0 la
/// app va normal. Para VER en las trazas la cola, la prioridad y la
/// protección contra duplicados en el móvil, ponlo a 1500, por ejemplo: así
/// las peticiones duran lo bastante como para coincidir.
const int appDemoRetrasoMs = 0;
