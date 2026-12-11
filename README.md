# anomalia-mobile

**Anomalia Mobile** es el complemento móvil oficial para **Android** de la plataforma **Anomalía**.
Permite recibir y consultar alertas enriquecidas por IA. iOS está presente en el árbol del
proyecto pero **no está listo para producción**: no hay `GoogleService-Info.plist` ni setup de
Firebase para iOS.

## 👤 Para Usuario Final (usar la app)

No necesitas compilar ni modificar el código para usar la app.

### 1. Descargar versión instaladora

Los artefactos publicados en [Releases](https://github.com/anomalia-io/anomalia-mobile/releases)
se llaman `anomalia.apk` y vienen con `checksums.txt` (SHA-256). Verificá la integridad con:

```bash
sha256sum -c checksums.txt
```

> Los APK desde la **1.1.0** se firman con un keystore de release dedicado. El
> workflow valida la firma con `apksigner verify --print-certs`. La versión
> **1.0.0** salió firmada con la clave de debug: para actualizar a 1.1.1 hay que
> **desinstalar** la app anterior. La **1.1.0** fue retirada; usá 1.1.1 o posterior.
> Ver [releases.md](docs/releases.md).

### 2. Primera ejecución

Al abrir la app por primera vez, solicitá la configuración del servidor:

- **Manual**: ingresá la URL, p. ej. `https://192.168.1.50/api/v1`. Si el servidor
  usa una CA privada (autofirmada o provista), pegá también el PEM en el campo
  opcional de CA.
- **QR**: tocá **“Escanear QR”** para capturar el código expuesto en la consola web.
  El QR puede incluir la URL del servidor, la URL de descarga de la CA
  (`ca_url`) y su fingerprint SHA-256 (`ca_sha256`). La app descarga la CA,
  verifica el hash y la importa en memoria para probar HTTPS; **no** hace falta
  instalarla en el almacén de certificados de Android. Si el certificado es
  público, el QR no trae CA y la app usa las roots públicas.

La celular y la PC deben estar en la **misma LAN**. `anomalia.local` no resuelve en el celular
(no comparte el `/etc/hosts` del host): usá la **IP LAN del servidor**. El certificado del gateway
debe tener esa IP en su SAN.

### 3. Usar la app

- Visualizar alertas recientes e historial con filtros.
- Recibir notificaciones push (FCM) cuando el backend está configurado.
- Escanear nuevos códigos QR para reconfigurar la URL del servidor.

### 4. Compilar desde fuente (Android-first)

Versión del toolchain: Flutter **3.47.2** en CI, Dart **^3.13.2** (`pubspec.yaml`).

```bash
cd anomalia-mobile
flutter pub get
flutter analyze --no-fatal-infos
flutter test --dart-define=FLUTTER_TEST=true    # modo test (saltea Firebase/FCM init)
flutter run -d <device_id>                      # debug en celular/Android
flutter build apk --debug
flutter build apk --release
```

No hay `flutter build ios --release` soportado: iOS no tiene configuración de Firebase ni flujo de
release en este repo.

### 5. Auth SSO/OIDC (si el gateway está configurado)

- Flow: navegador externo (`url_launcher`) → deep link (`app_links`) `anomalia://callback`.
- El QR de configuración usa el deep link `anomalia://config`.
- Issuer: usá la **IP LAN**, no `anomalia.local`, de forma consistente entre el navegador del
  celular y el backend.
- Deep links declarados: `anomalia://callback` y `anomalia://config`.

### 6. Push (FCM)

Se necesitan **las dos piezas**:

1. Backend: service account JSON de Firebase cargado en la configuración push y
   `push_enabled=true` (`PUT /api/v1/system/push`). El backend guarda la service account en la BD
   y nunca la devuelve al navegador.
2. Android: `android/app/google-services.json`, ignorado por git. El paquete es
   `com.anomalia.anomaliagw_mobile`.

Sin `google-services.json`, `Firebase.initializeApp()` falla de forma controlada y el registro de
dispositivo no se intenta. En builds **debug** se acepta cualquier certificado local mediante
`badCertificateCallback` (`kDebugMode`). En builds **release** el TLS es estricto y usa la CA
privada importada por QR (o pegada manualmente); si el certificado es público, valida contra
las roots del sistema. La CA **no** se instala en el almacén de usuario de Android.

Guías detalladas: [flutter-app.md](docs/flutter-app.md),
[testing-on-device.md](docs/testing-on-device.md), [releases.md](docs/releases.md).

## Licencia

- Código: [Apache-2.0](./LICENSE)
- Documentación: [CC BY-SA 4.0](./LICENSE-DOCS)
