import 'package:flutter/foundation.dart';

import '../../models/image.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';

/// Account credentials and a snapshot of saved items, obtained from a
/// separate WebView session.
class BackupAccountSnapshot {
  /// Spotify's unique username ID (canonical username).
  final String id;

  /// The account's unique email (shown as the primary identifier when the
  /// API returns it).
  final String email;

  /// Account display name (may collide with other accounts; for display
  /// only, never used as a key).
  final String displayName;
  final String avatarUrl;
  final List<SpotifyTrack> likedTracks;
  final List<SpotifyPlaylist> playlists;

  const BackupAccountSnapshot({
    required this.id,
    required this.displayName,
    this.email = '',
    this.avatarUrl = '',
    this.likedTracks = const [],
    this.playlists = const [],
  });

  /// Unique account identifier: the email when available, otherwise
  /// Spotify's unique username ID.
  String get uniqueId {
    final mail = email.trim();
    if (mail.isNotEmpty) return mail;
    return id.trim();
  }
}

/// Session info captured from a separate WebView sign-in.
class BackupSessionCredentials {
  final String spDc;
  final String accessToken;
  final String clientToken;
  final String userId;
  final String email;
  final String displayName;
  final String avatarUrl;
  final String profileDir;

  const BackupSessionCredentials({
    required this.spDc,
    this.accessToken = '',
    this.clientToken = '',
    this.userId = '',
    this.email = '',
    this.displayName = '',
    this.avatarUrl = '',
    this.profileDir = '',
  });
}

typedef BackupRemoteFetcher =
    Future<BackupAccountSnapshot> Function(String spDc);

/// Reads one playlist with all its tracks; null (or an exception) when it
/// can't be read in full.
typedef BackupPlaylistReader =
    Future<SpotifyPlaylist?> Function(SpotifyPlaylist playlist);

/// On-disk snapshot of a single backed-up account.
///
/// - Both the key and the display use the unique account identifier
///   ([uniqueId]: the email [email] first, then the Spotify unique username
///   [id]), so accounts never collide or overwrite each other even if their
///   display names ([displayName]) are identical.
/// - Each account has its own [likedSongsPlaylist]
///   (`id: 'backup_liked_<uniqueId>'`); tapping it shows that account's own
///   liked songs (it does not jump to the signed-in account's liked songs),
///   and some of those songs can be selected and merged into this account in
///   one go.
/// - Playlists keep their real Spotify playlist IDs (matching the share link
///   `https://open.spotify.com/playlist/{id}`).
@immutable
class BackupAccount {
  static const String localAccountFallbackId = 'local_current_account';
  static const String backupLikedPrefix = 'backup_liked_';

  /// Spotify's unique username ID (canonical username).
  final String id;

  /// The account's unique email (e.g. `user@example.com`).
  final String email;

  /// Account display name (may repeat; not a unique key).
  final String displayName;
  final String avatarUrl;

  /// `sp_dc` captured by a separate WebView sign-in (empty for the account
  /// currently signed in on this device, which reads the local library
  /// directly).
  final String spDc;

  /// The separate WebView page's own session `accessToken`.
  final String accessToken;

  /// The separate WebView page's own `client-token`.
  final String clientToken;

  /// Name of the separate WebView profile directory (isolates cookies /
  /// storage between accounts).
  final String profileDir;

  /// Whether this is the account currently signed in on this device.
  final bool isCurrentAccount;

  /// Whether one-click sync to this account includes this account's
  /// backed-up playlists and liked songs.
  final bool syncToLocal;

  final DateTime? lastBackupAt;

  /// When a full update last went through this account's playlists (public or
  /// not, tracks). [lastBackupAt] can't tell: for the signed-in account it
  /// also moves with every change in the library.
  final DateTime? playlistsUpdatedAt;
  final List<SpotifyTrack> likedTracks;
  final List<SpotifyPlaylist> playlists;

  const BackupAccount({
    required this.id,
    required this.displayName,
    this.email = '',
    this.avatarUrl = '',
    this.spDc = '',
    this.accessToken = '',
    this.clientToken = '',
    this.profileDir = '',
    this.isCurrentAccount = false,
    this.syncToLocal = true,
    this.lastBackupAt,
    this.playlistsUpdatedAt,
    this.likedTracks = const [],
    this.playlists = const [],
  });

  /// Unique account identifier: the email [email] when available, otherwise
  /// the Spotify unique username [id].
  String get uniqueId {
    final mail = email.trim();
    if (mail.isNotEmpty) return mail;
    return id.trim();
  }

  /// Display title: based on the unique identifier (when the display name
  /// differs from it, shows "unique identifier (display name)"), so accounts
  /// with the same name are never confused in the UI or in synced playlists.
  String get title {
    final uid = uniqueId;
    final name = displayName.trim();
    if (uid.isNotEmpty && name.isNotEmpty && name != uid) {
      return '$uid（$name）';
    }
    return uid.isNotEmpty ? uid : name;
  }

  /// This account's own "Liked Songs" playlist: uses the dedicated
  /// `backup_liked_<uniqueId>` as its ID so the detail page shows this
  /// account's [likedTracks] directly.
  SpotifyPlaylist get likedSongsPlaylist => SpotifyPlaylist(
    id: '$backupLikedPrefix$uniqueId',
    name: '$title · 已点赞的歌曲',
    uri: 'spotify:playlist:$backupLikedPrefix$uniqueId',
    ownerName: title,
    images: const [
      SpotifyImage(url: 'https://misc.scdn.co/liked-songs/liked-songs-640.png'),
    ],
    tracks: likedTracks,
    totalTracks: likedTracks.length,
    primaryColor: '#450af5',
  );

  /// All backup entries under this account (its own "Liked Songs" + its
  /// saved playlists).
  List<SpotifyPlaylist> get backedUpPlaylists => [
    if (likedTracks.isNotEmpty) likedSongsPlaylist,
    for (final p in playlists)
      p.copyWith(
        ownerName: p.ownerName.isNotEmpty && p.ownerName != 'Spotify'
            ? p.ownerName
            : title,
        totalTracks: p.tracks.isNotEmpty ? p.tracks.length : p.totalTracks,
      ),
  ];

  /// Whether two account records belong to the same Spotify account
  /// (compared by unique ID or unique email, never by display name).
  bool matchesIdentity({required String otherId, required String otherEmail}) {
    final aId = id.trim();
    final bId = otherId.trim();
    if (aId.isNotEmpty && bId.isNotEmpty && aId == bId) return true;
    final aMail = email.trim().toLowerCase();
    final bMail = otherEmail.trim().toLowerCase();
    if (aMail.isNotEmpty && bMail.isNotEmpty && aMail == bMail) return true;
    return false;
  }

  BackupAccount copyWith({
    String? id,
    String? email,
    String? displayName,
    String? avatarUrl,
    String? spDc,
    String? accessToken,
    String? clientToken,
    String? profileDir,
    bool? isCurrentAccount,
    bool? syncToLocal,
    DateTime? lastBackupAt,
    DateTime? playlistsUpdatedAt,
    List<SpotifyTrack>? likedTracks,
    List<SpotifyPlaylist>? playlists,
  }) {
    return BackupAccount(
      id: id ?? this.id,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      spDc: spDc ?? this.spDc,
      accessToken: accessToken ?? this.accessToken,
      clientToken: clientToken ?? this.clientToken,
      profileDir: profileDir ?? this.profileDir,
      isCurrentAccount: isCurrentAccount ?? this.isCurrentAccount,
      syncToLocal: syncToLocal ?? this.syncToLocal,
      lastBackupAt: lastBackupAt ?? this.lastBackupAt,
      playlistsUpdatedAt: playlistsUpdatedAt ?? this.playlistsUpdatedAt,
      likedTracks: likedTracks ?? this.likedTracks,
      playlists: playlists ?? this.playlists,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'displayName': displayName,
    'avatarUrl': avatarUrl,
    'spDc': spDc,
    'accessToken': accessToken,
    'clientToken': clientToken,
    'profileDir': profileDir,
    'isCurrentAccount': isCurrentAccount,
    'syncToLocal': syncToLocal,
    'lastBackupAt': lastBackupAt?.toIso8601String(),
    'playlistsUpdatedAt': playlistsUpdatedAt?.toIso8601String(),
    'likedTracks': [for (final t in likedTracks) t.toJson()],
    'playlists': [for (final p in playlists) p.toJson()],
  };

  static String _normalizePlaylistId(String rawId) {
    if (!rawId.startsWith('backup_')) return rawId;
    final rest = rawId.substring('backup_'.length);
    final lastUnderscore = rest.lastIndexOf('_');
    if (lastUnderscore <= 0 || lastUnderscore + 1 >= rest.length) return rawId;
    return rest.substring(lastUnderscore + 1);
  }

  factory BackupAccount.fromJson(Map<String, dynamic> json) {
    final rawLiked = json['likedTracks'];
    final rawPlaylists = json['playlists'];
    DateTime? time(Object? raw) =>
        raw is String ? DateTime.tryParse(raw) : null;
    final playlists = rawPlaylists is List
        ? rawPlaylists
              .whereType<Map<String, dynamic>>()
              .map(SpotifyPlaylist.fromJson)
              .where(
                (p) =>
                    !p.id.endsWith('_liked') &&
                    !p.id.startsWith(backupLikedPrefix),
              )
              .map((p) {
                final cleanId = _normalizePlaylistId(p.id);
                return cleanId == p.id
                    ? p
                    : p.copyWith(id: cleanId, uri: 'spotify:playlist:$cleanId');
              })
              .toList()
        : const <SpotifyPlaylist>[];
    return BackupAccount(
      id: json['id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      displayName: json['displayName'] as String? ?? '',
      avatarUrl: json['avatarUrl'] as String? ?? '',
      spDc: json['spDc'] as String? ?? '',
      accessToken: json['accessToken'] as String? ?? '',
      clientToken: json['clientToken'] as String? ?? '',
      profileDir: json['profileDir'] as String? ?? '',
      isCurrentAccount: json['isCurrentAccount'] as bool? ?? false,
      syncToLocal: json['syncToLocal'] as bool? ?? true,
      lastBackupAt: time(json['lastBackupAt']),
      playlistsUpdatedAt: time(json['playlistsUpdatedAt']),
      likedTracks: rawLiked is List
          ? rawLiked
                .whereType<Map<String, dynamic>>()
                .map(SpotifyTrack.fromJson)
                .toList()
          : const [],
      playlists: playlists,
    );
  }
}

/// Stats for a one-click sync / import of a backup into the current account.
@immutable
class BackupSyncResult {
  final int addedLikedTracks;
  final int syncedPlaylists;

  const BackupSyncResult({
    required this.addedLikedTracks,
    required this.syncedPlaylists,
  });
}
