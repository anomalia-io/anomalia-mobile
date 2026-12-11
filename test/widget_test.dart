// Prueba de humo básica: verifica la pantalla inicial según configuración del servidor.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:anomaliagw_mobile/main.dart';
import 'package:anomaliagw_mobile/screens/server_config_screen.dart';
import 'package:anomaliagw_mobile/services/api_service.dart';

void main() {
  testWidgets(
    'La app arranca mostrando la pantalla de configuración de servidor cuando no hay servidor configurado',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(const AnomaliaApp());
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byType(ServerConfigScreen), findsOneWidget);
    },
  );

  group('parseScannedConfig', () {
    test('extrae base_url del deep link anomalia://config', () {
      final parsed = parseScannedConfig(
        'anomalia://config?base_url=https://192.168.1.27',
      );
      expect(parsed?.baseUrl, 'https://192.168.1.27');
      expect(parsed?.caUrl, isNull);
      expect(parsed?.caSha256, isNull);
    });

    test('extrae ca_url y ca_sha256 cuando el QR usa CA autofirmada', () {
      final parsed = parseScannedConfig(
        'anomalia://config?base_url=https://192.168.1.27'
        '&ca_url=http://192.168.1.27/ca.crt&ca_sha256=ABCDEF012345',
      );
      expect(parsed?.baseUrl, 'https://192.168.1.27');
      expect(parsed?.caUrl, 'http://192.168.1.27/ca.crt');
      expect(parsed?.caSha256, 'ABCDEF012345');
      expect(parsed?.hasCaData, isTrue);
    });

    test('trata parámetros ca vacíos como ausentes', () {
      final parsed = parseScannedConfig(
        'anomalia://config?base_url=https://192.168.1.27&ca_url=&ca_sha256=',
      );
      expect(parsed?.caUrl, isNull);
      expect(parsed?.caSha256, isNull);
      expect(parsed?.hasCaData, isFalse);
    });

    test('acepta una URL cruda y la recorta', () {
      final parsed = parseScannedConfig('  https://192.168.1.27  ');
      expect(parsed?.baseUrl, 'https://192.168.1.27');
      expect(parsed?.hasCaData, isFalse);
    });

    test('devuelve null si el deep link no trae URL', () {
      expect(parseScannedConfig('anomalia://config'), isNull);
    });

    test('devuelve null para texto vacío', () {
      expect(parseScannedConfig('   '), isNull);
    });
  });

  group('normalizeBaseUrl', () {
    test('agrega esquema https y /api/v1', () {
      expect(
        ApiService.normalizeBaseUrl('192.168.1.27'),
        'https://192.168.1.27/api/v1',
      );
    });

    test('no duplica /api/v1 ni barras finales', () {
      expect(
        ApiService.normalizeBaseUrl('https://host/api/v1/'),
        'https://host/api/v1',
      );
    });

    test('preserva esquema http con puerto', () {
      expect(
        ApiService.normalizeBaseUrl('http://host:8000'),
        'http://host:8000/api/v1',
      );
    });
  });

  group('validateBaseUrl', () {
    test('rechaza hosts loopback', () {
      expect(ApiService.validateBaseUrl('localhost'), isNotNull);
      expect(ApiService.validateBaseUrl('https://127.0.0.1'), isNotNull);
    });

    test('rechaza dominios .local', () {
      expect(ApiService.validateBaseUrl('anomalia.local'), isNotNull);
    });

    test('acepta una IP de la LAN', () {
      expect(ApiService.validateBaseUrl('https://192.168.1.27'), isNull);
    });
  });

  group('CA por QR', () {
    const pem =
        '-----BEGIN CERTIFICATE-----\n'
        'MIIBfakecertificatecontent\n'
        '-----END CERTIFICATE-----\n';

    test('valida que ca_url y base_url compartan host', () {
      expect(
        ApiService.validateCaHost(
          baseUrl: 'https://192.168.1.27',
          caUrl: 'http://192.168.1.27/ca.crt',
        ),
        isNull,
      );
      expect(
        ApiService.validateCaHost(
          baseUrl: 'https://192.168.1.27',
          caUrl: 'http://192.168.1.28/ca.crt',
        ),
        isNotNull,
      );
      expect(
        ApiService.validateCaHost(
          baseUrl: 'https://192.168.1.27',
          caUrl: 'ftp://192.168.1.27/ca.crt',
        ),
        isNotNull,
      );
    });

    test('verifica SHA-256 sin distinguir mayúsculas/minúsculas', () {
      final bytes = utf8.encode(pem);
      final hash = ApiService.sha256Hex(bytes);
      expect(ApiService.verifyCaSha256(bytes, hash.toUpperCase()), isNull);
      expect(
        ApiService.verifyCaSha256(bytes, '00' * 32),
        contains('no coincide'),
      );
    });

    test('rechaza un PEM sin marcadores de certificado', () {
      expect(ApiService.validateCaPem('no soy una CA'), isNotNull);
      expect(ApiService.validateCaPem(pem), isNull);
    });

    test('persiste URL, CA y fingerprint tras probar el servidor', () async {
      SharedPreferences.setMockInitialValues({});
      final normalized = await ApiService.configureServer(
        baseUrl: 'https://192.168.1.27',
        caPem: pem,
        probeOverride: (_) async => {'auth_mode': 'hybrid'},
      );

      final prefs = await SharedPreferences.getInstance();
      expect(normalized, 'https://192.168.1.27/api/v1');
      expect(prefs.getString('api_base_url'), normalized);
      expect(prefs.getString('api_ca_pem'), pem.trim());
      expect(
        prefs.getString('api_ca_sha256'),
        ApiService.sha256Hex(utf8.encode(pem.trim())),
      );
      expect(ApiService.caFingerprint, prefs.getString('api_ca_sha256'));
      expect(ApiService.hasCustomCa, isTrue);
    });

    test('rechaza un hash que no coincide antes de persistir', () async {
      SharedPreferences.setMockInitialValues({});
      await expectLater(
        ApiService.configureServer(
          baseUrl: 'https://192.168.1.27',
          caPem: pem,
          caSha256: '00' * 32,
          probeOverride: (_) async => {'auth_mode': 'hybrid'},
        ),
        throwsA(predicate((e) => e.toString().contains('SHA-256'))),
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('api_base_url'), isNull);
      expect(prefs.getString('api_ca_pem'), isNull);
    });
  });
}
