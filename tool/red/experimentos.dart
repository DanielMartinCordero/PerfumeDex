// Experimentos de red desde la consola, contra la función catalogoHttp
// desplegada. Usa las mismas clases que la app (lib/services/red/), que son
// Dart puro, y guarda los resultados en docs/red/.
//
// Uso (desde la raíz del proyecto):
//   dart run tool/red/experimentos.dart todo
//   dart run tool/red/experimentos.dart b2 --k=1,4,8,16
//   dart run tool/red/experimentos.dart b3
//   dart run tool/red/experimentos.dart b4 --k=1 --max-espera-fondo=1500 --sin-aging
//
// Opciones:
//   --k=N[,N...]           b2: valores de K a medir (por defecto 1,4,8,16)
//                          b4: huecos de la cola (por defecto 1)
//   --max-espera-fondo=MS  b4: espera máxima del fondo antes del aging (1500)
//   --sin-aging            b4: la prueba de prioridad sin aging (la de
//                          inanición siempre se hace con y sin aging)

import 'dart:io';

import 'package:perfume_dex/services/red/experiments.dart';
import 'package:perfume_dex/services/red/perfume_repository.dart';
import 'package:perfume_dex/services/red/trace_log.dart';

Future<void> main(List<String> args) async {
  final String what = args.firstWhere((a) => !a.startsWith('--'), orElse: () => 'todo');
  final Map<String, String> opts = {
    for (final a in args.where((a) => a.startsWith('--')))
      a.substring(2).split('=').first: a.contains('=') ? a.substring(a.indexOf('=') + 1) : 'true',
  };
  if (!const {'b2', 'b3', 'b4', 'todo'}.contains(what)) {
    stderr.writeln('Uso: dart run tool/red/experimentos.dart [b2|b3|b4|todo] '
        '[--k=..] [--max-espera-fondo=MS] [--sin-aging]');
    exitCode = 64;
    return;
  }

  final List<int> ks = (opts['k'] ?? '').isEmpty
      ? const [1, 4, 8, 16]
      : opts['k']!.split(',').map(int.parse).toList();
  final Duration maxEspera = Duration(milliseconds: int.parse(opts['max-espera-fondo'] ?? '1500'));
  final bool agingFor41 = !opts.containsKey('sin-aging');

  // Sin eco: la traza va a los ficheros, y por pantalla solo el progreso.
  TraceLog.instance.echo = null;
  final Directory out = Directory('docs/red')..createSync(recursive: true);

  Future<void> save(String file, ExperimentReport report) async {
    await File('${out.path}/$file').writeAsString(report.toText());
    stdout
      ..writeln('\n== ${report.title} -> docs/red/$file')
      ..writeln(report.summary);
  }

  void progress(String msg) => stdout.writeln('   $msg');

  if (what == 'b2' || what == 'todo') {
    await save('b2_pool_k.txt', await runPoolK(ks: ks, progress: progress));
    await save('b2_reintentos.txt', await runRetries());
  }
  if (what == 'b3' || what == 'todo') {
    await save('b3_duplicados_antes.txt',
        await runDuplicates(DedupMode.sinProteccion, progress: progress));
    await save('b3_duplicados_despues.txt',
        await runDuplicates(DedupMode.conProteccion, progress: progress));
  }
  if (what == 'b4' || what == 'todo') {
    final int slots = what == 'b4' && opts['k'] != null ? ks.first : 1;
    await save('b4_prioridad.txt',
        await runPriority(slots: slots, maxEsperaFondo: maxEspera, aging: agingFor41));
    await save('b4_aging_off.txt',
        await runAging(aging: false, slots: slots, maxEsperaFondo: maxEspera));
    await save('b4_aging_on.txt',
        await runAging(aging: true, slots: slots, maxEsperaFondo: maxEspera));
  }

  // El http.Client compartido mantiene conexiones abiertas (keep-alive); sin
  // esto el script se quedaría esperando a que se cierren solas.
  exit(0);
}
