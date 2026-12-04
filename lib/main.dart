import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:perfuvia/services/auth_service.dart';

import 'firebase_options.dart';
import 'routes/app_routes.dart';
import 'services/app_check_services/app_check_service.dart';
import 'services/preferences_service.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();

  // 1. Deja puesto el splash nativo (el logo) mientras cargamos.
  FlutterNativeSplash.preserve(widgetsBinding: binding);

  // 2. Servicios que la app necesita antes de pintar nada.
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await AppCheckService.init(); // antes de cualquier lectura de Firestore
  await PreferencesService.init();
  ThemeController.instance.load(); // tema guardado (sistema, claro u oscuro)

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
    // Se reconstruye al cambiar de tema (ThemeController.setMode/toggle).
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) => MaterialApp.router(
        title: 'Perfuvia',
        debugShowCheckedModeBanner: false, // Quita la banda roja de "DEBUG"
        routerConfig: AppRoutes.appRouter,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeController.instance.mode,
      ),
    );
  }
}
