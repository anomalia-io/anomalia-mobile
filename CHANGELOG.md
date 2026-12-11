# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.1.1] - 2026-12-10

### Fixed
- El escáner QR inicia después del primer frame y se reinicia al reanudar la app,
  para que el permiso de cámara funcione en la primera apertura.
- El escáner se detiene y reanuda con el ciclo de vida; **Reintentar** reutiliza el
  mismo flujo de arranque.
- Compatibilidad con el QR de la consola web (300×300, corrección M y marco blanco)
  para que lo lean tanto el escáner interno como la cámara del sistema.

### Changed
- La 1.1.0 fue retirada; usar 1.1.1 o posterior. La actualización desde 1.1.0 es
  in-place porque comparte la misma clave de release.

## [1.1.0] - 2026-12-07 [YANKED]

> Reemplazada por 1.1.1: el escáner QR podía fallar en la primera apertura.

### Added
- New brand logo and Android launcher icons.
- Server, login and QR configuration flow: the web QR can carry the gateway URL,
  the CA download URL and its SHA-256 fingerprint.
- Self-signed CA trust by QR: the app downloads the CA, verifies the fingerprint,
  imports it into the runtime TLS context and persists it with the server URL.
- Optional manual CA PEM fallback in the server configuration screen.
- Release APK signing with a dedicated keystore instead of the debug key.

### Changed
- Public certificates no longer require a CA in the QR; the app uses the public
  roots directly.
- Debug builds keep accepting self-signed certificates for local development.
- Documentation for mobile setup, QR/CA trust and release signing.

### Fixed
- Release builds now verify the gateway against the CA imported from the QR,
  without relying on a CA installed in the Android user store.

## [0.1.0] - 2026-10-20

### Added
- Initial import from the `anomalia-project` monorepo.
