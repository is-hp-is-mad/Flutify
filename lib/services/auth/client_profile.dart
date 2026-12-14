import 'auth_constants.dart';
import 'proto_codec.dart';

/// The client identity declared to Spotify.
///
/// The token, client-token and request headers must all belong to the same
/// client, otherwise internal APIs reject the request.
/// - [web]: the web player (open.spotify.com), the identity that owns the
///   signed-in state (tokens minted from sp_dc); all API requests use it.
/// - [desktop]: the Windows desktop client, now only used for the AP (access
///   point) protocol handshake.
enum SpotifyClientProfile {
  /// Windows desktop client (AP protocol handshake).
  desktop,

  /// Web player: the identity that owns tokens minted by the Web sign-in.
  web;

  String get clientId => switch (this) {
    desktop => SpotifyAuthConstants.desktopClientId,
    web => SpotifyAuthConstants.webClientId,
  };

  /// client_version in the client-token request.
  String get clientVersion => switch (this) {
    desktop => SpotifyAuthConstants.desktopVersion,
    web => SpotifyAuthConstants.webClientVersion,
  };

  String get userAgent => switch (this) {
    desktop => SpotifyAuthConstants.desktopUserAgent,
    web => SpotifyAuthConstants.webUserAgent,
  };

  /// Client headers sent with internal API calls (spclient / identity, etc.).
  /// Keys are lowercase so callers can override them easily.
  Map<String, String> get headers => switch (this) {
    desktop => const {
      'app-platform': SpotifyAuthConstants.desktopPlatform,
      'spotify-app-version': SpotifyAuthConstants.desktopVersion,
    },
    web => const {
      'app-platform': SpotifyAuthConstants.webPlatform,
      'spotify-app-version': SpotifyAuthConstants.webClientVersion,
      'origin': 'https://open.spotify.com',
      'referer': 'https://open.spotify.com/',
    },
  };

  /// js_sdk_data in the web player's client-token request (matches the
  /// web-player frontend: undefined fields are not sent). When
  /// [operatingSystem] is empty the local platform is used; the Connect
  /// player passes the platform it declares.
  Map<String, String> jsSdkData(String deviceId, {String? operatingSystem}) {
    final platform = operatingSystem == null
        ? SpotifyAuthConstants.jsSdkPlatform
        : SpotifyAuthConstants.jsSdkPlatformFor(operatingSystem);
    return {
      'device_brand': 'unknown',
      'device_model': 'unknown',
      'os': platform.os,
      'os_version': platform.osVersion,
      'device_id': deviceId,
      'device_type': platform.deviceType,
    };
  }

  /// AP keyexchange.proto BuildInfo; shares its version with the desktop
  /// HTTP profile.
  ProtoWriter apBuildInfo() => ProtoWriter()
    ..varintAlways(10, 0) // PRODUCT_CLIENT (proto2 required)
    ..varintAlways(20, 0) // PRODUCT_FLAG_NONE
    ..varintAlways(30, 0x27) // PLATFORM_WIN32_X86_64
    ..int64(40, int.parse(SpotifyAuthConstants.desktopBuildNumber));

  /// AP authentication.proto SystemInfo, using the same declared platform.
  /// The optional system_information_string does not send the app name or
  /// computer name.
  ProtoWriter apSystemInfo(String? deviceId) => ProtoWriter()
    ..varintAlways(10, 2) // CPU_X86_64
    ..varintAlways(60, 1) // OS_WINDOWS
    ..string(100, deviceId ?? '');
}
