import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:perfuvia/services/auth_service.dart';

import 'firebase_options.dart';
import 'routes/app_routes.dart';
import 'services/app_check_services/app_check_service.dart';
import 'services/preferences_service.dart';

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();

  // 1. Deja puesto el splash nativo (el logo) mientras cargamos.
  FlutterNativeSplash.preserve(widgetsBinding: binding);

  // 2. Servicios que la app necesita antes de pintar nada.
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await AppCheckService.init(); // antes de cualquier lectura de Firestore
  await PreferencesService.init();

  // 3. Espera a que Firebase recupere la sesión guardada. En web es
  //    asíncrono: sin esto, currentUser sería null un instante y se crearía
  //    un invitado nuevo aunque hubiera sesión guardada.
  await FirebaseAuth.instance.authStateChanges().first;

  // 4. Sin sesión guardada (primera visita, datos borrados o incógnito):
  //    entra como invitado antes de pintar, para que el catálogo cargue.
  final authService = AuthService();
  await authService.ensureGuestSession();
  // 5. A partir de aquí, si la sesión se pierde, vuelve a invitado sola.
  authService.watchSession();

  // 6. Arranca la app y quita el logo.
  runApp(const PerfuviaApp());
  FlutterNativeSplash.remove();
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
