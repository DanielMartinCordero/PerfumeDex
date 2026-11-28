import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../models/catalog_entry.dart';
import '../../services/red/catalog_decoder.dart';
import '../../services/red/catalogo_http_client.dart';
import '../../services/red/killable_decoder.dart';
import '../../services/red/trace_log.dart';

/// Pestaña "Isolates": esperar la red vs calcular.
///
/// Compara dos cosas que parecen iguales y no lo son:
/// - ESPERAR la red con await: el hilo principal queda libre mientras tanto.
/// - CALCULAR (jsonDecode de una respuesta grande): eso sí ocupa el hilo, y si
///   se hace en el principal la interfaz se congela.
///
/// La animación de arriba sirve de chivato: si se para o da tirones, el hilo
/// principal estaba ocupado.
class DecodeTab extends StatefulWidget {
  const DecodeTab({super.key});

  @override
  State<DecodeTab> createState() => _DecodeTabState();
}

/// Cómo se decodifica la respuesta en cada medición.
enum _Mode {
  mainThread('Hilo principal'),
  isolateRun('Isolate.run'),
  killable('Isolate cancelable');

  const _Mode(this.label);
  final String label;
}

/// Resultado de una medición, para la lista de la pantalla.
class _Measurement {
  final _Mode mode;
  final int copies;
  final int networkMs;
  final int decodeMs;
  final int kb;
  final int perfumes;
  final int slowFrames;
  final double worstFrameMs;
  final int maxGapMs;
  final bool cancelled;

  const _Measurement({
    required this.mode,
    required this.copies,
    required this.networkMs,
    required this.decodeMs,
    required this.kb,
    required this.perfumes,
    required this.slowFrames,
    required this.worstFrameMs,
    required this.maxGapMs,
    this.cancelled = false,
  });

  String get summary => cancelled
      ? '${mode.label} ×$copies: cancelado tras $networkMs ms de red'
      : '${mode.label} ×$copies: red $networkMs ms, decodificación $decodeMs ms, '
          '$kb KB, $perfumes perfumes, $slowFrames fotogramas lentos '
          '(peor ${worstFrameMs.toStringAsFixed(1)} ms), '
          'hueco máx. $maxGapMs ms';

  /// Fila de la tabla del resumen de "Ejecutar todo".
  String get tableRow => '| ${mode.label.padRight(18)} | ${'$copies'.padLeft(6)} '
      '| ${'$kb'.padLeft(6)} | ${'$networkMs'.padLeft(7)} | ${'$decodeMs'.padLeft(10)} '
      '| ${'$slowFrames'.padLeft(6)} | ${worstFrameMs.toStringAsFixed(1).padLeft(9)} '
      '| ${'$maxGapMs'.padLeft(8)} |';
}

class _DecodeTabState extends State<DecodeTab>
    with TickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  // A 60 Hz cada fotograma tiene 16,7 ms. Si tarda más, se nota un tirón.
  static const double _frameBudgetMs = 1000 / 60;
  static const List<int> _copyOptions = [1, 5, 10, 20];

  final TraceLog _trace = TraceLog.instance;
  final CatalogoHttpClient _client = CatalogoHttpClient();

  late final AnimationController _spin;
  late final AnimationController _bar;

  int _copies = 1;
  _Mode? _running;
  bool _runningAll = false;
  KillableDecoder? _killable;
  final List<_Measurement> _results = [];

  // Recuento de fotogramas mientras se decodifica (ver _onTimings).
  bool _countingFrames = false;
  int _slowFrames = 0;
  double _worstFrameMs = 0;

  // Hueco más largo entre dos pasos de la animación. Es otra forma de ver el
  // congelamiento: si el hilo se bloquea 400 ms, la animación no avanza en
  // 400 ms.
  final Stopwatch _gapClock = Stopwatch();
  int _lastTickMs = 0;
  int _maxGapMs = 0;

  // Las pestañas que no se ven se destruyen; esto la mantiene viva para no
  // perder los resultados (ni matar una medición) al cambiar de pestaña.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(vsync: this, duration: const Duration(seconds: 1))
      ..addListener(_onAnimationTick)
      ..repeat();
    _bar = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))
      ..repeat(reverse: true);
    _gapClock.start();

    // El motor nos manda, cada poco, los tiempos de los últimos fotogramas.
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    // Si el usuario se va con el isolate trabajando, lo matamos: si no,
    // seguiría gastando CPU y memoria para nada. dispose() no puede esperar
    // (no es async), así que el recuento final de puertos se apunta cuando
    // cancel() termina, es decir, después de que llegue onExit.
    final Future<void> cancelled = _killable?.cancel() ?? Future<void>.value();
    unawaited(cancelled.then((_) => _trace.log(
        'lab', 'pantalla cerrada, puertos abiertos: ${KillableDecoder.openPorts}')));
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _spin.dispose();
    _bar.dispose();
    super.dispose();
  }

  void _onAnimationTick() {
    final int now = _gapClock.elapsedMilliseconds;
    if (_countingFrames) {
      final int gap = now - _lastTickMs;
      if (gap > _maxGapMs) _maxGapMs = gap;
    }
    _lastTickMs = now;
  }

  // Los tiempos llegan en lotes y con algo de retraso, por eso seguimos
  // contando un momento después de acabar (ver _stopCounting).
  void _onTimings(List<FrameTiming> timings) {
    if (!_countingFrames) return;
    for (final FrameTiming t in timings) {
      // totalSpan: desde la señal de pantalla (vsync) hasta acabar de pintar.
      final double ms = t.totalSpan.inMicroseconds / 1000;
      if (ms > _frameBudgetMs) _slowFrames++;
      if (ms > _worstFrameMs) _worstFrameMs = ms;
    }
  }

  void _startCounting() {
    _slowFrames = 0;
    _worstFrameMs = 0;
    _maxGapMs = 0;
    _lastTickMs = _gapClock.elapsedMilliseconds;
    _countingFrames = true;
  }

  Future<void> _stopCounting() async {
    // Damos tiempo a que llegue el lote con el fotograma atascado.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _countingFrames = false;
  }

  /// Una medición: descarga /catalogo con [copies] copias y la decodifica
  /// según [mode]. Devuelve null si falla.
  Future<_Measurement?> _measure(_Mode mode, int copies) async {
    final String id = _trace.newId();
    setState(() => _running = mode);

    try {
      // 1. RED. Con await el hilo principal no se bloquea: la animación debe
      //    seguir fluida durante esta parte.
      final Stopwatch netWatch = Stopwatch()..start();
      final String body = await _client.getRaw(
        '/catalogo',
        query: {'copias': '$copies'},
        id: id,
      );
      final int networkMs = netWatch.elapsedMilliseconds;
      final int kb = (utf8.encode(body).length / 1024).round();
      // Si el usuario salió del laboratorio mientras se descargaba, la
      // respuesta llega igual (salir no corta la petición HTTP), pero ya no
      // hay pantalla que la use: NO lanzamos el isolate. Si lo lanzáramos,
      // quedaría un isolate huérfano que nadie podría cancelar.
      if (!mounted) {
        _trace.log(id, 'respuesta descartada: pantalla cerrada, no se lanza el isolate');
        return null;
      }

      // 2. DECODIFICACIÓN. Aquí está la diferencia entre los tres botones.
      _trace.log(id, 'decodificando (${mode.label})');
      _startCounting();
      final Stopwatch decodeWatch = Stopwatch()..start();
      List<CatalogEntry>? entries;
      switch (mode) {
        case _Mode.mainThread:
          // Síncrono: hasta que acabe, Flutter no puede pintar nada.
          entries = decodeCatalog(body);
        case _Mode.isolateRun:
          entries = await decodeCatalogInIsolate(body);
        case _Mode.killable:
          final decoder = KillableDecoder(id: id);
          // setState para que aparezca el botón "Cancelar".
          setState(() => _killable = decoder);
          try {
            entries = await decoder.decode(body);
          } on DecodeCancelled {
            entries = null;
          } finally {
            if (mounted) setState(() => _killable = null);
          }
      }
      final int decodeMs = decodeWatch.elapsedMilliseconds;
      await _stopCounting();
      if (!mounted) return null;

      final result = _Measurement(
        mode: mode,
        copies: copies,
        networkMs: networkMs,
        decodeMs: decodeMs,
        kb: kb,
        perfumes: entries?.length ?? 0,
        slowFrames: _slowFrames,
        worstFrameMs: _worstFrameMs,
        maxGapMs: _maxGapMs,
        cancelled: entries == null,
      );
      _trace.log(id, 'resultado: ${result.summary}');
      setState(() => _results.insert(0, result));
      return result;
    } catch (e) {
      _countingFrames = false;
      _trace.log(id, 'error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Falló la medición: $e'), backgroundColor: Colors.red),
        );
      }
      return null;
    } finally {
      if (mounted) setState(() => _running = null);
    }
  }

  /// Los 3 modos × copias 1, 5, 10, 20, uno detrás de otro, y una tabla con
  /// todo al final de la traza. Para medir con un solo botón.
  Future<void> _runAll() async {
    setState(() => _runningAll = true);
    final List<_Measurement> done = [];
    for (final int copies in _copyOptions) {
      for (final _Mode mode in _Mode.values) {
        if (!mounted) return;
        if (kIsWeb && mode != _Mode.mainThread) continue;
        final _Measurement? m = await _measure(mode, copies);
        if (m != null) done.add(m);
      }
    }
    if (!mounted) return;
    _trace.log('lab', 'resumen de ${done.length} mediciones:');
    _trace.log('lab', '| modo               | copias |     KB | red ms | decodif ms '
        '| lentos | peor (ms) | hueco ms |');
    for (final m in done) {
      _trace.log('lab', m.tableRow);
    }
    setState(() => _runningAll = false);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // necesario con AutomaticKeepAliveClientMixin
    final bool busy = _running != null || _runningAll;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildFreezeDetector(context),
        const SizedBox(height: 16),

        const Text('Copias del catálogo en la respuesta'),
        const SizedBox(height: 8),
        SegmentedButton<int>(
          segments: [
            for (final n in _copyOptions) ButtonSegment(value: n, label: Text('×$n')),
          ],
          selected: {_copies},
          onSelectionChanged: busy ? null : (s) => setState(() => _copies = s.first),
        ),
        const SizedBox(height: 16),

        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final mode in _Mode.values)
              FilledButton.tonal(
                // En web no hay isolates: solo vale el hilo principal.
                onPressed: busy || (kIsWeb && mode != _Mode.mainThread)
                    ? null
                    : () => _measure(mode, _copies),
                child: _running == mode && !_runningAll
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(mode.label),
              ),
            if (_killable != null)
              OutlinedButton.icon(
                onPressed: () => _killable?.cancel(),
                icon: const Icon(Icons.stop),
                label: const Text('Cancelar'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: busy ? null : _runAll,
          icon: _runningAll
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.playlist_play),
          label: const Text('Ejecutar todo (3 modos × 1, 5, 10, 20)'),
        ),
        const SizedBox(height: 16),

        for (final r in _results)
          Card(
            child: ListTile(
              dense: true,
              title: Text('${r.mode.label} ×${r.copies}'),
              subtitle: Text(r.cancelled
                  ? 'Cancelado'
                  : 'Red ${r.networkMs} ms · Decodificación ${r.decodeMs} ms\n'
                      '${r.kb} KB · ${r.perfumes} perfumes\n'
                      'Fotogramas lentos: ${r.slowFrames} '
                      '(peor ${r.worstFrameMs.toStringAsFixed(1)} ms) · '
                      'hueco máx. ${r.maxGapMs} ms'),
            ),
          ),
      ],
    );
  }

  // Icono que gira y barra que va y viene, siempre en marcha.
  Widget _buildFreezeDetector(BuildContext context) {
    final Color color = Theme.of(context).colorScheme.primary;
    return Row(
      children: [
        RotationTransition(
          turns: _spin,
          child: Icon(Icons.autorenew, size: 40, color: color),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: SizedBox(
            height: 12,
            child: AnimatedBuilder(
              animation: _bar,
              builder: (context, child) => Align(
                // De -1 (izquierda) a 1 (derecha) y vuelta.
                alignment: Alignment(_bar.value * 2 - 1, 0),
                child: child,
              ),
              child: Container(
                width: 48,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
