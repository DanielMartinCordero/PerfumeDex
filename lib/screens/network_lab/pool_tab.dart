import 'package:flutter/material.dart';

import '../../services/red/experiments.dart';
import 'lab_widgets.dart';

/// Pestaña "Pool": muchas peticiones con como mucho K a la vez, y reintentos
/// con espera creciente cuando algo falla.
class PoolTab extends StatefulWidget {
  const PoolTab({super.key});

  @override
  State<PoolTab> createState() => _PoolTabState();
}

class _PoolTabState extends State<PoolTab>
    with AutomaticKeepAliveClientMixin, ExperimentRunner {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          '48 perfumes; el servidor tarda 300 ms en cada uno. Se mide el total '
          'con K = 1, 4, 8 y 16 peticiones a la vez (3 veces cada K). Tarda '
          'cerca de un minuto: la mayor parte es K=1.',
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: running ? null : () => runExperiment(() => runPoolK(progress: showProgress)),
          icon: const Icon(Icons.speed),
          label: const Text('Medir K = 1, 4, 8, 16'),
        ),
        const SizedBox(height: 16),
        const Text(
          '12 peticiones con K=4. Las de índice 0, 4 y 8 fallan (503) dos veces '
          'a propósito y se reintentan esperando 200 ms y luego 400 ms.',
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: running ? null : () => runExperiment(runRetries),
          icon: const Icon(Icons.replay),
          label: const Text('Provocar fallos y reintentar'),
        ),
        progressRow(),
        for (final report in reports) ReportCard(report),
      ],
    );
  }
}
