# Releases y APK

Las versiones de Android se publican como **GitHub Releases** en
[`anomalia-mobile/releases`](https://github.com/anomalia-io/anomalia-mobile/releases).

## Descargar el APK

1. Entrá a [Releases](https://github.com/anomalia-io/anomalia-mobile/releases) y elegí la última.
2. Descargá `anomalia.apk` y `checksums.txt`.
3. Verificá la integridad:

   ```bash
   sha256sum -c checksums.txt
   ```

4. Instalá el APK en el celular (permití "instalar apps de origen desconocido" si hace falta).

> La app arranca sin servidor configurado: ingresá la URL de tu gateway (o escaneá el QR de la
> consola web) en la pantalla de configuración. En el celular usá la IP LAN del gateway (o el
> hostname provisto con `--hostname`), no `anomalia.local` salvo que resuelva en tu red. Si el
> deployment usa CA privada (autofirmada o provista), el QR incluye `ca_url` y `ca_sha256`:
> la app descarga y verifica la CA, la importa en memoria y la usa para TLS, sin
> instalarla en Android. Si el certificado es público, el QR no trae CA.

## Firma de release

Desde la **1.1.0**, `android/app/build.gradle.kts` lee `android/key.properties` y configura
`signingConfigs.release` con `keyAlias`, `keyPassword`, `storeFile` y `storePassword`. El tipo
`release` usa esa configuración; si el archivo no existe los builds **debug** siguen funcionando,
pero un build **release** falla con un mensaje claro. El workflow decodifica el keystore desde
`RELEASE_KEYSTORE`, verifica que `android/app/release-keystore.jks` exista y no esté vacío, y
después de compilar ejecuta:

```bash
apksigner verify --print-certs anomalia.apk
```

Para publicar releases hay que configurar **cuatro secrets** en GitHub:
`RELEASE_KEYSTORE` (base64 del `.jks`), `RELEASE_STORE_PASSWORD`, `RELEASE_KEY_PASSWORD` y
`RELEASE_KEY_ALIAS`. No se crean automáticamente.

La versión **1.0.0** se publicó firmada con la clave de **debug**, por lo que Android no permite
actualizarla in-place con una clave distinta: hay que **desinstalar** la 1.0.0 antes de instalar
la 1.1.1 o posterior.

> La **1.1.0** fue retirada por un problema de arranque del escáner QR en la primera apertura.
> La **1.1.1** la reemplaza y se actualiza in-place (misma clave de release).

Para inspeccionar la firma del artefacto:

```bash
# Requiere Android SDK build-tools
apksigner verify --print-certs anomalia.apk
```

## Compilar tu propio APK

Toolchain: Flutter 3.47.2, Dart `^3.13.2`.

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test --dart-define=FLUTTER_TEST=true
flutter build apk --release
# salida: build/app/outputs/flutter-apk/app-release.apk
```

Para builds de desarrollo/pruebas (no requieren keystore):

```bash
flutter build apk --debug
```

Para un release local, creá `android/key.properties` apuntando a tu keystore:

```properties
storePassword=...
keyPassword=...
keyAlias=...
storeFile=/ruta/absoluta/a/release-keystore.jks
```

No hay flujo de `flutter build ios --release`: iOS no tiene `GoogleService-Info.plist` ni setup de
Firebase, y no está listo para producción.

Guía de instalación y prueba en un celular real: [testing-on-device.md](testing-on-device.md).

## Publicar un release (mantenedor)

El workflow `.github/workflows/release.yml` se dispara al pushear un tag `v*`:

```bash
git tag v1.1.1
git push origin v1.1.1
```

El workflow espera los secrets `RELEASE_KEYSTORE` (base64 del `.jks`), `RELEASE_STORE_PASSWORD`,
`RELEASE_KEY_PASSWORD` y `RELEASE_KEY_ALIAS`, compila, renombra el artefacto a `anomalia.apk`,
verifica la firma con `apksigner verify --print-certs`, genera `checksums.txt` y crea el Release
con notas y los assets adjuntos.
