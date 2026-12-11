# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.1.0] - 2026-12-07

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
