/// FairPlay (FPS) helpers: converts Widevine-shaped playback assets into the
/// FairPlay form that WKWebView EME can consume.
///
/// Endpoints and protocol details follow the Spotify Web Player's
/// (vendor~web-player) EME client, calibrated against the live API (2026-10,
/// see "macOS support" in docs/DEVELOPMENT.md):
/// - keySystem: hls.js 1.5.x internally maps
///   `com.apple.streamingkeydelivery → com.apple.fps` (the melody
///   license_url API identifies it as `com.apple.fps.1_0`);
/// - Certificate: GET
///   `https://<host>/fairplay-license/v1/application-certificate` (with
///   auth);
/// - License: POST
///   `https://<host>/fairplay-license/v1/audio/license?assetId=hex`; the
///   request body is the CDM's SPC as is, and the HTTP 200 response body is
///   the CKC (fed back to session.update as is);
/// - **content ID = the audio file's file_id (bare 40 hex digits, without
///   the skd:// scheme)**: sneaktables `?drm=FAIRPLAY` emits the URI as
///   `skd:///fairplay-license/v1/audio/license/<file_id>`, and `?drm=4`
///   emits `KEYID=<file_id>`; in testing only a content ID in the bare
///   file_id form gets a 200 CKC, while SPCs with the skd:// prefix / a
///   truncated KID / any other derived id all get 500.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';

/// The keySystem string hls.js 1.5.x uses for FairPlay (not
/// `com.apple.fps.1_0`).
const String fairPlayKeySystem = 'com.apple.fps';

/// KEYFORMAT identifier for FairPlay playlist KEY lines.
const String fairPlayKeyFormat = 'com.apple.streamingkeydelivery';

/// FairPlay license endpoint (`?assetId=hex` is literal: it tells the server
/// the assetId in the SPC is hex-encoded).
Uri fairPlayLicenseUri(String host) =>
    Uri.parse('https://$host/fairplay-license/v1/audio/license?assetId=hex');

/// FairPlay application-certificate endpoint (the raw bytes fed to
/// setServerCertificate).
Uri fairPlayCertUri(String host) =>
    Uri.parse('https://$host/fairplay-license/v1/application-certificate');

/// Builds a FairPlay-form EXT-X-KEY line from a file_id.
///
/// The playlist URI must carry the `skd://` scheme (hls.js stores it in URI
/// form, and KEYFORMAT already declares streamingkeydelivery); the JS-side
/// generateRequest filter strips the scheme from the initData fed to the CDM,
/// leaving only the bare file_id (see the fpsDrmSystems comment in
/// eme_player.dart).
String fairPlayKeyLine(String fileIdHex) =>
    '#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://$fileIdHex",'
    'KEYFORMATVERSIONS="1",KEYFORMAT="$fairPlayKeyFormat"';

/// Test injection: when non-null, overrides the platform check (see
/// [useFairPlay]).
@visibleForTesting
bool? debugUseFairPlayOverride;

/// Whether EME on the current platform uses FairPlay (the single source of
/// truth).
///
/// On both macOS and iOS, EME runs in WKWebView: WebKit only has FairPlay,
/// no Widevine; Windows (WebView2) uses Widevine, and Android uses the native
/// ExoPlayer Widevine engine (not this page).
/// File selection (cbcs), license endpoints, the page keySystem and error
/// messages must all use the same check, or the endpoints won't match the
/// CDM. Everything calls this; don't write `Platform.isMacOS` directly
/// again.
bool get useFairPlay =>
    debugUseFairPlayOverride ?? (Platform.isMacOS || Platform.isIOS);
