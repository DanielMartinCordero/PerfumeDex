import 'package:flutter/material.dart';

import 'routes/app_routes.dart';

import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';

import 'package:perfuvia/services/app_check_services/app_check_service.dart';
import 'package:perfuvia/services/preferences_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inicializamos Firebase con la configuración específica de la plataforma (Web/Android/iOS)
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // App Check: solo la app auténtica puede hablar con Firestore y Functions.
  // Tiene que ir antes de cualquier lectura de Firestore.
  await AppCheckService.init();

  await PreferencesService.init();
  runApp(const PerfuviaApp());
}

class PerfuviaApp extends StatelessWidget {
  const PerfuviaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Perfuvia',
      debugShowCheckedModeBanner: false, // Quita la banda roja de "DEBUG"
      routerConfig: AppRoutes.appRouter,
      theme: ThemeData(
        // Genera la paleta de colores a partir de un morado intenso (deepPurple)
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,

        // 1. AppBars (Barras superiores) moradas oscuras con texto blanco
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.deepPurple,
          foregroundColor: Colors.white,
          centerTitle: true, // Todos los títulos centrados por defecto
        ),

        // 2. Botones elevados (ElevatedButton) con fondo morado intenso
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.deepPurple,
            foregroundColor: Colors.white, // Color del texto
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(
                12,
              ), // Bordes menos redondeados
            ),
          ),
        ),
      ),
    );
  }
}
