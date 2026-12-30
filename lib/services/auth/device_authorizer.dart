/// Active RFC 8628 Device Authorization session returned by
/// `POST https://accounts.spotify.com/oauth2/device/authorize`.
class DeviceAuthorizationSession {
  final String deviceCode;
  final String userCode;
  final String verificationUri;
  final String verificationUriComplete;
  final DateTime expiresAt;
  final int intervalSeconds;

  const DeviceAuthorizationSession({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.verificationUriComplete,
    required this.expiresAt,
    required this.intervalSeconds,
  });

  factory DeviceAuthorizationSession.fromJson(Map<String, dynamic> json) {
    final deviceCode = json['device_code'] as String? ?? '';
    final userCode = json['user_code'] as String? ?? '';
    if (deviceCode.isEmpty || userCode.isEmpty) {
      throw StateError('Device authorization response missing code');
    }
    final uri =
        json['verification_uri'] as String? ?? 'https://spotify.com/pair';
    final expiresIn = (json['expires_in'] as num?)?.toInt() ?? 1800;
    final interval = (json['interval'] as num?)?.toInt() ?? 5;
    return DeviceAuthorizationSession(
      deviceCode: deviceCode,
      userCode: userCode,
      verificationUri: uri,
      verificationUriComplete:
          json['verification_uri_complete'] as String? ?? '$uri?code=$userCode',
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
      intervalSeconds: interval.clamp(2, 30),
    );
  }

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// Something the QR code page can authorize: it asks for a code, then waits
/// until the user has approved it on their phone.
abstract interface class DeviceAuthorizer {
  Future<DeviceAuthorizationSession> startDeviceAuthorization();

  /// Returns false when the code expired, was declined, or [isCancelled].
  Future<bool> pollDeviceAuthorization(
    DeviceAuthorizationSession session, {
    required bool Function() isCancelled,
  });
}
