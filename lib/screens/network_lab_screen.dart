import 'package:flutter/material.dart';

import 'network_lab/decode_tab.dart';
import 'network_lab/duplicates_tab.dart';
import 'network_lab/lab_widgets.dart';
import 'network_lab/pool_tab.dart';
import 'network_lab/priority_tab.dart';

/// Laboratorio de red (solo en debug y profile, nunca en release).
///
/// Cada pestaña es un experimento:
/// - Isolates: esperar la red no congela la interfaz; calcular sí.
/// - Pool: muchas peticiones con un máximo de K a la vez, y reintentos.
/// - Duplicados: dos pantallas que piden lo mismo a la vez.
/// - Prioridad: el usuario adelanta al fondo, sin dejarlo morir de hambre.
/// - Traza: todo lo que ha pasado, con hora y milisegundos.
///
/// Las pestañas 2-4 usan las mismas clases (lib/services/red/) que el script
/// de consola tool/red/experimentos.dart.
class NetworkLabScreen extends StatelessWidget {
  const NetworkLabScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Laboratorio de red'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Isolates'),
              Tab(text: 'Pool'),
              Tab(text: 'Duplicados'),
              Tab(text: 'Prioridad'),
              Tab(text: 'Traza'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            DecodeTab(),
            PoolTab(),
            DuplicatesTab(),
            PriorityTab(),
            TracePanel(),
          ],
        ),
      ),
    );
  }
}
