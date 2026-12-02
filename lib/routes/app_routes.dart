import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:perfuvia/screens/explore_screen.dart';

import '../screens/profile_screen.dart';
import '../screens/onboarding_screen.dart';
import '../screens/login_screen.dart';
import '../screens/register_screen.dart';
import '../screens/home_shell.dart';
import '../screens/vault_screen.dart';
import '../screens/perfume_detail_screen.dart';
import '../models/perfume.dart';
import '../services/auth_service.dart';
import '../services/preferences_service.dart';

class AppRoutes {
  static const String root = '/';
  static const String onboarding = '/onboarding';
  static const String login = '/login';
  static const String register = '/register';
  static const String explore = '/explore';
  static const String vault = '/vault';
  static const String profile = '/profile';

  static final GoRouter appRouter = GoRouter(
    initialLocation: root,
    // 2. GUARDIA DE NAVEGACIÓN GLOBAL (Route Guard)

    redirect: (context, state) {
      // Ruta a la que va
      final location = state.matchedLocation;
      // Con cuenta ya no pinta nada en login o registro: al catálogo.
      final bool isAuthPage = location == login || location == register;
      if (isAuthPage && AuthService().isRegistered) return explore;
      return null;
    },

    routes: [
      // "/" no es una pantalla: solo decide a dónde ir al abrir la app.
      // main.dart ya esperó a Firebase y a la sesión, así que currentUser es fiable.
      GoRoute(
        path: root,
        redirect: (context, state) {
          // La bienvenida solo la primera vez y solo en móvil: en web se entra
          // directo al catálogo (la gente llega desde Google a ver perfumes).
          if (!kIsWeb && PreferencesService.isFirstTime) return onboarding;
          return explore;
        },
      ),
      GoRoute(
        path: onboarding,
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(path: login, builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: register,
        builder: (context, state) => const RegisterScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return HomeShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: explore,
                builder: (context, state) => const ExploreScreen(),
                routes: [
                  GoRoute(
                    // Usamos un parámetro de ruta dinámico: :id
                    path: 'detail/:id',
                    builder: (context, state) {
                      // 1. Extraemos el ID directamente de la URL
                      final String perfumeId = state.pathParameters['id']!;

                      // 2. Extraemos el objeto entero de la memoria (puede ser nulo si pulsan F5)
                      final perfume = state.extra as Perfume?;

                      // Pasamos ambos datos a la pantalla
                      return PerfumeDetailScreen(
                        perfumeId: perfumeId,
                        initialPerfume: perfume,
                      );
                    },
                  ),
                ],
              ),
            ]
          ),
          StatefulShellBranch(
              routes: [
                GoRoute(
                  path: vault,
                  builder: (context, state) => const VaultScreen(),
                )
              ]
          ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                 path: profile,
                  builder: (context, state) => const ProfileScreen(),
                )
              ]
            ),
          ]
      ),
    ],
  );
}