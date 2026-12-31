import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../storage/auth_session_store.dart';
import 'client_profile.dart';
import 'session_http_client.dart';

enum CatalogRequest { playlist, search, lyrics }

enum CatalogIdentity { desktop, web, unverified }

typedef CatalogObservation = ({
  CatalogIdentity identity,
  int? status,
  DateTime time,
});

/// Compare credentials at send time in memory and keep only
/// the latest result per category. Never store URLs, headers or payloads.
class CatalogDiagnostics extends http.BaseClient {
  CatalogDiagnostics(this._inner);

  final SessionHttpClient _inner;
  final changes = ValueNotifier(0);
  final _last = <CatalogRequest, CatalogObservation>{};
  int? _epoch;

  CatalogObservation? last(CatalogRequest kind) =>
      _epoch == _inner.auth.sessionEpoch ? _last[kind] : null;

  static CatalogRequest? _kind(http.BaseRequest request) {
    final url = request.url;
    if (url.scheme != 'https') return null;
    if (url.host == 'spclient.wg.spotify.com') {
      if (url.path.startsWith('/playlist/v2/')) return CatalogRequest.playlist;
      if (url.path.startsWith('/color-lyrics/')) return CatalogRequest.lyrics;
    }
    if (url.host == 'api-partner.spotify.com' &&
        url.path == '/pathfinder/v2/query' &&
        request is http.Request) {
      try {
        final body = jsonDecode(request.body);
        if (body is Map) {
          return switch (body['operationName']) {
            'searchDesktop' => CatalogRequest.search,
            'editablePlaylists' || 'addToPlaylist' => CatalogRequest.playlist,
            _ => null,
          };
        }
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  static CatalogIdentity _identity(
    Map<String, String> headers,
    AuthSessionStore auth,
  ) {
    bool matches(SpotifyClientProfile profile, String access, String client) =>
        access.isNotEmpty &&
        client.isNotEmpty &&
        headers['authorization'] == 'Bearer $access' &&
        headers['client-token'] == client &&
        headers['user-agent'] == profile.userAgent &&
        profile.headers.entries.every((e) => headers[e.key] == e.value);
    if (auth.isDesktopSession &&
        matches(
          SpotifyClientProfile.desktop,
          auth.accessToken,
          auth.clientToken,
        )) {
      return CatalogIdentity.desktop;
    }
    if (auth.username.isNotEmpty &&
        auth.desktopOAuthOwner == auth.username &&
        matches(
          SpotifyClientProfile.desktop,
          auth.playPlayAccessToken,
          auth.playPlayClientToken,
        )) {
      return CatalogIdentity.desktop;
    }
    if (matches(SpotifyClientProfile.web, auth.accessToken, auth.clientToken)) {
      return CatalogIdentity.web;
    }
    return CatalogIdentity.unverified;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final kind = _kind(request);
    if (kind == null) return _inner.send(request);
    final epoch = _inner.auth.sessionEpoch;
    final identity = _identity(request.headers, _inner.auth);
    int? status;
    try {
      final response = await _inner.send(request);
      status = response.statusCode;
      return response;
    } finally {
      if (epoch == _inner.auth.sessionEpoch) {
        if (_epoch != epoch) _last.clear();
        _epoch = epoch;
        _last[kind] = (
          identity: identity,
          status: status,
          time: DateTime.now(),
        );
        changes.value++;
      }
    }
  }

  @override
  void close() {
    _inner.close();
    changes.dispose();
  }
}
