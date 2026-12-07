// Prueba de humo básica: verifica la pantalla inicial según configuración del servidor.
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
  });

  group('parseScannedConfig', () {
    test('extrae base_url del deep link anomalia://config', () {
      expect(
        parseScannedConfig('anomalia://config?base_url=https://192.168.1.27'),
        'https://192.168.1.27',
      );
    });

    test('acepta una URL cruda y la recorta', () {
      expect(
        parseScannedConfig('  https://192.168.1.27  '),
        'https://192.168.1.27',
      );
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
}
