# IA.md · Red, concurrencia e isolates

> **Rama:** `lab/red-concurrence`

| | |
|---|---|
| **Herramienta** | Claude Opus 5.5 (Anthropic), con acceso a mi equipo |
| **Nivel de uso** | Asistencia con registro |

---

## Qué hizo la IA

- Desarrollo del código de:
    - `services/red/trace_log`
    - `services/red/experiments`
    - `services/red/priority_queue`
- Ayuda en líneas concretas y comentarios en el resto de archivos.
- Realización de commits del resto de archivos.
- Redacción de `docs/red` y de la documentación.

## Qué hice yo

- Decidí el enfoque y corregí las decisiones de diseño.
- Auditoría del código y pruebas en Android.
- Escribí el código del resto de archivos.
- Revisé que el contenido se ciñe a lo pedido en la actividad.
- Corregí los apartados **B1** y **B3**:
    - **B1:** faltaban trazas al cerrar la pantalla durante el proceso.
    - **B3:** las trazas no se regeneraban.

---

## Registro de uso

| Uso | Qué devolvió | ¿A la primera? | Qué cambié y por qué |
|---|---|:---:|---|
| **Enfoque y diseño** | Propuestas de diseño para los bloques; varios prompts e ideas descartadas | ❌ | Decidí yo el enfoque y corregí sus decisiones de diseño |
| **Sistema de trazas** | Código de `services/red/trace_log` | ❌ | Faltaban trazas al cerrar la pantalla durante el proceso. Lo detecté en la auditoría y en las pruebas en Android, y corregí **B1** |
| **Experimentos** | Código de `services/red/experiments` | ❌ | Las trazas de **B3** no se regeneraban. Lo detecté en la revisión y corregí **B3** regenerándolas |
| **Cola con prioridad** | Código de `services/red/priority_queue` | ✅ | Auditoría del código y pruebas en Android |
| **Resto del código** | Ayuda en líneas concretas y comentarios | — | Escribí yo el código del resto de archivos |
| **Commits** | Commits del resto de archivos | ✅ | Revisé los cambios incluidos |
| **Documentación** | `docs/red` y documentación; varias pruebas y resultados | ❌ | Revisé que el contenido se ciñe a lo pedido en la actividad |