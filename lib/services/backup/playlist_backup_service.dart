import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../core/rust_core.dart';
import '../../models/app_preferences.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../spotify_api_service.dart';
import '../storage/auth_session_store.dart';
import '../storage/library_cache_store.dart';
import '../storage/preferences_store.dart';
import 'backup_models.dart';
import 'backup_ports.dart';
import 'public_playlist_checker.dart';
import 'sp_dc_backup_fetcher.dart';

export 'backup_models.dart';
export 'sp_dc_backup_fetcher.dart';

/// Playlist backup service:
/// - Shows each backup account's own "Liked Songs"
///   (`backup_liked_<uniqueId>`) and saved playlists.
/// - When importing / syncing "Liked Songs", the songs are **merged** into
///   the current account's Liked Songs.
/// - For both backed-up songs and playlists, a subset can be selected and
///   imported into the current account in one go.
/// - Every full update also asks Spotify, without any account, which of the
///   playlists are public ([SpotifyPlaylist.publicAccess]), and reads the
///   tracks of the playlists that came without them. Saved tracks are kept
///   when a playlist can't be read any more.
class PlaylistBackupService extends ChangeNotifier {
  static const int minIntervalMinutes = AppPreferences.minBackupIntervalMinutes;
  static const int defaultIntervalMinutes =
      AppPreferences.defaultBackupIntervalMinutes;
  static const List<int> intervalOptionsMinutes =
      AppPreferences.backupIntervalOptions;

  final AuthSessionStore _auth;
  final PreferencesStore _prefsStore;
  final LibraryCacheStore _libraryCache;
  final BackupLibraryPort? _library;
  final BackupPreferencesPort? _preferences;
  final SpotifyApiService? _apiService;
  final BackupRemoteFetcher? _customRemoteFetcher;
  final PublicPlaylistChecker? _publicChecker;
  final Duration _requestGap;
  final SpDcBackupFetcher _sessionFetcher;
  final File? _diskFile;

  /// Backup file in production (in the app data directory, set by main at
  /// startup); when unset in tests, only SharedPreferences is used.
  static File? defaultDiskFile;
  final DateTime Function() _now;
  final bool _enablePeriodicTimer;

  List<BackupAccount> _accounts = const [];
  bool _enabled = false;
  bool _autoCurrentAccount = true;
  int _intervalMinutes = defaultIntervalMinutes;
  int _activeBackupCount = 0;
  bool _runningAllBackups = false;
  BackupFailure? _lastFailure;
  Timer? _timer;
  Timer? _overdueTimer;
  bool _disposed = false;

  /// A full update that is overdue starts this long after launch, once the
  /// library has had time to load.
  static const Duration overdueDelay = Duration(minutes: 1);

  /// Playlists read one by one per full update; with more than this, the rest
  /// take their turn at the next updates.
  static const int maxReadsPerUpdate = 60;

  /// This many requests in a row without an answer mean offline or rate
  /// limited: the rest waits for the next update.
  static const int maxFailuresInRow = 4;

  /// When a playlist was last asked about and last read since launch, so that
  /// every one gets its turn even when an update stops early.
  final Map<String, DateTime> _checkedAt = {};
  final Map<String, DateTime> _readAt = {};

  /// Playlist updates run one after another.
  Future<void> _playlistUpdates = Future.value();

  /// Remembers the local saved-item references last written to disk, so the
  /// backup is rewritten immediately only when they actually change.
  List<SpotifyTrack>? _lastLocalLiked;
  List<SpotifyPlaylist>? _lastLocalPlaylists;

  PlaylistBackupService(
    this._auth,
    this._prefsStore,
    this._libraryCache, {
    this._library,
    this._preferences,
    SpotifyApiService? apiService,
    BackupRemoteFetcher? remoteFetcher,
    PublicPlaylistChecker? publicChecker,
    this._requestGap = const Duration(milliseconds: 250),
    SpDcBackupFetcher? sessionFetcher,
    File? diskFile,
    DateTime Function()? now,
    bool? enablePeriodicTimer,
  }) : _apiService = apiService,
       _customRemoteFetcher = remoteFetcher,
       _publicChecker =
           publicChecker ??
           (Platform.environment.containsKey('FLUTTER_TEST')
               ? null
               : PublicPlaylistChecker()),
       _sessionFetcher =
           sessionFetcher ?? SpDcBackupFetcher(apiService: apiService),
       _diskFile = diskFile ?? defaultDiskFile,
       _now = now ?? DateTime.now,
       _enablePeriodicTimer =
           enablePeriodicTimer ??
           !Platform.environment.containsKey('FLUTTER_TEST') {
    _loadFromDisk();
    final prefs =
        _preferences?.prefs ??
        AppPreferences.decode(_prefsStore.preferencesJson);
    _enabled = prefs.backupEnabled;
    _autoCurrentAccount = prefs.backupAutoCurrentAccount;
    _intervalMinutes = max(minIntervalMinutes, prefs.backupIntervalMinutes);

    _library?.addListener(_onLibraryChanged);
    _preferences?.addListener(_onPreferencesChanged);
    _rescheduleTimer();
    if (!_loading) _afterLoad();
  }

  void _afterLoad() {
    if (_enabled && _autoCurrentAccount) {
      _backupCurrentAccountImmediate();
    }
    if (_enabled && _apiService != null) {
      unawaited(_hydrateIncompleteAccounts());
    }
  }

  List<BackupAccount> get accounts => _accounts;
  bool get enabled => _enabled;
  bool get autoCurrentAccount => _autoCurrentAccount;
  int get intervalMinutes => _intervalMinutes;
  Duration get effectiveInterval =>
      Duration(minutes: max(minIntervalMinutes, _intervalMinutes));
  bool get isBackingUp => _activeBackupCount > 0;

  /// A full update is running. It goes on after [isBackingUp] ends, playlist
  /// by playlist, and importing or adding an account is fine meanwhile.
  bool get isUpdatingAll => _runningAllBackups;
  String? get lastError => _lastFailure?.message;

  /// Structured reason matching [lastError]; the UI shows a localized
  /// message based on it.
  BackupFailure? get lastFailure => _lastFailure;

  /// "Liked Songs" merged across all backup accounts (deduplicated by track
  /// ID).
  List<SpotifyTrack> get mergedLikedTracks {
    final seen = <String>{};
    final merged = <SpotifyTrack>[];
    for (final account in _accounts) {
      for (final track in account.likedTracks) {
        final key = track.id.isNotEmpty ? track.id : track.uri;
        if (key.isEmpty || seen.add(key)) {
          merged.add(track);
        }
      }
    }
    return merged;
  }

  /// Whether the given playlist ID is the virtual "liked songs of an external
  /// backup account" playlist (excluding the account currently signed in on
  /// this device).
  bool isExternalBackupLikedPlaylist(String playlistId) {
    if (!playlistId.startsWith(BackupAccount.backupLikedPrefix)) return false;
    final uid = playlistId.substring(BackupAccount.backupLikedPrefix.length);
    return _accounts.any((a) => !a.isCurrentAccount && a.uniqueId == uid);
  }

  /// Summary of the backed-up playlists on disk:
  /// - Includes each account's own "Liked Songs"
  ///   (`backup_liked_<uniqueId>`; tapping it shows that account's own liked
  ///   songs).
  /// - Includes each account's saved playlists (when different accounts have
  ///   overlapping playlists with the same ID or name, their tracks are
  ///   merged automatically; public playlists only by ID, see
  ///   [BackupLibraryPort.isSamePlaylist]).
  List<SpotifyPlaylist> get allBackedUpPlaylists {
    final likedPlaylists = <SpotifyPlaylist>[];
    final seenLikedIds = <String>{};
    final mergedPlaylists = <SpotifyPlaylist>[];

    // The signed-in account's own playlists are already in the library;
    // importing them into itself makes no sense.
    for (final account in visibleAccounts) {
      if (account.likedTracks.isNotEmpty) {
        final likedPl = account.likedSongsPlaylist;
        if (seenLikedIds.add(likedPl.id)) {
          likedPlaylists.add(likedPl);
        }
      }
      for (final p in account.playlists) {
        if (p.id.isEmpty) continue;
        final normalized = p.copyWith(
          ownerName: p.ownerName.isNotEmpty && p.ownerName != 'Spotify'
              ? p.ownerName
              : account.title,
          totalTracks: p.tracks.isNotEmpty ? p.tracks.length : p.totalTracks,
        );
        final existingIdx = mergedPlaylists.indexWhere(
          (existing) => BackupLibraryPort.isSamePlaylist(existing, normalized),
        );
        if (existingIdx >= 0) {
          mergedPlaylists[existingIdx] = BackupLibraryPort.mergePlaylists(
            mergedPlaylists[existingIdx],
            normalized,
          );
        } else {
          mergedPlaylists.add(normalized);
        }
      }
    }
    return [...likedPlaylists, ...mergedPlaylists];
  }

  void clearError() {
    if (_lastFailure == null) return;
    _lastFailure = null;
    _notify();
  }

  /// Updates the backup toggle and frequency settings (can also be called
  /// directly in tests or when no PreferencesProvider is attached).
  void configure({
    bool? enabled,
    bool? autoCurrentAccount,
    int? intervalMinutes,
  }) {
    final prevEnabled = _enabled;
    final prevAuto = _autoCurrentAccount;
    final prevInterval = _intervalMinutes;

    if (enabled != null) _enabled = enabled;
    if (autoCurrentAccount != null) _autoCurrentAccount = autoCurrentAccount;
    if (intervalMinutes != null) {
      _intervalMinutes = max(minIntervalMinutes, intervalMinutes);
    }

    if (prevEnabled != _enabled || prevInterval != _intervalMinutes) {
      _rescheduleTimer();
    }
    if (_enabled && _autoCurrentAccount && (!prevEnabled || !prevAuto)) {
      _backupCurrentAccountImmediate();
    } else {
      _notify();
    }
  }

  void _onPreferencesChanged() {
    final prefs = _preferences?.prefs;
    if (prefs == null) return;
    configure(
      enabled: prefs.backupEnabled,
      autoCurrentAccount: prefs.backupAutoCurrentAccount,
      intervalMinutes: prefs.backupIntervalMinutes,
    );
  }

  /// Whenever the local account's saved songs or playlists are added,
  /// removed or changed, write to disk immediately instead of waiting for
  /// the periodic poll.
  void _onLibraryChanged() {
    if (!_enabled || !_autoCurrentAccount) return;
    final library = _library;
    if (library == null) return;
    if (identical(library.likedTracks, _lastLocalLiked) &&
        identical(library.playlists, _lastLocalPlaylists)) {
      return;
    }
    _backupCurrentAccountImmediate();
  }

  void _backupCurrentAccountImmediate() {
    final library = _library;
    // Runs again once the saved backup is there
    if (library == null || _loading) return;
    // Only write when it really is this account and the library has finished
    // loading:
    // - Signed out / just signed out: the library was cleared, and empty data
    //   must not overwrite the backup.
    // - Loading / username not resolved yet: the data may be leftovers from
    //   the previous account or incomplete.
    if (!_auth.isLoggedIn || library.isLoading) return;
    final id = _auth.username.trim();
    if (id.isEmpty) return;
    // The library data must belong to this account: on an account switch the
    // library is cleared first and only marked as owned once the new data is
    // fetched, so nothing triggered in between (timer, settings change) may
    // write empty data or the previous account's data as this account's
    // backup.
    if (_libraryCache.libraryAccount != id) return;
    // After a failed read the library may be empty or incomplete: wait for
    // the next successful read before backing up, and do not overwrite an
    // existing complete backup.
    if (library.loadError != null) return;

    final liked = library.likedTracks;
    final playlists = library.playlists
        .where(
          (p) =>
              !p.id.endsWith('_liked') &&
              !p.id.startsWith(BackupAccount.backupLikedPrefix),
        )
        .toList();
    _lastLocalLiked = liked;
    _lastLocalPlaylists = library.playlists;

    final email = _auth.email.trim();
    final displayName = _auth.displayName.trim().isNotEmpty
        ? _auth.displayName.trim()
        : (email.isNotEmpty ? email : id);

    bool isSelf(BackupAccount a) =>
        a.id == id || (email.isNotEmpty && a.email.trim() == email);

    // Account switched: the previously signed-in account's backup is kept as
    // a "previously signed-in account" and shown in settings.
    var accounts = [
      for (final a in _accounts)
        if (a.isCurrentAccount && !isSelf(a))
          a.copyWith(isCurrentAccount: false)
        else
          a,
    ];
    // The same account was previously an external account / signed in
    // before: merge it into the current account's entry with no duplicates.
    final existingIndex = accounts.indexWhere(isSelf);
    final existing = existingIndex >= 0 ? accounts[existingIndex] : null;
    final updated = BackupAccount(
      id: id,
      email: email,
      displayName: displayName,
      avatarUrl: _auth.avatarUrl,
      isCurrentAccount: true,
      syncToLocal: existing?.syncToLocal ?? true,
      lastBackupAt: _now(),
      playlistsUpdatedAt: existing?.playlistsUpdatedAt,
      likedTracks: List.unmodifiable(liked),
      playlists: _keepSaved(
        playlists,
        existing?.playlists ?? const [],
        // The library's copy of an imported playlist stays as it was at the
        // import; once the real one has been read, the backup is newer
        keepTracks: _readAt.containsKey,
      ),
    );
    accounts = [
      for (var i = 0; i < accounts.length; i++)
        if (i != existingIndex) accounts[i],
    ];
    _accounts = List.unmodifiable([updated, ...accounts]);
    _persistToDisk();
    _notify();
  }

  /// Puts what is already saved into a newer playlist list: the public mark,
  /// and whatever the newer entry lacks. The library lists the account's
  /// playlists without tracks, and a playlist that its owner made private or
  /// deleted comes back without a name or tracks, so an empty value never
  /// replaces a saved one.
  static List<SpotifyPlaylist> _keepSaved(
    List<SpotifyPlaylist> next,
    List<SpotifyPlaylist> saved, {
    bool Function(String id)? keepTracks,
  }) {
    final byId = {for (final p in saved) p.id: p};
    return List.unmodifiable([
      for (final p in next)
        if (byId[p.id] case final old?)
          _keepSavedFields(
            old.tracks.isNotEmpty && (keepTracks?.call(p.id) ?? false)
                ? p.copyWith(tracks: const [])
                : p,
            old,
          )
        else
          p,
    ]);
  }

  static SpotifyPlaylist _keepSavedFields(
    SpotifyPlaylist next,
    SpotifyPlaylist saved,
  ) {
    // A playlist made on this device has no other source than the library
    if (!next.hasSpotifyId) return next;
    // Far fewer tracks than Spotify says there are means that only part of the
    // playlist was read. (A few can be missing for good: episodes count too.)
    final partial =
        next.tracks.isEmpty ||
        (next.tracks.length < saved.tracks.length &&
            next.tracks.length < next.totalTracks * 0.8);
    return next.copyWith(
      name: next.name.isEmpty ? saved.name : null,
      description: next.name.isEmpty ? saved.description : null,
      ownerName: next.name.isEmpty ? saved.ownerName : null,
      images: next.images.isEmpty ? saved.images : null,
      tracks: partial ? saved.tracks : null,
      publicAccess: saved.publicAccess,
    );
  }

  /// The backup record of the currently signed-in account (settings mark it as
  /// this account's own; it only becomes a "previously signed-in account"
  /// after switching to another account). Only a record marked as the current
  /// account that is also the account signed in right now counts: after an
  /// account switch, even if the new account has not been backed up yet
  /// (e.g. automatic backup is off), the old account's record shows up as a
  /// "previously signed-in account" right away.
  bool isLiveCurrentAccount(BackupAccount account) {
    if (!account.isCurrentAccount || !_auth.isLoggedIn) return false;
    final id = _auth.username.trim();
    final email = _auth.email.trim();
    return (id.isNotEmpty && account.id == id) ||
        (email.isNotEmpty && account.email.trim() == email);
  }

  /// The signed-in account's own backup, null when there is none yet. Shown
  /// in the settings as this account's; there is nothing to import from it.
  BackupAccount? get currentAccountBackup =>
      _accounts.where(isLiveCurrentAccount).firstOrNull;

  /// Accounts whose playlists can be imported (listed under "Playlist backup"
  /// in settings): the signed-in account's own backup is not one of them, see
  /// [currentAccountBackup].
  List<BackupAccount> get visibleAccounts => [
    for (final a in _accounts)
      if (!isLiveCurrentAccount(a)) a,
  ];

  /// Merges fetched external account snapshots back into the latest
  /// [_accounts] by identity, so concurrent account additions/removals or
  /// toggle changes are not overwritten.
  bool _mergeExternalAccount(BackupAccount updated) {
    final index = _accounts.indexWhere(
      (a) =>
          !a.isCurrentAccount &&
          a.matchesIdentity(otherId: updated.id, otherEmail: updated.email),
    );
    if (index < 0) return false;
    final current = _accounts[index];
    final next = updated.copyWith(
      syncToLocal: current.syncToLocal,
      playlistsUpdatedAt: current.playlistsUpdatedAt,
      playlists: _keepSaved(updated.playlists, current.playlists),
      profileDir: updated.profileDir.isNotEmpty
          ? updated.profileDir
          : current.profileDir,
    );
    final list = [..._accounts]..[index] = next;
    _accounts = List.unmodifiable(list);
    return true;
  }

  /// If an external account's liked songs or playlist tracks on disk are
  /// empty (e.g. a 0-track record left by an older version), fetch and fill
  /// them in automatically, then write to disk.
  Future<void> _hydrateIncompleteAccounts() async {
    var changed = false;
    final candidates = List<BackupAccount>.from(_accounts);
    for (final account in candidates) {
      if (account.isCurrentAccount) continue;
      // Single playlists without tracks are filled in by the full updates
      final needsHydrate =
          account.likedTracks.isEmpty ||
          (account.playlists.isNotEmpty &&
              account.playlists.every((p) => p.tracks.isEmpty));
      if (needsHydrate &&
          (account.accessToken.isNotEmpty || account.spDc.isNotEmpty)) {
        try {
          final snap = await _fetchSnapshot(_credentialsOf(account));
          if (_disposed) return;
          if (snap.likedTracks.isNotEmpty ||
              snap.playlists.any((p) => p.tracks.isNotEmpty)) {
            final hydrated = account.copyWith(
              likedTracks: snap.likedTracks.isNotEmpty
                  ? List.unmodifiable(snap.likedTracks)
                  : account.likedTracks,
              playlists: snap.playlists.isNotEmpty
                  ? List.unmodifiable(snap.playlists)
                  : account.playlists,
              lastBackupAt: _now(),
            );
            if (_mergeExternalAccount(hydrated)) changed = true;
          }
        } catch (e) {
          debugPrint('[Backup] 补齐账号 ${account.title} 快照失败: $e');
        }
      }
    }
    if (changed && !_disposed) {
      _persistToDisk();
      _notify();
    }
  }

  static BackupSessionCredentials _credentialsOf(BackupAccount account) =>
      BackupSessionCredentials(
        spDc: account.spDc,
        accessToken: account.accessToken,
        clientToken: account.clientToken,
        userId: account.id,
        email: account.email,
        displayName: account.displayName,
        avatarUrl: account.avatarUrl,
        profileDir: account.profileDir,
      );

  Future<BackupAccountSnapshot> _fetchSnapshot(
    BackupSessionCredentials credentials,
  ) {
    final custom = _customRemoteFetcher;
    if (custom != null) {
      return custom(credentials.spDc);
    }
    return _sessionFetcher.fetchWithSession(credentials);
  }

  /// Adds (or updates) an external backup account from session credentials
  /// obtained through a separate WebView, deduplicated by unique identifier
  /// (email / unique ID), and writes to disk.
  Future<BackupAccount> addAccountWithSession(
    BackupSessionCredentials credentials,
  ) async {
    final cleanSpDc = credentials.spDc.trim();
    if (cleanSpDc.isEmpty && credentials.accessToken.trim().isEmpty) {
      throw ArgumentError('WebView session credentials must not be empty');
    }
    _activeBackupCount++;
    _lastFailure = null;
    _notify();
    try {
      final snapshot = await _fetchSnapshot(credentials);
      await _loaded;
      final resolvedEmail = snapshot.email.trim().isNotEmpty
          ? snapshot.email.trim()
          : credentials.email.trim();
      final resolvedId = snapshot.id.trim().isNotEmpty
          ? snapshot.id.trim()
          : credentials.userId.trim();
      final existingIndex = _accounts.indexWhere(
        (a) =>
            !a.isCurrentAccount &&
            a.matchesIdentity(otherId: resolvedId, otherEmail: resolvedEmail),
      );
      final account = BackupAccount(
        id: resolvedId,
        email: resolvedEmail,
        displayName: snapshot.displayName,
        avatarUrl: snapshot.avatarUrl,
        spDc: cleanSpDc,
        accessToken: credentials.accessToken.trim(),
        clientToken: credentials.clientToken.trim(),
        profileDir: credentials.profileDir.isNotEmpty
            ? credentials.profileDir
            : (existingIndex >= 0 ? _accounts[existingIndex].profileDir : ''),
        isCurrentAccount: false,
        syncToLocal: existingIndex >= 0
            ? _accounts[existingIndex].syncToLocal
            : true,
        lastBackupAt: _now(),
        likedTracks: snapshot.likedTracks.isEmpty && existingIndex >= 0
            ? _accounts[existingIndex].likedTracks
            : List.unmodifiable(snapshot.likedTracks),
        playlists: snapshot.playlists.isEmpty && existingIndex >= 0
            ? _accounts[existingIndex].playlists
            : _keepSaved(snapshot.playlists, [
                if (existingIndex >= 0) ..._accounts[existingIndex].playlists,
              ]),
      );
      if (existingIndex >= 0) {
        _accounts = [..._accounts]..[existingIndex] = account;
      } else {
        _accounts = [..._accounts, account];
      }
      _persistToDisk();
      // The playlist IDs are saved; which of them are public, and the tracks
      // that didn't come along, follow in the background
      unawaited(
        _updatePlaylists(
          only: account.uniqueId,
          alreadyRead: _idsWithTracks(snapshot.playlists),
        ),
      );
      return account;
    } catch (e) {
      _lastFailure = BackupFailure('备份账号失败：$e', detail: '$e');
      rethrow;
    } finally {
      if (_activeBackupCount > 0) _activeBackupCount--;
      _notify();
    }
  }

  /// Compatibility for adding with only `spDc`.
  Future<BackupAccount> addAccountWithSpDc(
    String spDc, {
    String accessToken = '',
    String clientToken = '',
    String userId = '',
    String email = '',
    String displayName = '',
    String avatarUrl = '',
    String profileDir = '',
  }) => addAccountWithSession(
    BackupSessionCredentials(
      spDc: spDc,
      accessToken: accessToken,
      clientToken: clientToken,
      userId: userId,
      email: email,
      displayName: displayName,
      avatarUrl: avatarUrl,
      profileDir: profileDir,
    ),
  );

  /// Runs a full backup immediately (the local account + all added external
  /// accounts) and writes it to disk.
  Future<void> backupAllAccounts() async {
    if (_runningAllBackups) return;
    _runningAllBackups = true;
    final alreadyRead = <String>{};
    try {
      await _loaded;
      if (_disposed) return;
      await _backupAccounts(alreadyRead);
      if (_disposed) return;
      await _updatePlaylists(alreadyRead: alreadyRead);
    } finally {
      _runningAllBackups = false;
      _notify();
    }
  }

  /// The first half of a full update: fetches what every account has now.
  /// Adds the playlists that came with their tracks to [alreadyRead].
  Future<void> _backupAccounts(Set<String> alreadyRead) async {
    _activeBackupCount++;
    _lastFailure = null;
    _notify();
    try {
      if (_autoCurrentAccount) {
        _backupCurrentAccountImmediate();
      }
      var changed = false;
      final candidates = List<BackupAccount>.from(_accounts);
      for (final account in candidates) {
        if (account.isCurrentAccount) continue;
        if (account.spDc.isEmpty && account.accessToken.isEmpty) continue;
        try {
          final snapshot = await _fetchSnapshot(_credentialsOf(account));
          if (_disposed) return;
          alreadyRead.addAll(_idsWithTracks(snapshot.playlists));
          final updated = account.copyWith(
            id: snapshot.id.isNotEmpty ? snapshot.id : account.id,
            email: snapshot.email.trim().isNotEmpty
                ? snapshot.email.trim()
                : account.email,
            displayName: snapshot.displayName,
            avatarUrl: snapshot.avatarUrl,
            lastBackupAt: _now(),
            // The fetcher reports lists it couldn't read as empty
            likedTracks: snapshot.likedTracks.isEmpty
                ? null
                : List.unmodifiable(snapshot.likedTracks),
            playlists: snapshot.playlists.isEmpty
                ? null
                : List.unmodifiable(snapshot.playlists),
          );
          if (_mergeExternalAccount(updated)) changed = true;
        } catch (e) {
          _lastFailure ??= BackupFailure(
            '账号 ${account.title} 备份失败：$e',
            accountTitle: account.title,
            detail: '$e',
          );
          debugPrint('[Backup] 备份账号 ${account.title} 失败: $e');
        }
      }
      if (changed && !_disposed) {
        _persistToDisk();
      }
    } finally {
      if (_activeBackupCount > 0) _activeBackupCount--;
      _notify();
    }
  }

  static Set<String> _idsWithTracks(List<SpotifyPlaylist> playlists) => {
    for (final p in playlists)
      if (p.tracks.isNotEmpty) p.id,
  };

  /// The second half of a full update, for all accounts or [only] one:
  /// 1. asks for every playlist, without signing in, whether it is public;
  /// 2. reads the playlists whose tracks didn't come with the account's own
  ///    data ([alreadyRead] did), public or not.
  ///
  /// No answer leaves the previous mark and tracks as they are.
  Future<void> _updatePlaylists({
    String? only,
    Set<String> alreadyRead = const {},
  }) => _playlistUpdates = _playlistUpdates.then((_) async {
    try {
      await _checkPublic(only);
      await _readPlaylists(only, alreadyRead);
    } catch (e) {
      debugPrint('[Backup] 更新歌单失败: $e');
    }
    if (_disposed) return;
    final now = _now();
    final updated = {for (final a in _accountsFor(only)) a.uniqueId};
    _accounts = List.unmodifiable([
      for (final a in _accounts)
        updated.contains(a.uniqueId) ? a.copyWith(playlistsUpdatedAt: now) : a,
    ]);
    _persistToDisk();
    _notify();
  });

  /// The accounts a full update covers, or [only] one of them. The signed-in
  /// account is left alone while its automatic backup is off.
  Iterable<BackupAccount> _accountsFor(String? only) => _accounts.where(
    (a) =>
        (only == null || a.uniqueId == only) &&
        (_autoCurrentAccount || !isLiveCurrentAccount(a)),
  );

  Future<void> _checkPublic(String? only) async {
    final checker = _publicChecker;
    if (checker == null) return;
    final ids = _oldestFirst(
      {
        for (final account in _accountsFor(only))
          for (final p in account.playlists)
            if (p.hasSpotifyId) p.id,
      }.toList(),
      (id) => _checkedAt[id] ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
    final answers = <String, bool>{};
    var failures = 0;
    for (final id in ids) {
      final answer = await checker.isPublic(id);
      if (_disposed) return;
      _checkedAt[id] = _now();
      if (answer != null) {
        failures = 0;
        answers[id] = answer;
      } else if (++failures >= maxFailuresInRow) {
        break;
      }
      await Future<void>.delayed(_requestGap);
      if (_disposed) return;
    }
    if (answers.isEmpty) return;
    _editPlaylists((p) => p.copyWith(publicAccess: answers[p.id]));
    _notify();
  }

  Future<void> _readPlaylists(String? only, Set<String> alreadyRead) async {
    final now = _now();
    for (final id in alreadyRead) {
      _readAt[id] = now;
    }
    // Another account may have the same playlist: it gets the tracks as well
    final read = {
      for (final account in _accounts)
        for (final p in account.playlists)
          if (alreadyRead.contains(p.id) && p.tracks.isNotEmpty) p.id: p,
    };
    _editPlaylists((p) {
      final source = read[p.id];
      return source == null || identical(source, p)
          ? p
          : _withTracksOf(source, p);
    });

    final queued = <String>{...read.keys};
    // Playlists without tracks go first, then the ones read longest ago
    final queue = _oldestFirst(
      [
        for (final account in _accountsFor(only))
          for (final p in account.playlists)
            if (p.hasSpotifyId && queued.add(p.id)) (account, p),
      ],
      (item) =>
          _readAt[item.$2.id] ??
          DateTime.fromMillisecondsSinceEpoch(item.$2.tracks.isEmpty ? 0 : 1),
    );

    final readers = <String, BackupPlaylistReader?>{};
    var reads = 0;
    var failures = 0;
    for (final (account, playlist) in queue) {
      if (reads >= maxReadsPerUpdate) break;
      final reader = readers.containsKey(account.uniqueId)
          ? readers[account.uniqueId]
          : readers[account.uniqueId] = await _readerFor(account);
      if (_disposed) return;
      if (reader == null) continue;
      reads++;
      SpotifyPlaylist? full;
      try {
        full = await reader(playlist);
      } catch (_) {}
      if (_disposed) return;
      _readAt[playlist.id] = _now();
      if (full != null) {
        failures = 0;
        final source = full;
        _editPlaylists(
          (p) => p.id == playlist.id ? _withTracksOf(source, p) : p,
        );
      } else if (playlist.publicAccess != false &&
          ++failures >= maxFailuresInRow) {
        // A playlist that isn't public may well be closed to this account
        // too, but the others should have answered
        break;
      }
      await Future<void>.delayed(_requestGap);
      if (_disposed) return;
    }
  }

  /// How to read [account]'s playlists: with its own session, or with the
  /// signed-in account when it is that one or has no session any more (that
  /// still reaches everything public). Null when nothing can read them.
  Future<BackupPlaylistReader?> _readerFor(BackupAccount account) async {
    final hasSession =
        account.spDc.isNotEmpty || account.accessToken.isNotEmpty;
    if (hasSession && !isLiveCurrentAccount(account)) {
      if (_customRemoteFetcher != null) return null;
      return _sessionFetcher.openPlaylistReader(_credentialsOf(account));
    }
    final api = _apiService;
    if (api == null || !api.isConfigured) return null;
    return (playlist) => api.getPlaylist(playlist.id);
  }

  /// [entry] with the tracks just read into [source]. The entry's own name and
  /// owner stay: the list it comes from knows them better.
  static SpotifyPlaylist _withTracksOf(
    SpotifyPlaylist source,
    SpotifyPlaylist entry,
  ) => _keepSavedFields(
    entry.copyWith(
      tracks: List.unmodifiable(source.tracks),
      totalTracks: source.totalTracks,
      name: entry.name.isEmpty ? source.name : null,
      images: entry.images.isEmpty ? source.images : null,
    ),
    entry,
  );

  static List<T> _oldestFirst<T>(List<T> items, DateTime Function(T item) at) {
    final indexed = items.indexed.toList()
      ..sort((a, b) {
        final byTime = at(a.$2).compareTo(at(b.$2));
        return byTime != 0 ? byTime : a.$1 - b.$1;
      });
    return [for (final (_, item) in indexed) item];
  }

  void _editPlaylists(SpotifyPlaylist Function(SpotifyPlaylist p) edit) {
    _accounts = List.unmodifiable([
      for (final a in _accounts)
        a.copyWith(
          playlists: List.unmodifiable([for (final p in a.playlists) edit(p)]),
        ),
    ]);
  }

  /// A background import is running (settings disables the import button
  /// and shows progress based on this).
  bool get isImporting => _isImporting;
  bool _isImporting = false;

  /// **Merges** the selected backed-up songs into the current account's
  /// "Liked Songs" in one go. Merging happens locally in one pass, and
  /// syncing to Spotify runs track by track in the background without
  /// blocking the UI.
  Future<int> importSelectedTracksToLiked(List<SpotifyTrack> tracks) async {
    final library = _library;
    if (library == null || tracks.isEmpty) return 0;
    return _runImport(() => library.likeTracks(tracks));
  }

  /// Imports the selected backed-up playlists into the current account in one
  /// go (in the background, without blocking the UI):
  /// - If the selection includes an account's "Liked Songs" (`backup_liked_*`),
  ///   its songs are merged into the current account's Liked Songs.
  /// - Regular playlists are imported into the current account's playlist
  ///   list with their real playlist IDs. A public one is kept purely by ID,
  ///   so it stays the live playlist; the others also bring their saved
  ///   tracks, which may be all that is left of them (see
  ///   `LibraryProvider.upsertLocalPlaylists`).
  Future<BackupSyncResult> importSelectedPlaylists(
    List<SpotifyPlaylist> playlists,
  ) async {
    final library = _library;
    if (library == null || playlists.isEmpty) {
      return const BackupSyncResult(addedLikedTracks: 0, syncedPlaylists: 0);
    }
    final likedTracks = <SpotifyTrack>[];
    final synced = <SpotifyPlaylist>[];
    for (final playlist in playlists) {
      if (playlist.id.startsWith(BackupAccount.backupLikedPrefix) ||
          playlist.id == BackupLibraryPort.likedSongsId) {
        likedTracks.addAll(playlist.tracks);
        continue;
      }
      if (playlist.id.isEmpty) continue;
      synced.add(
        playlist.copyWith(
          uri: playlist.uri.isNotEmpty
              ? playlist.uri
              : 'spotify:playlist:${playlist.id}',
          totalTracks: playlist.tracks.isNotEmpty
              ? playlist.tracks.length
              : playlist.totalTracks,
        ),
      );
    }
    var addedTracks = 0;
    await _runImport(() {
      addedTracks = library.likeTracks(likedTracks);
      library.upsertLocalPlaylists(synced);
      return 0;
    });
    return BackupSyncResult(
      addedLikedTracks: addedTracks,
      syncedPlaylists: synced.length,
    );
  }

  /// Pauses "back up whenever the library changes" during the import and
  /// backs up only once at the end. Yields one frame first so the UI can show
  /// "Importing in background" right away before merging starts.
  Future<int> _runImport(int Function() work) async {
    _isImporting = true;
    _notify();
    await Future<void>.delayed(Duration.zero);
    final wasAuto = _autoCurrentAccount;
    _autoCurrentAccount = false;
    try {
      return work();
    } finally {
      _autoCurrentAccount = wasAuto;
      _isImporting = false;
      if (_enabled && _autoCurrentAccount) {
        _backupCurrentAccountImmediate();
      } else {
        _notify();
      }
    }
  }

  /// Syncs all playlists and liked songs of the selected backup accounts to
  /// the current account on this device in one go.
  Future<BackupSyncResult> syncToCurrentAccount() async {
    final selected = <SpotifyPlaylist>[];
    // Excludes the signed-in account itself: "importing" its own playlists
    // into itself would only add duplicate copies to the local playlists.
    for (final account in visibleAccounts) {
      if (!account.syncToLocal) continue;
      selected.addAll(account.backedUpPlaylists);
    }
    return importSelectedPlaylists(selected);
  }

  void setAccountSyncEnabled(String accountKey, bool syncToLocal) {
    final index = _accounts.indexWhere(
      (a) => a.uniqueId == accountKey || a.id == accountKey,
    );
    if (index < 0) return;
    _accounts = [..._accounts]
      ..[index] = _accounts[index].copyWith(syncToLocal: syncToLocal);
    _persistToDisk();
    _notify();
  }

  void removeAccount(String accountKey) {
    final before = _accounts.length;
    _accounts = _accounts
        .where((a) => a.uniqueId != accountKey && a.id != accountKey)
        .toList();
    if (_accounts.length == before) return;
    _persistToDisk();
    _notify();
  }

  void _rescheduleTimer() {
    _timer?.cancel();
    _timer = null;
    _overdueTimer?.cancel();
    _overdueTimer = null;
    if (!_enabled || !_enablePeriodicTimer) return;
    // The periodic timer starts over at every launch: without this, an app
    // that is never open for a whole interval would never update
    _overdueTimer = Timer(overdueDelay, () {
      if (_isUpdateOverdue) unawaited(backupAllAccounts());
    });
    _timer = Timer.periodic(effectiveInterval, (_) {
      unawaited(backupAllAccounts());
    });
  }

  bool get _isUpdateOverdue {
    final due = _now().subtract(effectiveInterval);
    return _accountsFor(null).any(
      (a) =>
          a.playlistsUpdatedAt == null || a.playlistsUpdatedAt!.isBefore(due),
    );
  }

  /// With the tracks of every playlist the file can reach many MB: from this
  /// size on it is read on another isolate.
  static const int _backgroundLoadBytes = 1 << 20;

  /// The saved backup is still being read: nothing may be written until then.
  bool _loading = false;
  Future<void> _loaded = Future.value();

  void _loadFromDisk() {
    final file = _diskFile;
    try {
      if (file != null &&
          file.existsSync() &&
          file.lengthSync() >= _backgroundLoadBytes) {
        _loading = true;
        _loaded = _loadInBackground(file);
        return;
      }
    } on FileSystemException catch (_) {}
    _loadNow();
  }

  Future<void> _loadInBackground(File file) async {
    List<BackupAccount>? accounts;
    try {
      accounts = await _readInBackground(file.path);
    } catch (e) {
      debugPrint('[Backup] 后台读取备份失败: $e');
    }
    _loading = false;
    if (_disposed) return;
    if (accounts != null) {
      _accounts = accounts;
    } else {
      _loadNow();
    }
    _afterLoad();
    _notify();
  }

  // Static, so that the closure doesn't try to take the service along
  static Future<List<BackupAccount>?> _readInBackground(String path) =>
      Isolate.run(() => _readBackupFile(File(path)));

  static Future<String> _encodeInBackground(List<BackupAccount> accounts) =>
      Isolate.run(() => jsonEncode([for (final a in accounts) a.toJson()]));

  void _loadNow() {
    final file = _diskFile;
    if (file != null) {
      final fromFile = _readBackupFile(file);
      if (fromFile != null) {
        _accounts = fromFile;
        return;
      }
      if (file.existsSync()) {
        // The main file is corrupt: keep an untouched copy so later writes do
        // not overwrite it.
        try {
          file.copySync('${file.path}.corrupt');
        } catch (_) {}
      }
      // The last write was interrupted (main file missing / corrupt): restore
      // from the fully written temp file.
      final fromTmp = _readBackupFile(File('${file.path}.tmp'));
      if (fromTmp != null) {
        _accounts = fromTmp;
        _persistToDisk();
        return;
      }
    }
    final list = _libraryCache.readJsonList(
      LibraryCacheStore.keyPlaylistBackups,
    );
    _accounts = List.unmodifiable(list.map(BackupAccount.fromJson));
    // Older versions stored it in SharedPreferences: clear it after migrating
    // to the separate file, so the preferences file no longer carries the
    // whole backup.
    if (file != null && list.isNotEmpty) {
      _persistToDisk();
      unawaited(
        _libraryCache.writeJsonList(
          LibraryCacheStore.keyPlaylistBackups,
          const [],
        ),
      );
    }
  }

  /// Write queue: a backup can be large (all playlist tracks of several
  /// accounts), so encoding runs in a background Isolate and the file is
  /// written asynchronously without freezing the UI. Back-to-back triggers
  /// run serially, and the content of the last one is what ends up on disk;
  /// the ones it has overtaken are skipped.
  Future<void> _persistQueue = Future.value();
  int _persistRevision = 0;

  /// Waits for queued writes to finish (for tests).
  @visibleForTesting
  Future<void> get pendingPersist => _persistQueue;

  static List<BackupAccount>? _readBackupFile(File file) {
    try {
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! List) return null;
      return List.unmodifiable(
        decoded.whereType<Map<String, dynamic>>().map(BackupAccount.fromJson),
      );
    } catch (_) {
      return null;
    }
  }

  void _persistToDisk() {
    if (_loading) return;
    final accounts = _accounts;
    final file = _diskFile;
    if (file == null) {
      unawaited(
        _libraryCache.writeJsonList(
          LibraryCacheStore.keyPlaylistBackups,
          accounts.map((a) => a.toJson()),
        ),
      );
      return;
    }
    // With a separate file, do not write into SharedPreferences: the backup
    // can be large, and the preferences file is rewritten in full on every
    // save.
    final revision = ++_persistRevision;
    _persistQueue = _persistQueue.then((_) async {
      if (revision != _persistRevision) return;
      try {
        final text = await _encodeInBackground(accounts);
        if (RustCore.ready) {
          try {
            await rust.rustWriteBackupFileAtomic(
              filePath: file.path,
              content: text,
            );
            return;
          } catch (_) {}
        }
        await file.parent.create(recursive: true);
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(text, flush: true);
        try {
          // Atomic replace: at any moment there is a complete backup on disk
          // (old or new).
          await tmp.rename(file.path);
        } on FileSystemException {
          // The target is briefly locked by another program (antivirus /
          // sync drive): fall back to overwriting it directly.
          await file.writeAsString(text, flush: true);
        }
      } catch (_) {}
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _overdueTimer?.cancel();
    _library?.removeListener(_onLibraryChanged);
    _preferences?.removeListener(_onPreferencesChanged);
    super.dispose();
  }
}

/// Structured reason for a backup failure.
class BackupFailure {
  const BackupFailure(this.message, {this.accountTitle, this.detail = ''});

  /// Chinese fallback message (for logs / tests).
  final String message;

  /// The account that failed (set during batch backups).
  final String? accountTitle;

  /// Description of the underlying exception (not translated).
  final String detail;
}
