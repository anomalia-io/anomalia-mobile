# Prueba en un celular real

Guía para instalar y probar la aplicación móvil en un dispositivo Android físico.

> La app está orientada a **Android**. En Linux desktop el flujo SSO **no** funciona
> porque el deep link `anomalia://callback` no está registrado como handler de esquema
> (ver `specs/020-oidc-sso-integration.md`). Para desarrollo rápido se usa `flutter run`;
> para la prueba real usá un celular.

## 1. Checklist previo

- Celular y PC en la **misma red Wi‑Fi / LAN**.
- Stack desplegado y gateway accesible desde la LAN. IP LAN del host: **`<IP_LAN>`**
  (verificar con `ip -4 addr`).
- El gateway TLS expone `https://<IP_LAN>`. Nginx termina TLS con un leaf firmado por una
  **CA local**; el SAN debe cubrir la IP LAN. La app importa esa CA desde el QR (o desde el
  PEM pegado manualmente); no hace falta instalarla en el almacén de Android.
- **`anomalia.local` NO resuelve en el celular** (no comparte el `/etc/hosts` del host).
  Usar siempre la **IP LAN `<IP_LAN>`** desde el celular, con SAN/CA coherentes.

## 2. Debug vs release

| Build | Certificado de la CA local | Uso |
|-------|----------------------------|-----|
| `flutter run` / `flutter build apk --debug` | **Aceptado** (`badCertificateCallback` en `kDebugMode`, `services/api_service.dart`), aunque el QR no traiga CA | Prueba en celular |
| `flutter build apk --release` | TLS estricto con la CA importada por QR o el PEM manual; sin CA usa roots públicas | Requiere firmar con keystore de release |

En release la CA **no** se instala en el almacén de usuario de Android: la app la descarga
desde `ca_url`, verifica el `ca_sha256` del QR, la importa al `SecurityContext` en memoria y
la persiste en `SharedPreferences`. Para certificados públicos el QR no trae CA y se usan
las roots del sistema.

La firma de release usa `android/key.properties` y un keystore dedicado. Los APK desde la
**1.1.0** ya no están debug-signed; la **1.0.0** sí, por lo que hay que desinstalarla antes
de instalar la nueva versión. Ver [releases.md](releases.md).

## 3. Preparar el celular (Android)

1. Ajustes → Información del teléfono → tocar **Número de compilación** 7 veces → activar
   **Opciones de desarrollador**.
2. Activar **Depuración por USB** (y **Depuración inalámbrica** si vas por Wi‑Fi).
3. Conectar por USB y aceptar **¿Permitir depuración USB?**.

## 4. Preparar la PC

- Instalar `adb` (Google platform-tools). En Debian/Ubuntu: `sudo apt install adb`.
- Verificar el dispositivo:
  ```bash
  adb devices        # debe listar el celular como "device" (no "unauthorized")
  ```
  - `unauthorized` → revisar el diálogo en el celular.
  - `no permissions` → faltan reglas udev (`/etc/udev/rules.d/51-android.rules`).

## 5. Instalar / ejecutar la app

### Opción A — USB + debug (recomendada)

```bash
cd anomalia-mobile
flutter devices                     # confirmar el id del celular
flutter run -d <device_id>          # compila debug (acepta el leaf de la CA local)
```

Atajo para pre-llenar la URL en `ServerConfigScreen`:

```bash
flutter run -d <device_id> --dart-define=API_BASE_URL=https://<IP_LAN>/api/v1
```

> El define **no** saltea la configuración: `hasConfiguredServer()` solo mira
> `SharedPreferences`, así que en el primer arranque la pantalla de configuración
> **igual aparece**, con el campo pre-cargado. Solo hay que tocar «Probar y guardar».

### Opción B — APK manual

```bash
cd anomalia-mobile
flutter build apk --debug
adb install build/app/outputs/flutter-apk/app-debug.apk
```

### Opción C — Wi‑Fi (Android 11+)

```bash
adb pair <ip_celu>:<puerto>     # el puerto/código salen en Opciones de desarrollador
adb connect <ip_celu>:<puerto>
flutter run -d <ip_celu>:<puerto>
```

## 6. Configurar el servidor en la app

En el primer arranque la app muestra **ServerConfigScreen** (la URL viene vacía por diseño,
`services/api_service.dart`). Ingresar:

```
https://<IP_LAN>/api/v1
```

`normalizeBaseUrl` agrega `/api/v1` si falta y tolera con/sin esquema y barra final.
Antes de guardar, la app rechaza hosts loopback/`.local` y prueba que
`GET /api/v1/settings/auth` responda. Si el gateway usa CA privada (autofirmada o provista) y no
escaneás el QR, pegá el PEM en el campo opcional **“CA del servidor (PEM, solo si es privada)”**; la
app lo importa en memoria sin instalarlo en Android.

### Atajo con QR (web)

Abrir la web **desde la IP LAN**: `https://<IP_LAN>/login`. El certificado generado
usa esa IP como CN y ya la incluye en el SAN, junto con `anomalia.local`, `localhost` y
`127.0.0.1`. El QR del login usa `window.location.origin`, así que codifica
`anomalia://config?base_url=https://<IP_LAN>`. Con CA privada (autofirmada o provista) agrega
`&ca_url=http://<IP_LAN>/ca.crt&ca_sha256=<sha256>`. Escanearlo con la cámara del
celular (con la app instalada) abre la app, valida la URL y la CA, prueba el servidor y
navega **directo al login sin reiniciar**. También se puede escanear desde el botón
**"Escanear QR"** de `ServerConfigScreen` (usa `mobile_scanner ^7.5.0`, compatible con
Android 14).

La app descarga la CA por HTTP, verifica que el hash SHA-256 coincida con el QR y que el
host de `ca_url` sea el mismo del servidor. Si el certificado es público, el QR no trae
CA y la app usa las roots públicas. La CA **no** se agrega al almacén de usuario de
Android: se importa en el `SecurityContext` del proceso y se persiste en
`SharedPreferences` junto con la URL.

> El bloque **"Acceso desde app móvil"** está **colapsado por defecto**: hacer click para
> desplegar la URL y el QR. Si se abre la web como `https://anomalia.local`, el QR apuntará
> a ese FQDN; abrí siempre por IP para la prueba en el celular.

## 7. Probar SSO en el celular

El IdP de prueba se publica por defecto como `http://anomalia.local:8080`, que el celular
no resuelve. Para probar SSO hay que usar la **IP LAN** como issuer, de forma consistente
entre el navegador del celular y el backend.

1. Detener el IdP actual y levantarlo con el issuer en la IP LAN (script del repo
   [`anomalia-backend`](https://github.com/anomalia-io/anomalia-backend) → `scripts/oidc-test/run-test-idp.sh`):
   ```bash
   scripts/oidc-test/run-test-idp.sh --configure --groups viewer \
     --issuer http://<IP_LAN>:8080
   ```
   - `--issuer` (no `--port`) deja `issuer_url`/`discovery_url` en `<IP_LAN>`.
   - El puerto se publica en `0.0.0.0:8080`, así que el celular lo alcanza.
   - El backend (contenedor) debe poder llegar a `<IP_LAN>:8080` para discovery y
     token exchange.
2. Limpiar el provider anterior (`issuer_url=http://anomalia.local:8080`) para no dejar dos
   proveedores activos; `--configure` fija `default_oidc_provider_id` al nuevo.
3. Verificar que la redirect `anomalia://callback` esté permitida en el client del mock
   (está por defecto).
4. En el celular:
   - Configurar `https://<IP_LAN>/api/v1`.
   - Tocar **"Iniciar sesión con OIDC"** → se abre el navegador del celular.
   - Login: `test@anomalia.local` / `testpass`.
   - El IdP redirige a `anomalia://callback` → Android abre la app
     (intent-filter `anomalia://callback` en `android/app/src/main/AndroidManifest.xml`).
   - La app llama al backend → entrás a **Alertas**.

## 8. Resolución de problemas

- **No aparece el celular en `flutter devices`**: permisos USB/udev o cable "solo carga".
- **No conecta al backend**: firewall del host bloqueando `443` desde la LAN; verificar solo
  alcance con `curl -k https://<IP_LAN>/api/v1/settings/auth` desde otra máquina de la red
  (`-k` ignora la validación del certificado y no reemplaza confiar en la CA).
- **SSO abre el navegador pero no vuelve a la app**: el issuer debe ser la IP LAN (paso 7) y
  `anomalia://callback` debe estar en la allowlist del client.
- **Escanear el QR abre la app pero queda en la pantalla anterior**: verificar que el
  manifest tenga `flutter_deeplinking_enabled=false`; los links en caliente los maneja
  `app_links` vía `uriLinkStream` + `navigatorKey`, sin reiniciar.
- **El escáner abre la cámara pero no detecta (Android 14)**: usar `mobile_scanner ^7.5.0`
  (las versiones `5.x` fallan en Android 14 aunque la cámara se muestre).
- **El escáner no detecta en la primera apertura**: conceder el permiso de cámara cuando
  lo pida. El escáner se inicia solo al volver del diálogo y se reinicia al reanudar la
  app. Si se denegó, tocar **Reintentar** o habilitar la cámara en Ajustes.
- **La cámara del sistema tampoco lee el QR**: regenerar el QR desde una consola
  actualizada (300×300, corrección M y marco blanco de 20 px).
- **Login local devuelve 400 "Formato de email inválido"**: el usuario debe tener formato
  email (p. ej. `root@anomalia.local`); la app ahora lo valida antes de enviar.
- **Release no conecta**: TLS estricto. Escaneá un QR que incluya `ca_url`/`ca_sha256`,
  pegá el PEM manualmente, o usá un certificado público. La CA no se instala en Android;
  la app la importa en memoria. Verificá que el SAN del certificado cubra el host.
- **El QR falla con "host distinto"**: `ca_url` debe apuntar al mismo host que
  `base_url`; si abriste la web por otra IP/hostname, regenerá el QR desde esa misma URL.
- **El QR falla con hash inválido**: el `ca.crt` servido ya no coincide con el
  `ca_sha256` del QR; regenerá el QR o corregí el archivo de CA.

## 9. Referencias

- Flujo OIDC móvil: `specs/020-oidc-sso-integration.md`.
- App móvil: [flutter-app.md](flutter-app.md).
- IdP de prueba: `AGENTS.md` §2.6.
