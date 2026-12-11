import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/alert_model.dart';

/// Deep link de retorno del callback OIDC (spec 020).
const String kOidcCallbackRedirect = 'anomalia://callback';

/// Deep link para preconfigurar el servidor escaneando el QR desde la web.
const String kOidcConfigDeepLink = 'anomalia://config';

class ApiService {
  /// URL del gateway configurada en runtime (spec: app multi-server). El default
  /// puede inyectarse al compilar con `--dart-define=API_BASE_URL=...`. Sin
  /// define, arranca vacía: el usuario debe configurar el servidor.
  static const String _compiledDefault = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  /// Cliente HTTP cacheado. Se reconstruye cuando cambia la CA configurada.
  /// En debug acepta el certificado autofirmado de la CA local de desarrollo;
  /// en release usa validación TLS estándar más la CA importada desde el QR.
  static http.Client? _clientInstance;

  static http.Client get _client => _clientInstance ??= _buildClient();

  static http.Client _buildClient({String? caPem}) {
    if (kDebugMode) {
      final io = HttpClient();
      io.badCertificateCallback = (cert, host, port) => true;
      return IOClient(io);
    }

    final context = SecurityContext(withTrustedRoots: true);
    final pem = caPem ?? _caPem;
    if (pem != null && pem.trim().isNotEmpty) {
      try {
        context.setTrustedCertificatesBytes(utf8.encode(pem));
      } catch (e) {
        if (caPem != null) rethrow;
        debugPrint('No se pudo cargar la CA persistida: $e');
      }
    }
    return IOClient(HttpClient(context: context));
  }

  static void _resetClient() {
    _clientInstance?.close();
    _clientInstance = null;
  }

  static const String _prefsKey = 'api_base_url';
  static const String _caPemKey = 'api_ca_pem';
  static const String _caFingerprintKey = 'api_ca_sha256';

  static String _baseUrl = _compiledDefault;
  static String? _caPem;
  static String? _caFingerprint;

  /// Huella SHA-256 (hex) del contenido de la CA.
  static String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

  static String? _cleanParam(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String _errorText(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  /// Valida que la CA sea un certificado PEM.
  static String? validateCaPem(String pem) {
    final value = pem.trim();
    if (value.isEmpty) return 'La CA está vacía.';
    if (!value.contains('-----BEGIN CERTIFICATE-----') ||
        !value.contains('-----END CERTIFICATE-----')) {
      return 'La CA no es un certificado PEM válido (falta '
          'BEGIN/END CERTIFICATE).';
    }
    return null;
  }

  /// Verifica el SHA-256 de la CA contra el valor publicado en el QR.
  /// La comparación no distingue mayúsculas/minúsculas.
  static String? verifyCaSha256(List<int> bytes, String expected) {
    final wanted = expected.trim().toLowerCase();
    if (wanted.isEmpty) return 'Falta ca_sha256 en el QR.';
    final actual = sha256Hex(bytes).toLowerCase();
    if (actual != wanted) {
      return 'El SHA-256 de la CA no coincide con el QR.';
    }
    return null;
  }

  /// Verifica que la URL de la CA pertenezca al mismo host que el servidor.
  static String? validateCaHost({
    required String baseUrl,
    required String caUrl,
  }) {
    final base = Uri.tryParse(normalizeBaseUrl(baseUrl));
    final ca = Uri.tryParse(caUrl.trim());
    if (base == null || base.host.isEmpty) {
      return 'URL del servidor inválida.';
    }
    if (ca == null ||
        ca.host.isEmpty ||
        (ca.scheme != 'https' && ca.scheme != 'http')) {
      return 'URL de la CA inválida. Ejemplo: http://192.168.1.27/ca.crt';
    }
    if (base.host.toLowerCase() != ca.host.toLowerCase()) {
      return 'La CA pertenece a otro host (${ca.host}); debe coincidir con '
          '${base.host}.';
    }
    return null;
  }

  /// Base de la API usada por todas las llamadas (incluye `/api/v1`).
  static String get baseUrl => _baseUrl;

  /// Fingerprint SHA-256 de la CA importada, o `null` si usa roots públicas.
  static String? get caFingerprint => _caFingerprint;

  /// ¿Hay una CA privada importada para el servidor actual?
  static bool get hasCustomCa => _caPem != null && _caPem!.trim().isNotEmpty;

  /// Normaliza lo que ingresa el usuario a `https://host/api/v1`.
  ///
  /// Acepta con o sin esquema, con o sin `/api/v1` y con o sin barra final.
  static String normalizeBaseUrl(String raw) {
    var url = raw.trim();
    if (url.isEmpty) return _compiledDefault;
    if (!url.contains('://')) url = 'https://$url';
    url = url.replaceAll(RegExp(r'/+$'), '');
    if (!RegExp(r'/api/v1(/|$)').hasMatch(url)) {
      url = '$url/api/v1';
    }
    return url;
  }

  /// Valida que la URL sea usable desde un celular. Devuelve el mensaje de
  /// error o `null` si es válida. Rechaza loopback y `.local`, que no
  /// resuelven desde el teléfono en la LAN.
  static String? validateBaseUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return 'Ingresá la URL del servidor.';

    final normalized = normalizeBaseUrl(value);
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      return 'URL inválida. Ejemplo: https://192.168.1.27';
    }

    final host = uri.host.toLowerCase();
    const loopback = {'localhost', '127.0.0.1', '0.0.0.0', '::1', '[::1]'};
    if (loopback.contains(host) || host.endsWith('.local')) {
      return 'Ese host no es accesible desde el celular. Usá la IP LAN del '
          'servidor (ej. https://192.168.1.27).';
    }
    return null;
  }

  /// Extrae el `detail` del backend para mostrar el error real al usuario.
  static String _errorDetail(http.Response response, String fallback) {
    try {
      final data = jsonDecode(response.body);
      if (data is Map) {
        final detail = data['detail'] ?? data['error'] ?? data['message'];
        if (detail != null && detail.toString().isNotEmpty) {
          return detail.toString();
        }
      }
    } catch (_) {}
    return '$fallback (${response.statusCode})';
  }

  /// Carga la URL y la CA guardadas (si existen) en memoria. Llamar antes de
  /// `runApp`.
  static Future<void> loadBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_prefsKey);
    if (stored != null && stored.trim().isNotEmpty) {
      _baseUrl = normalizeBaseUrl(stored);
    } else {
      _baseUrl = _compiledDefault;
    }

    _caPem = _cleanParam(prefs.getString(_caPemKey));
    _caFingerprint = _cleanParam(prefs.getString(_caFingerprintKey));
    _resetClient();
  }

  /// ¿Ya hay un servidor configurado por el usuario?
  static Future<bool> hasConfiguredServer() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_prefsKey);
    return stored != null && stored.trim().isNotEmpty;
  }

  /// Persiste y activa una URL de gateway nueva sin CA y descarta cualquier CA
  /// previa para no arrastrar una confianza de otro servidor.
  static Future<String> setBaseUrl(String raw) async {
    final normalized = normalizeBaseUrl(raw);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, normalized);
    await prefs.remove(_caPemKey);
    await prefs.remove(_caFingerprintKey);
    _baseUrl = normalized;
    _caPem = null;
    _caFingerprint = null;
    _resetClient();
    return normalized;
  }

  static Future<Map<String, dynamic>> _probeWithClient(
    String normalized,
    http.Client client,
  ) async {
    final response = await client
        .get(
          Uri.parse('$normalized/settings/auth'),
          headers: {"Content-Type": "application/json"},
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw Exception('El servidor respondió ${response.statusCode}.');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// Verifica que el gateway responda con el cliente actual. Devuelve el modo
  /// de auth si es válido.
  static Future<Map<String, dynamic>> probeServer(String raw) async {
    final normalized = normalizeBaseUrl(raw);
    return _probeWithClient(normalized, _client);
  }

  static Future<List<int>> _downloadCa(String caUrl) async {
    final uri = Uri.tryParse(caUrl.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw Exception('URL de la CA inválida.');
    }

    // El contenido se verifica por SHA-256; aceptar el certificado del propio
    // endpoint HTTPS de la CA no debilita la confianza final.
    final io = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..badCertificateCallback = (cert, host, port) => true;
    try {
      final request = await io.getUrl(uri).timeout(const Duration(seconds: 10));
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}.');
      }
      final bytes = await consolidateHttpClientResponseBytes(response)
          .timeout(const Duration(seconds: 10));
      if (bytes.isEmpty) throw Exception('La CA descargada está vacía.');
      return bytes;
    } finally {
      io.close(force: true);
    }
  }

  /// Configura el servidor desde un QR/deep link o desde la pantalla manual.
  ///
  /// Flujo con CA: valida el host de [caUrl], descarga la CA, verifica
  /// [caSha256] sin distinguir mayúsculas, valida el PEM, prueba el servidor
  /// con un cliente que confía en esa CA y recién entonces persiste URL, CA y
  /// fingerprint. Si [caPem] viene cargado (fallback manual), se usa ese PEM en
  /// lugar de descargar [caUrl]. Sin CA se usan las roots públicas.
  static Future<String> configureServer({
    required String baseUrl,
    String? caUrl,
    String? caSha256,
    String? caPem,
    @visibleForTesting
    Future<Map<String, dynamic>> Function(String baseUrl)? probeOverride,
  }) async {
    final baseValidation = validateBaseUrl(baseUrl);
    if (baseValidation != null) throw Exception(baseValidation);

    final normalized = normalizeBaseUrl(baseUrl);
    final normalizedCaUrl = _cleanParam(caUrl);
    final normalizedHash = _cleanParam(caSha256);
    final manualPem = _cleanParam(caPem);

    if (normalizedCaUrl != null) {
      final hostError = validateCaHost(
        baseUrl: normalized,
        caUrl: normalizedCaUrl,
      );
      if (hostError != null) throw Exception(hostError);
    }

    String? pem;
    List<int>? caBytes;

    if (manualPem != null) {
      final pemError = validateCaPem(manualPem);
      if (pemError != null) throw Exception(pemError);
      pem = manualPem;
      caBytes = utf8.encode(manualPem);
    } else if (normalizedCaUrl != null || normalizedHash != null) {
      if (normalizedCaUrl == null || normalizedHash == null) {
        throw Exception('El QR de CA debe incluir ca_url y ca_sha256.');
      }
      try {
        caBytes = await _downloadCa(normalizedCaUrl);
      } catch (e) {
        throw Exception(
          'No se pudo descargar la CA desde ca_url. ${_errorText(e)}',
        );
      }
      try {
        pem = utf8.decode(caBytes);
      } catch (_) {
        throw Exception('La CA descargada no es un PEM de texto válido.');
      }
    }

    String? fingerprint;
    if (caBytes != null && pem != null) {
      if (normalizedHash != null) {
        final hashError = verifyCaSha256(caBytes, normalizedHash);
        if (hashError != null) throw Exception(hashError);
      }
      final pemError = validateCaPem(pem);
      if (pemError != null) throw Exception(pemError);
      fingerprint = sha256Hex(caBytes).toLowerCase();
    }

    final http.Client testClient;
    try {
      testClient = _buildClient(caPem: pem);
    } catch (e) {
      throw Exception('La CA no es un certificado válido. (${_errorText(e)})');
    }
    try {
      if (probeOverride != null) {
        await probeOverride(normalized);
      } else {
        await _probeWithClient(normalized, testClient);
      }
    } catch (e) {
      final hint = pem == null
          ? 'No se pudo conectar con el servidor. Verificá la URL.'
          : 'No se pudo validar TLS con la CA provista. Verificá que el '
                'certificado del servidor esté firmado por esa CA y que el host '
                'esté en el SAN.';
      throw Exception('$hint (${_errorText(e)})');
    } finally {
      testClient.close();
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, normalized);
    if (pem != null && fingerprint != null) {
      await prefs.setString(_caPemKey, pem);
      await prefs.setString(_caFingerprintKey, fingerprint);
    } else {
      await prefs.remove(_caPemKey);
      await prefs.remove(_caFingerprintKey);
    }

    _baseUrl = normalized;
    _caPem = pem;
    _caFingerprint = fingerprint;
    _resetClient();
    return normalized;
  }

  static Future<Map<String, String>> _authHeaders() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_token');
    return {
      "Content-Type": "application/json",
      if (token != null) "Authorization": "Bearer $token",
    };
  }

  static Future<Map<String, dynamic>> getAuthSettings() async {
    try {
      final response = await _client.get(
        Uri.parse('$baseUrl/settings/auth'),
        headers: {"Content-Type": "application/json"},
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        return {"auth_mode": "hybrid"};
      }
    } catch (e) {
      return {"auth_mode": "hybrid"};
    }
  }

  static Future<String> getOidcLoginUrl() async {
    final redirect = Uri.encodeComponent(kOidcCallbackRedirect);
    late final http.Response response;
    try {
      response = await _client.get(
        Uri.parse(
          '$baseUrl/oidc/login?session_type=mobile&redirect_uri=$redirect',
        ),
        headers: {"Content-Type": "application/json"},
      );
    } catch (_) {
      throw Exception('No se pudo conectar con el servidor para OIDC');
    }

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['auth_url'] ?? data['url'] ?? '';
    }
    throw Exception(_errorDetail(response, 'Error al obtener la URL de OIDC'));
  }

  /// Completa el flujo OIDC móvil: el IdP redirige a `anomalia://callback` con
  /// `code`/`state`, y la app llama al backend para intercambiar por el token.
  static Future<Map<String, dynamic>> completeOidcMobile(
    String code,
    String state,
  ) async {
    final response = await _client.get(
      Uri.parse(
        '$baseUrl/oidc/callback?code=${Uri.encodeComponent(code)}&state=${Uri.encodeComponent(state)}',
      ),
      headers: {"Content-Type": "application/json"},
    );

    final data = jsonDecode(response.body);
    if (response.statusCode != 200) {
      throw Exception(_errorDetail(response, 'Error completando OIDC'));
    }
    return data;
  }

  /// Método agregado para almacenar credenciales devueltas por OIDC en SharedPreferences
  static Future<void> saveOidcTokens(
    String accessToken,
    String refreshToken, {
    String username = 'Usuario OIDC',
    String role = 'user',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_token', accessToken);
    await prefs.setString('refresh_token', refreshToken);
    await prefs.setString('user_role', role);
    await prefs.setString('username', username);
  }

  static Future<Map<String, dynamic>> login(
    String username,
    String password,
  ) async {
    final response = await _client.post(
      Uri.parse('$baseUrl/auth/login'),
      headers: {"Content-Type": "application/json"},
      body: jsonEncode({"username": username, "password": password}),
    );

    if (response.statusCode == 200) {
      try {
        final data = jsonDecode(response.body);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('auth_token', data['access_token']);
        await prefs.setString('user_role', data['role'] ?? 'user');
        await prefs.setString('username', data['username'] ?? username);
        return data;
      } catch (e) {
        throw Exception('Error al procesar la respuesta del servidor.');
      }
    }
    throw Exception(_errorDetail(response, 'Error de autenticación'));
  }

  // ==========================================
  // TENANTS DEL USUARIO (para el filtro del historial)
  // ==========================================

  /// Tenants visibles para el usuario autenticado (`user_tenants ∪ role_tenants`).
  static Future<List<Map<String, dynamic>>> getMyTenants() async {
    final headers = await _authHeaders();
    final response = await _client.get(
      Uri.parse('$baseUrl/tenants/my-tenants'),
      headers: headers,
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final list = (data['tenants'] as List?) ?? const [];
      return list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    throw Exception(_errorDetail(response, 'Error al cargar tenants'));
  }

  // ==========================================
  // ALERTAS ENRIQUECIDAS POR IA (spec 018)
  // ==========================================

  static Future<List<AlertItem>> _parseAlertList(http.Response response) async {
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final items = (data['items'] as List?) ?? const [];
      return items
          .map((e) => AlertItem.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw Exception(_errorDetail(response, 'Error al cargar alertas'));
  }

  /// Alertas activas (`status='firing'`) visibles para el usuario.
  static Future<List<AlertItem>> getRecentAlerts({int limit = 50}) async {
    final headers = await _authHeaders();
    final response = await _client.get(
      Uri.parse('$baseUrl/alerts/recent?limit=$limit'),
      headers: headers,
    );
    return _parseAlertList(response);
  }

  /// Historial de alertas con filtros y paginación (spec 018).
  static Future<AlertPage> getAlertHistory({
    int limit = 20,
    int offset = 0,
    String? tenantId,
    String? status,
    String? q,
  }) async {
    final headers = await _authHeaders();
    final params = <String, String>{'limit': '$limit', 'offset': '$offset'};
    if (tenantId != null && tenantId.isNotEmpty) params['tenant_id'] = tenantId;
    if (status != null && status.isNotEmpty) params['status'] = status;
    if (q != null && q.trim().isNotEmpty) params['q'] = q.trim();

    final query = Uri(queryParameters: params).query;
    final response = await _client.get(
      Uri.parse('$baseUrl/alerts/history?$query'),
      headers: headers,
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final rawItems = (data['items'] as List?) ?? const [];
      final items = rawItems
          .map((e) => AlertItem.fromJson(e as Map<String, dynamic>))
          .toList();
      final total = (data['total'] as num?)?.toInt() ?? items.length;
      return AlertPage(items: items, total: total);
    }
    throw Exception(_errorDetail(response, 'Error al cargar el historial'));
  }

  /// Ajusta la criticidad de una alerta (requiere perfil alerts_manager).
  static Future<void> overrideAlertSeverity(
    int alertId,
    String severity,
  ) async {
    final headers = await _authHeaders();
    final response = await _client.patch(
      Uri.parse('$baseUrl/alerts/$alertId/severity'),
      headers: headers,
      body: jsonEncode({'severity': severity}),
    );
    if (response.statusCode != 200) {
      throw Exception(_errorDetail(response, 'Error al ajustar criticidad'));
    }
  }

  // ==========================================
  // NOTIFICACIONES PUSH (spec 018)
  // ==========================================

  /// Registra el token push del dispositivo para el usuario autenticado.
  static Future<void> registerDevice({
    required String fcmToken,
    String platform = 'android',
  }) async {
    final headers = await _authHeaders();
    final response = await _client.post(
      Uri.parse('$baseUrl/notifications/devices'),
      headers: headers,
      body: jsonEncode({'fcm_token': fcmToken, 'platform': platform}),
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw Exception(
        _errorDetail(response, 'Error al registrar el dispositivo'),
      );
    }
  }

  /// Elimina el token push del usuario (al cerrar sesión).
  static Future<void> unregisterDevice(String fcmToken) async {
    final headers = await _authHeaders();
    final response = await _client.delete(
      Uri.parse(
        '$baseUrl/notifications/devices?fcm_token=${Uri.encodeComponent(fcmToken)}',
      ),
      headers: headers,
    );
    if (response.statusCode != 200 && response.statusCode != 204) {
      throw Exception(
        _errorDetail(response, 'Error al eliminar el dispositivo'),
      );
    }
  }

  /// Obtiene los datos del usuario autenticado (roles, perfiles, tenants).
  static Future<Map<String, dynamic>> getCurrentUser() async {
    final headers = await _authHeaders();
    final response = await _client.get(
      Uri.parse('$baseUrl/auth/user'),
      headers: headers,
    );
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    }
    throw Exception(
      _errorDetail(response, 'Error obteniendo datos del usuario'),
    );
  }
}
