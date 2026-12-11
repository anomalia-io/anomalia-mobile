import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';

import 'screens/login_screen.dart';
import 'screens/server_config_screen.dart';
import 'screens/alerts_screen.dart';
import 'services/api_service.dart';
import 'services/notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiService.loadBaseUrl();
  runApp(const AnomaliaApp());
}

class AnomaliaApp extends StatefulWidget {
  const AnomaliaApp({super.key});

  @override
  State<AnomaliaApp> createState() => _AnomaliaAppState();
}

class _AnomaliaAppState extends State<AnomaliaApp> {
  final AppLinks _appLinks = AppLinks();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  StreamSubscription<Uri>? _linkSubscription;
  Uri? _lastLink;

  @override
  void initState() {
    super.initState();
    _initDeepLinks();
    const isTest = bool.fromEnvironment('FLUTTER_TEST');
    if (!isTest) {
      NotificationService.instance.initialize();
    }
  }

  @override
  void dispose() {
    _linkSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initDeepLinks() async {
    try {
      final initial = await _appLinks.getInitialLink();
      if (initial != null) {
        _dispatchLink(initial);
      }
    } catch (_) {
      // Sin plugin de deep links (tests) o link inicial inválido.
    }

    try {
      _linkSubscription = _appLinks.uriLinkStream.listen(
        _dispatchLink,
        onError: (_) {},
      );
    } catch (_) {}
  }

  void _dispatchLink(Uri uri) {
    if (uri.scheme != 'anomalia') return;
    if (_lastLink == uri) return;
    _lastLink = uri;

    if (_navigatorKey.currentState != null) {
      _handleLink(uri);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleLink(uri);
      });
    }
  }

  Future<void> _handleLink(Uri uri) async {
    final nav = _navigatorKey.currentState;
    if (nav == null) return;

    // Deep link para preconfigurar servidor:
    // anomalia://config?base_url=...&ca_url=...&ca_sha256=...
    if (uri.host == 'config') {
      final baseUrl =
          uri.queryParameters['base_url'] ?? uri.queryParameters['url'];
      if (baseUrl == null || baseUrl.isEmpty) return;

      final validationError = ApiService.validateBaseUrl(baseUrl);
      if (validationError != null) {
        _showMessage(validationError, isError: true);
        return;
      }

      try {
        final normalized = await ApiService.configureServer(
          baseUrl: baseUrl,
          caUrl: uri.queryParameters['ca_url'],
          caSha256: uri.queryParameters['ca_sha256'],
        );
        if (!mounted || !nav.mounted) return;
        _showMessage('Servidor configurado: $normalized');
        nav.pushAndRemoveUntil(
          MaterialPageRoute(builder: (context) => const LoginScreen()),
          (route) => false,
        );
      } catch (e) {
        _showMessage(
          'No se pudo configurar el servidor. '
          '${e.toString().replaceFirst("Exception: ", "")}',
          isError: true,
        );
      }
      return;
    }

    // Deep link de callback OIDC: anomalia://callback
    if (uri.host != 'callback') return;

    final error =
        uri.queryParameters['error'] ??
        uri.queryParameters['error_description'];
    if (error != null && error.isNotEmpty) {
      _showMessage('Error OIDC: $error', isError: true);
      return;
    }

    // Flujo principal: el IdP redirige con code/state y el backend completa el
    // intercambio devolviendo el token en JSON (spec 020).
    final code = uri.queryParameters['code'];
    final state = uri.queryParameters['state'];

    String? token;
    String? username;
    String? role;

    if (code != null && state != null) {
      try {
        final result = await ApiService.completeOidcMobile(code, state);
        token = result['access_token'] as String?;
        username = result['username'] as String?;
        role = result['role'] as String?;
      } catch (e) {
        _showMessage(
          'Error OIDC: ${e.toString().replaceAll("Exception: ", "")}',
          isError: true,
        );
        return;
      }
    } else {
      // Compatibilidad: token directo en el deep link.
      token =
          uri.queryParameters['access_token'] ?? uri.queryParameters['token'];
      username = uri.queryParameters['username'];
      role = uri.queryParameters['role'];
    }

    if (token == null || token.isEmpty) {
      _showMessage('OIDC: no se recibió token.', isError: true);
      return;
    }

    await ApiService.saveOidcTokens(
      token,
      '',
      username: username ?? 'Usuario OIDC',
      role: role ?? '',
    );

    // Try to register FCM token after login
    NotificationService.instance.registerDeviceIfPossible();

    if (!mounted || !nav.mounted) return;
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const AlertsScreen()),
      (route) => false,
    );
  }

  void _showMessage(String message, {bool isError = false}) {
    _scaffoldMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'anomalIAGW',
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        colorScheme: ColorScheme.dark(
          surface: const Color(0xFF1E293B),
          onSurface: const Color(0xFFF1F5F9),
          primary: const Color(0xFF0891B2),
          onPrimary: Colors.white,
          outline: const Color(0xFF334155),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0891B2),
          foregroundColor: Colors.white,
        ),
      ),
      home: FutureBuilder<bool>(
        future: ApiService.hasConfiguredServer(),
        builder: (context, snapshot) {
          final configured = snapshot.data ?? false;
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          if (!configured) {
            return const ServerConfigScreen();
          }
          return const LoginScreen();
        },
      ),
      debugShowCheckedModeBanner: false,
    );
  }
}
