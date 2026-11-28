import 'package:flutter/material.dart';

import '../../services/red/catalogo_http_client.dart';
import '../../services/red/experiments.dart';
import '../../services/red/perfume_repository.dart';
import 'lab_widgets.dart';

/// Pestaña "Duplicados": la ficha del catálogo y el armario piden a la vez el
/// mismo perfume. Sin protección salen dos peticiones; con ella, una.
class DuplicatesTab extends StatefulWidget {
  const DuplicatesTab({super.key});

  @override
  State<DuplicatesTab> createState() => _DuplicatesTabState();
}

class _DuplicatesTabState extends State<DuplicatesTab>
    with AutomaticKeepAliveClientMixin, ExperimentRunner {
  // Repositorio propio de la pestaña: así cambiar el modo o el retraso aquí
  // no afecta a la ficha ni al armario de verdad.
  final PerfumeRepository _repo = PerfumeRepository();
  bool _protected = true;
  List<String>? _ids;
  int _next = 0;

  // Las dos "pantallas" se reconstruyen con otra key en cada prueba, para que
  // vuelvan a cargar a la vez desde cero.
  int _round = 0;
  String? _perfumeId;
  int _sentBefore = 0;

  @override
  bool get wantKeepAlive => true;

  Future<void> _openBoth() async {
    // Ids reales del índice, la primera vez.
    _ids ??= await fetchIndexIds(CatalogoHttpClient());
    _repo
      ..mode = _protected ? DedupMode.conProteccion : DedupMode.sinProteccion
      ..retraso = 800; // lento a propósito, para que se vea "cargando"
    if (!mounted || _ids!.isEmpty) return;
    setState(() {
      _sentBefore = _repo.client.sentRequests;
      _perfumeId = _ids![_next++ % _ids!.length];
      _round++;
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final int sent = _repo.client.sentRequests - _sentBefore;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SwitchListTile(
          title: const Text('Protección contra duplicados'),
          subtitle: Text(_protected
              ? 'Comparten la petición en curso'
              : 'Cada pantalla lanza la suya'),
          value: _protected,
          onChanged: running ? null : (v) => setState(() => _protected = v),
        ),
        FilledButton.icon(
          onPressed: running ? null : _openBoth,
          icon: const Icon(Icons.open_in_new),
          label: const Text('Abrir las dos pantallas a la vez'),
        ),
        const SizedBox(height: 12),
        if (_perfumeId != null) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _PerfumePane(
                  key: ValueKey('ficha$_round'),
                  title: 'Ficha del catálogo',
                  icon: Icons.menu_book_outlined,
                  load: () => CatalogDetailLoader(_repo).load(_perfumeId!),
                  onDone: () => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _PerfumePane(
                  key: ValueKey('armario$_round'),
                  title: 'Armario',
                  icon: Icons.inventory_2_outlined,
                  load: () => VaultLoader(_repo).load(_perfumeId!),
                  onDone: () => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('Peticiones HTTP enviadas en esta prueba: $sent'),
        ],
        const Divider(height: 32),
        const Text(
          'Experimento completo: 100 veces las dos pantallas a la vez con 100 '
          'perfumes distintos. Cuenta los duplicados en el servidor y en el móvil.',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: running
                  ? null
                  : () => runExperiment(
                      () => runDuplicates(DedupMode.sinProteccion, progress: showProgress)),
              child: const Text('100 veces sin protección'),
            ),
            FilledButton.tonal(
              onPressed: running
                  ? null
                  : () => runExperiment(
                      () => runDuplicates(DedupMode.conProteccion, progress: showProgress)),
              child: const Text('100 veces con protección'),
            ),
          ],
        ),
        progressRow(),
        for (final report in reports) ReportCard(report),
      ],
    );
  }
}

/// Una "pantalla" en miniatura: al crearse pide el perfume y enseña cuánto
/// tardó.
class _PerfumePane extends StatefulWidget {
  final String title;
  final IconData icon;
  final Future<Map<String, dynamic>> Function() load;
  final VoidCallback onDone;

  const _PerfumePane({
    super.key,
    required this.title,
    required this.icon,
    required this.load,
    required this.onDone,
  });

  @override
  State<_PerfumePane> createState() => _PerfumePaneState();
}

class _PerfumePaneState extends State<_PerfumePane> {
  late final Future<Map<String, dynamic>> _future;
  final Stopwatch _sw = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    _future = widget.load();
    _future.whenComplete(() {
      _sw.stop();
      if (mounted) widget.onDone();
    }).ignore();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(widget.icon, size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text(widget.title, style: Theme.of(context).textTheme.titleSmall)),
            ]),
            const SizedBox(height: 8),
            FutureBuilder<Map<String, dynamic>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snap.hasError) return Text('Error: ${snap.error}');
                final data = snap.data!;
                return Text('${data['brand'] ?? ''} ${data['name'] ?? ''}\n'
                    '${_sw.elapsedMilliseconds} ms');
              },
            ),
          ],
        ),
      ),
    );
  }
}
