import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:perfuvia/routes/app_routes.dart';

import '../services/auth_service.dart';
import '../utils/validators.dart';
import '../widgets/google_sign_in_button.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  TextEditingController _emailController = TextEditingController();
  TextEditingController _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _loadingIcon = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (_formKey.currentState!.validate()) {
      setState(() {
        _loadingIcon = true;
      });
      var email = _emailController.text.trim();
      var password = _passwordController.text.trim();

      var errorMessage = await AuthService().loginWithEmail(email, password);

      if (!mounted) return;

      // Quitamos el estado de carga
      setState(() {
        _loadingIcon = false;
      });

      if (errorMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage),
            backgroundColor:
                Colors.red, // Ponemos el fondo rojo para indicar error
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Sesión iniciada con éxito"),
            backgroundColor: Colors.green,
          ),
        );
        context.go(AppRoutes.explore);
      }
    }
  }

  Future<void> _handleGoogle() async {
    // No activamos el spinner aún: mientras la ventana de Google está abierta
    // el botón sigue libre. Solo cuando elige cuenta empieza la carga.
    final result = await AuthService().signInWithGoogle(
      onAccountChosen: () {
        if (mounted) {
          setState(() {
            _loadingIcon = true;
          });
        }
      },
    );

    if (!mounted) return;

    setState(() {
      _loadingIcon = false;
    });

    switch (result.status) {
      case GoogleSignInStatus.success:
        context.go(AppRoutes.explore);
      case GoogleSignInStatus.cancelled:
        break; // El usuario ya sabe que lo canceló: no mostramos nada
      case GoogleSignInStatus.error:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.errorMessage!),
            backgroundColor: Colors.red,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Iniciar Sesión'), centerTitle: true),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          // Envolvemos la columna en un Form y le pasamos nuestra key
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.lock_person,
                  size: 80,
                  color: Colors.deepPurple,
                ),
                const SizedBox(height: 40),
                TextFormField(
                  validator: Validators.validateEmail,
                  controller: _emailController,
                  decoration: const InputDecoration(
                    labelText: 'Correo electrónico',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email),
                    errorMaxLines: 3,
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  validator: Validators.validatePassword,
                  controller: _passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Contraseña',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock),
                  ),
                ),
                const SizedBox(height: 24),
                _loadingIcon
                    ? const Center(child: CircularProgressIndicator())
                    : ElevatedButton(
                        // Pasamos la referencia de la función directamente
                        onPressed: _handleLogin,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: const Text(
                          'Ingresar',
                          style: TextStyle(fontSize: 16),
                        ),
                      ),
                const SizedBox(height: 12.0),
                // Deshabilitado mientras carga para evitar dos ventanas de Google
                GoogleSignInButton(
                  onPressed: _loadingIcon ? null : _handleGoogle,
                ),
                const SizedBox(height: 12.0),
                TextButton(
                  onPressed: () {
                    context.go(AppRoutes.register);
                  },
                  child: const Text('¿No tienes cuenta? Regístrate aquí'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
