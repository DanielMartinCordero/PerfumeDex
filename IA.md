# IA.md · Red, concurrencia e isolates (rama `lab/red-concurrence`)

**Herramienta:** Claude Opus 5.5 (Anthropic), con acceso a mi equipo. **Nivel:** asistencia con registro.

**Qué hizo la IA:** Desarrollo del código en services/red/trace_log, services/red/experiments, services/red/priority_queue, ayuda en líneas, comentarios y realización de commits en elresto, docs/red y documentación.


**Qué hice yo:** decidí el enfoque, corregí decisiones de diseño, realicé una auditoría del código y pruebas en android, escritura de código en el resto de archivos y revisar que el contenido se ciñe a los demandados en la actividad, 
corrigiendo los apartados B1 y B3 por falta de trazas al cerrar la pantalla durante el proceso y por no regenerarla. 

| Uso | Qué devolvió / ¿a la primera?                                                                    | Qué cambié y por qué |
|---|--------------------------------------------------------------------------------------------------|---|---|
| Enfoque y diseño | Propuestas de diseño para los bloques No, varios prompts e ideas descartadas.                    | Decidí yo el enfoque y corregí sus decisiones de diseño |
| Sistema de trazas | Código de `services/red/trace_log`. No: faltaban trazas al cerrar la pantalla durante el proceso | Lo detecté en la auditoría y las pruebas en Android y corregí B1 | 
| Experimentos | Código de `services/red/experiments`. No: las trazas de B3 no se regeneraban                     | Lo detecté en la revisión y corregí B3 regenerándolas | 
| Cola con prioridad | Código de `services/red/priority_queue`. Si.                                                     | Auditoría del código y pruebas en Android | 
| Resto del código | Ayuda en líneas concretas y comentarios                                                          | Escribí yo el código del resto de archivos | 
| Commits | Commits del resto de archivos. Si                                                       | Revisé los cambios incluidos |
| Documentación | `docs/red` y documentación. No, varias pruebas y resultados.                                                   | Revisé que el contenido se ciñe a lo pedido en la actividad |
