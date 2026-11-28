import 'package:flutter/material.dart';

import '../../services/red/experiments.dart';
import 'lab_widgets.dart';

/// Pestaña "Prioridad": cola con huecos limitados donde el usuario adelanta
/// a la sincronización de fondo, y el aging evita que el fondo se quede sin
/// salir nunca.
class PriorityTab extends StatefulWidget {
  const PriorityTab({super.key});

  @override
  State<PriorityTab> createState() => _PriorityTabState();
}

class _PriorityTabState extends State<PriorityTab>
    with AutomaticKeepAliveClientMixin, ExperimentRunner {
  // Parámetros que se pueden cambiar en directo.
  int _slots = 1;
  double _maxWaitMs = 1500;
  bool _aging = true;

  @override
  bool get wantKeepAlive => true;

  Duration get _maxWait => Duration(milliseconds: _maxWaitMs.round());

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Text('Huecos (K): '),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('1')),
                ButtonSegment(value: 2, label: Text('2')),
                ButtonSegment(value: 4, label: Text('4')),
              ],
              selected: {_slots},
              onSelectionChanged: running ? null : (s) => setState(() => _slots = s.first),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Aging (anti-inanición)'),
          value: _aging,
          onChanged: running ? null : (v) => setState(() => _aging = v),
        ),
        Text('Espera máxima del fondo: ${_maxWaitMs.round()} ms'),
        Slider(
          value: _maxWaitMs,
          min: 500,
          max: 5000,
          divisions: 18,
          onChanged: running ? null : (v) => setState(() => _maxWaitMs = v),
        ),
        const SizedBox(height: 8),
        FilledButton.tonal(
          onPressed: running
              ? null
              : () => runExperiment(() => runPriority(
                    slots: _slots,
                    maxEsperaFondo: _maxWait,
                    aging: _aging,
                  )),
          child: const Text('8 de fondo + 3 del usuario'),
        ),
        const SizedBox(height: 8),
        const Text(
          'El usuario pide uno cada 150 ms durante 6 s, con 4 de fondo '
          'esperando. Sin aging el fondo no sale hasta que el usuario para.',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: running
                  ? null
                  : () => runExperiment(() =>
                      runAging(aging: false, slots: _slots, maxEsperaFondo: _maxWait)),
              child: const Text('Usuario sin parar, aging OFF'),
            ),
            FilledButton.tonal(
              onPressed: running
                  ? null
                  : () => runExperiment(() =>
                      runAging(aging: true, slots: _slots, maxEsperaFondo: _maxWait)),
              child: const Text('Usuario sin parar, aging ON'),
            ),
          ],
        ),
        progressRow(),
        for (final report in reports) ReportCard(report),
      ],
    );
  }
}
