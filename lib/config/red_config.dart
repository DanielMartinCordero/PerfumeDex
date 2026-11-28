/// Dirección de la Cloud Function `catalogoHttp` (functions/catalogo_http.py).
///
/// Es la URL que pone Firebase a las funciones HTTP de la región de Madrid.
/// HAY QUE CONFIRMARLA tras desplegar: `firebase deploy --only
/// functions:catalogoHttp` imprime la URL real al terminar.
const String catalogoHttpBaseUrl =
    'https://europe-southwest1-parfumdex.cloudfunctions.net/catalogoHttp';
