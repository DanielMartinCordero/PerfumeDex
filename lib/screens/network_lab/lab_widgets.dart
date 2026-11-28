import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/red/experiments.dart';
import '../../services/red/trace_log.dart';

/// Panel con la traza de red, que se repinta solo con cada línea nueva.
class TracePanel extends StatelessWidget {
  const TracePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final TraceLog trace = TraceLog.instance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              const Expanded(child: Text('Traza')),
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: trace.dump()));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Traza copiada al portapapeles')),
                  );
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copiar traza'),
              ),
              TextButton(onPressed: trace.clear, child: const Text('Limpiar')),
            ],
          ),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            // TraceLog es Dart puro y avisa por un Stream: StreamBuilder
            // repinta solo este panel cada vez que llega algo.
            child: StreamBuilder<void>(
              stream: trace.changes,
              builder: (context, _) {
                final List<String> lines = trace.lines;
                return ListView.builder(
                  // reverse: la lista empieza por abajo, así la línea más
                  // nueva siempre se ve sin tener que bajar.
                  reverse: true,
                  itemCount: lines.length,
                  itemBuilder: (context, i) => Text(
                    lines[lines.length - 1 - i],
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Tarjeta con el resumen de un experimento (texto de ancho fijo para que
/// las tablas se lean bien).
class ReportCard extends StatelessWidget {
  final ExperimentReport report;
  const ReportCard(this.report, {super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(report.title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(
                report.summary,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lanza un experimento desde un botón: evita lanzar dos a la vez, enseña
/// el progreso y los errores, y guarda el informe para pintarlo.
mixin ExperimentRunner<T extends StatefulWidget> on State<T> {
  bool running = false;
  String? progressText;
  final List<ExperimentReport> reports = [];

  Future<void> runExperiment(Future<ExperimentReport> Function() experiment) async {
    if (running) return;
    setState(() {
      running = true;
      progressText = 'En marcha...';
    });
    try {
      final ExperimentReport report = await experiment();
      if (!mounted) return;
      setState(() => reports.insert(0, report));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Falló el experimento: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) {
        setState(() {
          running = false;
          progressText = null;
        });
      }
    }
  }

  void showProgress(String text) {
    if (mounted) setState(() => progressText = text);
  }

  /// Fila con la rueda de progreso y el texto, solo mientras va.
  Widget progressRow() {
    if (!running) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(progressText ?? '')),
        ],
      ),
    );
  }
}
