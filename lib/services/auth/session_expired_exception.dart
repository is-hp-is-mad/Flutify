/// The sign-in is no longer valid: the Web session (`sp_dc`) was revoked by
/// the server, or it is a desktop authorization session left over from an
/// older version that is no longer supported. The only fix is to sign in
/// again.
class SessionExpiredException implements Exception {
  final String message;

  const SessionExpiredException([this.message = '登录已过期，请重新登录']);

  @override
  String toString() => message;
}
