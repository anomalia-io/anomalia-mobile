import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/api_service.dart';
import 'login_screen.dart';

/// Configuración extraída de un QR o URL de la consola web.
class ScannedServerConfig {
  final String baseUrl;
  final String? caUrl;
  final String? caSha256;

  const ScannedServerConfig({required this.baseUrl, this.caUrl, this.caSha256});

  bool get hasCaData =>
      (caUrl != null && caUrl!.trim().isNotEmpty) ||
      (caSha256 != null && caSha256!.trim().isNotEmpty);
}

String? _cleanScannedParam(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Extrae la configuración del servidor a partir del texto escaneado.
///
/// Soporta el deep link
/// `anomalia://config?base_url=...&ca_url=...&ca_sha256=...` y una URL cruda.
ScannedServerConfig? parseScannedConfig(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return null;
  try {
    final uri = Uri.parse(value);
    if (uri.scheme == 'anomalia' && uri.host == 'config') {
      final base = _cleanScannedParam(
        uri.queryParameters['base_url'] ?? uri.queryParameters['url'],
      );
      if (base == null) return null;
      return ScannedServerConfig(
        baseUrl: base,
        caUrl: _cleanScannedParam(uri.queryParameters['ca_url']),
        caSha256: _cleanScannedParam(uri.queryParameters['ca_sha256']),
      );
    }
  } catch (_) {}
  return ScannedServerConfig(baseUrl: value);
}

/// Configuración del servidor (gateway) al que se conecta la app.
///
/// La URL se obtiene desde la web: aparece en la página de login y en
/// «Configuración General» (o escaneando el QR que abre `anomalia://config`).
class ServerConfigScreen extends StatefulWidget {
  const ServerConfigScreen({super.key});

  @override
  State<ServerConfigScreen> createState() => _ServerConfigScreenState();
}

class _ServerConfigScreenState extends State<ServerConfigScreen> {
  final _urlController = TextEditingController();
  final _caPemController = TextEditingController();
  ScannedServerConfig? _pendingScannedConfig;
  bool _isLoading = false;
  String _errorMessage = '';

  @override
  void initState() {
    super.initState();
    _urlController.text = ApiService.baseUrl;
  }

  @override
  void dispose() {
    _urlController.dispose();
    _caPemController.dispose();
    super.dispose();
  }

  Future<void> _saveAndTest({ScannedServerConfig? scanned}) async {
    final effective = scanned ?? _pendingScannedConfig;
    final rawBase = effective?.baseUrl ?? _urlController.text.trim();
    final validationError = ApiService.validateBaseUrl(rawBase);
    if (validationError != null) {
      setState(() => _errorMessage = validationError);
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final manualCa = _caPemController.text.trim();
      final normalized = await ApiService.configureServer(
        baseUrl: rawBase,
        caUrl: effective?.caUrl,
        caSha256: effective?.caSha256,
        caPem: manualCa.isEmpty ? null : manualCa,
      );
      _urlController.text = normalized;
      _pendingScannedConfig = null;
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Servidor configurado: $normalized')),
      );

      if (Navigator.canPop(context)) {
        Navigator.pop(context, true);
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const LoginScreen()),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _openQrScanner() async {
    final scanned = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (context) => const QrScannerView()),
    );
    if (!mounted || scanned == null) return;

    final parsed = parseScannedConfig(scanned);
    if (parsed == null) {
      setState(
        () => _errorMessage = 'El QR no contiene una URL de servidor válida.',
      );
      return;
    }

    _urlController.text = parsed.baseUrl;
    _caPemController.clear();
    _pendingScannedConfig = parsed;
    await _saveAndTest(scanned: parsed);
  }

  @override
  Widget build(BuildContext context) {
    final isFirstRun = !Navigator.canPop(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurar Servidor'),
        automaticallyImplyLeading: !isFirstRun,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.dns_outlined,
                  size: 56,
                  color: Colors.blueGrey,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Servidor de Anomalía',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Ingresá la URL del gateway o escaneá el código QR de la consola web.',
                  style: TextStyle(fontSize: 13, color: Colors.grey),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _urlController,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onChanged: (_) => _pendingScannedConfig = null,
                  decoration: const InputDecoration(
                    labelText: 'URL del servidor',
                    hintText: 'https://192.168.1.27',
                    prefixIcon: Icon(Icons.link),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Ejemplo: https://192.168.1.27  (se agrega /api/v1 automáticamente).',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _caPemController,
                  keyboardType: TextInputType.multiline,
                  autocorrect: false,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'CA del servidor (PEM, solo si es privada)',
                    hintText: '-----BEGIN CERTIFICATE-----\n...\n-----END CERTIFICATE-----',
                    prefixIcon: Icon(Icons.security),
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Opcional. Pegá la CA si el servidor usa un certificado con '
                  'CA privada y no pudiste escanear el QR. No hace falta '
                  'instalarla en Android.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                if (_errorMessage.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    _errorMessage,
                    style: const TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 24),
                _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ElevatedButton.icon(
                            onPressed: _saveAndTest,
                            icon: const Icon(Icons.save),
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            label: const Text(
                              'Probar y guardar',
                              style: TextStyle(fontSize: 16),
                            ),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _openQrScanner,
                            icon: const Icon(Icons.qr_code_scanner),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            label: const Text(
                              'Escanear QR',
                              style: TextStyle(fontSize: 16),
                            ),
                          ),
                        ],
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Vista de escaneo de QR para preconfigurar el servidor.
///
/// Devuelve el texto detectado con `Navigator.pop(context, valor)`.
class QrScannerView extends StatefulWidget {
  const QrScannerView({super.key});

  @override
  State<QrScannerView> createState() => _QrScannerViewState();
}

class _QrScannerViewState extends State<QrScannerView>
    with WidgetsBindingObserver {
  late final MobileScannerController _controller;
  bool _handled = false;
  String? _runtimeError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = MobileScannerController(
      autoStart: false,
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const [BarcodeFormat.qrCode],
      autoZoom: true,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_startScanner());
    });
  }

  Future<void> _startScanner() async {
    if (!mounted || _handled) return;
    if (_controller.value.isRunning || _controller.value.isStarting) return;
    try {
      await _controller.start();
    } catch (e) {
      if (mounted) setState(() => _runtimeError = e.toString());
    }
  }

  Future<void> _stopScanner() async {
    if (!_controller.value.isRunning) return;
    try {
      await _controller.stop();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controller.value.hasCameraPermission) return;
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_startScanner());
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        unawaited(_stopScanner());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller.dispose());
    super.dispose();
  }

  Future<void> _handleCapture(BarcodeCapture capture) async {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue?.trim();
      if (value != null && value.isNotEmpty) {
        _handled = true;
        try {
          await _controller.stop();
        } catch (_) {}
        if (mounted) Navigator.of(context).pop(value);
        return;
      }
    }
  }

  void _handleDetectError(Object error, StackTrace stackTrace) {
    if (!mounted) return;
    setState(() => _runtimeError = error.toString());
  }

  Future<void> _retry() async {
    setState(() => _runtimeError = null);
    await _startScanner();
  }

  Widget _buildError(BuildContext context, MobileScannerException error) {
    final permissionDenied =
        error.errorCode == MobileScannerErrorCode.permissionDenied;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.no_photography_outlined,
              size: 56,
              color: Colors.white70,
            ),
            const SizedBox(height: 12),
            Text(
              permissionDenied
                  ? 'Permiso de cámara denegado. Habilitalo en Ajustes y reintentá.'
                  : 'No se pudo iniciar la cámara (${error.errorCode.name}).',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Escanear QR de Configuración')),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _handleCapture,
            onDetectError: _handleDetectError,
            errorBuilder: _buildError,
          ),
          const Positioned(
            left: 24,
            right: 24,
            bottom: 40,
            child: Text(
              'Apuntá al QR de la consola web',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                shadows: [Shadow(blurRadius: 4, color: Colors.black)],
              ),
            ),
          ),
          if (_runtimeError != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 88,
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Error de escaneo: $_runtimeError',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.orangeAccent,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
