import 'package:flutter/material.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/app_preferences.dart';
import '../../../../models/playlist.dart';
import '../../../../models/track.dart';
import '../../../../providers/library_provider.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../services/backup/playlist_backup_service.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../navigation/app_routes.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_modal.dart';
import '../../../widgets/app_switch.dart';
import '../../../widgets/cover_image.dart';
import '../../../widgets/flutify_dialog.dart';
import '../../../widgets/flutify_progress.dart';
import '../../../widgets/toast/app_toast.dart';
import '../../auth/backup_account_login_screen.dart';
import '../../library/playlist_sync_screen.dart';
import '../widgets/settings_menu_field.dart';
import '../widgets/settings_section.dart';

/// The "Playlist backup" group in settings:
/// - Shows each backup account's own "Liked Songs" (tapping opens that
///   account's liked songs directly, without jumping to the local account);
/// - For both backed-up playlists and songs, a selected subset can be imported
///   into the current account in one go;
/// - The signed-in account's own backup follows in the same list, marked as
///   this account's. There is nothing to import from it, so it has no
///   checkboxes.
class BackupSection extends StatefulWidget {
  const BackupSection({super.key, this.loginExternalAccount});

  /// Optional injected login callback for external accounts (for tests; by
  /// default opens the standalone WebView login page
  /// [BackupAccountLoginScreen]).
  final Future<BackupLoginResult?> Function(BuildContext context)?
  loginExternalAccount;

  @override
  State<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends State<BackupSection> {
  final Set<String> _selectedPlaylistIds = {};
  bool _initializedSelection = false;

  /// The account's own library can be long: only the first few playlists show
  /// until the rest is asked for.
  static const int _ownPreviewCount = 10;
  bool _showAllOwn = false;

  static String _intervalLabel(AppLocalizations l10n, int minutes) {
    if (minutes % 1440 == 0) return l10n.backupIntervalDays(minutes ~/ 1440);
    if (minutes % 60 == 0) return l10n.backupIntervalHours(minutes ~/ 60);
    return l10n.backupIntervalMinutes(minutes);
  }

  Future<void> _addAccount(
    BuildContext context,
    PlaylistBackupService service,
  ) async {
    final login = widget.loginExternalAccount ?? BackupAccountLoginScreen.open;
    final result = await login(context);
    if (result == null ||
        (result.spDc.isEmpty && result.accessToken.isEmpty) ||
        !context.mounted) {
      return;
    }
    try {
      final account = await service.addAccountWithSpDc(
        result.spDc,
        accessToken: result.accessToken,
        clientToken: result.clientToken,
        userId: result.userId,
        email: result.email,
        displayName: result.displayName,
        avatarUrl: result.avatarUrl,
        profileDir: result.profileDir,
      );
      if (!context.mounted) return;
      setState(() {
        for (final p in account.backedUpPlaylists) {
          _selectedPlaylistIds.add(p.id);
        }
      });
      AppToast.show(
        context,
        context.l10n.backupAccountAdded(
          account.title,
          context.l10n.likedSongCount(account.likedTracks.length),
          context.l10n.playlistCount(account.playlists.length),
        ),
        icon: Icons.check_circle_rounded,
        tone: ToastTone.success,
      );
    } catch (e) {
      if (!context.mounted) return;
      AppToast.show(
        context,
        context.l10n.backupAccountAddFailed('$e'),
        icon: Icons.error_outline_rounded,
        tone: ToastTone.error,
      );
    }
  }

  Future<void> _syncToCurrentAccount(
    BuildContext context,
    PlaylistBackupService service,
  ) async {
    final result = await service.syncToCurrentAccount();
    if (!context.mounted) return;
    AppToast.show(
      context,
      context.l10n.backupSynced(
        context.l10n.playlistCount(result.syncedPlaylists),
        context.l10n.likedSongCount(result.addedLikedTracks),
      ),
      icon: Icons.sync_rounded,
      tone: ToastTone.success,
    );
  }

  Future<void> _importSelectedPlaylists(
    BuildContext context,
    PlaylistBackupService service,
    List<SpotifyPlaylist> allPlaylists,
  ) async {
    final selected = [
      for (final p in allPlaylists)
        if (_selectedPlaylistIds.contains(p.id)) p,
    ];
    if (selected.isEmpty) return;
    // Import in the background: notify first without making the UI wait, then
    // report the result when done
    AppToast.show(
      context,
      context.l10n.backupImporting(context.l10n.playlistCount(selected.length)),
      icon: Icons.downloading_rounded,
    );
    final result = await service.importSelectedPlaylists(selected);
    if (!context.mounted) return;
    AppToast.show(
      context,
      context.l10n.backupImported(
        context.l10n.playlistCount(result.syncedPlaylists),
        context.l10n.likedSongCount(result.addedLikedTracks),
      ),
      icon: Icons.playlist_add_check_rounded,
      tone: ToastTone.success,
    );
  }

  Future<void> _backupNow(
    BuildContext context,
    PlaylistBackupService service,
  ) async {
    await service.backupAllAccounts();
    if (!context.mounted) return;
    final failure = service.lastFailure;
    if (failure != null) {
      AppToast.show(
        context,
        failure.accountTitle == null
            ? context.l10n.backupFailed(failure.detail)
            : context.l10n.backupAccountFailed(
                failure.accountTitle!,
                failure.detail,
              ),
        icon: Icons.warning_amber_rounded,
        tone: ToastTone.warning,
      );
    } else {
      AppToast.show(
        context,
        context.l10n.backupSavedAll,
        icon: Icons.save_alt_rounded,
        tone: ToastTone.success,
      );
    }
  }

  Future<void> _openTrackPickerDialog(
    BuildContext context,
    PlaylistBackupService service,
    SpotifyPlaylist playlist,
  ) async {
    await showAppDialog<void>(
      context: context,
      builder: (dialogContext) => _TrackImportDialog(
        playlist: playlist,
        backupService: service,
        library: context.read<LibraryProvider>(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final prefsProvider = context.watch<PreferencesProvider>();
    final backupService = context.watch<PlaylistBackupService?>();
    final prefs = prefsProvider.prefs;
    final enabled = prefs.backupEnabled;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    void updatePrefs({
      bool? backupEnabled,
      bool? autoCurrent,
      int? intervalMinutes,
    }) {
      final next = prefs.copyWith(
        backupEnabled: backupEnabled,
        backupAutoCurrentAccount: autoCurrent,
        backupIntervalMinutes: intervalMinutes,
      );
      prefsProvider.update(next);
      backupService?.configure(
        enabled: next.backupEnabled,
        autoCurrentAccount: next.backupAutoCurrentAccount,
        intervalMinutes: next.backupIntervalMinutes,
      );
    }

    // Accounts to import from. The signed-in account's own backup is shown
    // apart from them; after switching to another account it becomes a
    // "previously signed-in account" here
    final accounts = backupService?.visibleAccounts ?? const <BackupAccount>[];
    final playlists =
        backupService?.allBackedUpPlaylists ?? const <SpotifyPlaylist>[];
    final own = backupService?.currentAccountBackup;
    final ownPlaylists = own?.backedUpPlaylists ?? const <SpotifyPlaylist>[];
    final ownShown = _showAllOwn || ownPlaylists.length <= _ownPreviewCount
        ? ownPlaylists
        : ownPlaylists.sublist(0, _ownPreviewCount);
    final backingUp = backupService?.isBackingUp ?? false;
    final updating = backupService?.isUpdatingAll ?? false;
    final importing = backupService?.isImporting ?? false;

    if (!_initializedSelection && playlists.isNotEmpty) {
      _initializedSelection = true;
      for (final p in playlists) {
        _selectedPlaylistIds.add(p.id);
      }
    }
    final validIds = playlists.map((p) => p.id).toSet();
    final selectedCount = _selectedPlaylistIds.intersection(validIds).length;
    final allSelected = validIds.isNotEmpty && selectedCount == validIds.length;

    return SettingsSection(
      title: l10n.backupTitle,
      footer: l10n.backupFooter,
      children: [
        if (context.watch<LibraryProvider>().unsyncedPlaylists
            case final unsynced when unsynced.isNotEmpty)
          SettingsTile(
            title: l10n.backupUnsyncedTitle,
            subtitle: l10n.backupUnsyncedSubtitle(unsynced.length),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => PlaylistSyncScreen.open(context),
          ),
        SettingsSwitchTile(
          title: l10n.backupEnable,
          subtitle: l10n.backupEnableSubtitle,
          value: enabled,
          onChanged: (value) => updatePrefs(backupEnabled: value),
        ),
        if (enabled) ...[
          SettingsSwitchTile(
            title: l10n.backupAutoCurrent,
            subtitle: l10n.backupAutoCurrentSubtitle,
            value: prefs.backupAutoCurrentAccount,
            onChanged: (value) => updatePrefs(autoCurrent: value),
          ),
          SettingsTile(
            title: l10n.backupInterval,
            subtitle: l10n.backupIntervalSubtitle,
            trailing: context.tokens.hyperMaterial
                // Soft glass: the same HyperOS dropdown as the settings page
                // ("current value ⇕" on the right, a tall single-choice list)
                ? SettingsMenuField<int>(
                    semanticLabel: l10n.backupInterval,
                    value:
                        AppPreferences.backupIntervalOptions.contains(
                          prefs.backupIntervalMinutes,
                        )
                        ? prefs.backupIntervalMinutes
                        : AppPreferences.defaultBackupIntervalMinutes,
                    options: [
                      for (final minutes
                          in AppPreferences.backupIntervalOptions)
                        SettingsMenuOption(
                          value: minutes,
                          label: _intervalLabel(l10n, minutes),
                        ),
                    ],
                    onChanged: (value) => updatePrefs(intervalMinutes: value),
                  )
                : DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value:
                          AppPreferences.backupIntervalOptions.contains(
                            prefs.backupIntervalMinutes,
                          )
                          ? prefs.backupIntervalMinutes
                          : AppPreferences.defaultBackupIntervalMinutes,
                      items: [
                        for (final minutes
                            in AppPreferences.backupIntervalOptions)
                          DropdownMenuItem<int>(
                            value: minutes,
                            child: Text(_intervalLabel(l10n, minutes)),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) updatePrefs(intervalMinutes: value);
                      },
                    ),
                  ),
          ),
          if (backupService != null) ...[
            SettingsTile(
              title: l10n.backupAddAccount,
              subtitle: l10n.backupAddAccountSubtitle,
              trailing: backingUp
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: FlutifySpinner(size: 20),
                    )
                  : const Icon(Icons.person_add_alt_1_rounded),
              onTap: backingUp
                  ? null
                  : () => _addAccount(context, backupService),
            ),
            SettingsTile(
              title: l10n.backupSyncToAccount,
              subtitle: l10n.backupSyncToAccountSubtitle,
              trailing: const Icon(Icons.sync_rounded),
              onTap: accounts.isEmpty || backingUp
                  ? null
                  : () => _syncToCurrentAccount(context, backupService),
            ),
            SettingsTile(
              title: l10n.backupNow,
              subtitle: l10n.backupNowSubtitle,
              trailing: updating
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: FlutifySpinner(size: 20),
                    )
                  : const Icon(Icons.backup_rounded),
              onTap: backingUp || updating
                  ? null
                  : () => _backupNow(context, backupService),
            ),
            for (final account in accounts)
              _BackupAccountTile(
                account: account,
                onToggleSync: (v) =>
                    backupService.setAccountSyncEnabled(account.uniqueId, v),
                onRemove: account.isCurrentAccount
                    ? null
                    : () => backupService.removeAccount(account.uniqueId),
              ),
            if (playlists.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppCheckbox(
                          value: allSelected,
                          onChanged: (_) {
                            setState(() {
                              if (allSelected) {
                                _selectedPlaylistIds.removeAll(validIds);
                              } else {
                                _selectedPlaylistIds.addAll(validIds);
                              }
                            });
                          },
                        ),
                        Text(
                          l10n.backupSelectedHeader(
                            selectedCount,
                            playlists.length,
                          ),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    AppButton.icon(
                      style: M3EButtonStyle.tonal,
                      onPressed: selectedCount == 0 || backingUp || importing
                          ? null
                          : () => _importSelectedPlaylists(
                              context,
                              backupService,
                              playlists,
                            ),
                      icon: const Icon(
                        Icons.playlist_add_check_rounded,
                        size: 18,
                      ),
                      label: Text(l10n.backupImportSelected(selectedCount)),
                    ),
                  ],
                ),
              ),
            for (final playlist in playlists)
              _BackedUpPlaylistTile(
                playlist: playlist,
                selected: _selectedPlaylistIds.contains(playlist.id),
                onSelectedChanged: (v) {
                  setState(() {
                    if (v == true) {
                      _selectedPlaylistIds.add(playlist.id);
                    } else {
                      _selectedPlaylistIds.remove(playlist.id);
                    }
                  });
                },
                onPickTracks: playlist.tracks.isEmpty
                    ? null
                    : () => _openTrackPickerDialog(
                        context,
                        backupService,
                        playlist,
                      ),
              ),
            if (own != null) ...[
              _BackupAccountTile(account: own),
              for (final playlist in ownShown)
                _BackedUpPlaylistTile(
                  playlist: playlist,
                  thisAccount: own,
                  // Covers line up with the rows above that have a checkbox
                  reserveCheckbox: playlists.isNotEmpty,
                ),
              if (ownShown.length < ownPlaylists.length)
                SettingsTile(
                  title: l10n.commonShowAll,
                  subtitle: l10n.playlistCount(own.playlists.length),
                  trailing: const Icon(Icons.expand_more_rounded),
                  onTap: () => setState(() => _showAllOwn = true),
                ),
            ],
          ],
        ],
      ],
    );
  }
}

class _BackupAccountTile extends StatelessWidget {
  final BackupAccount account;

  /// Null for the signed-in account: it isn't synced to itself.
  final ValueChanged<bool>? onToggleSync;
  final VoidCallback? onRemove;

  const _BackupAccountTile({
    required this.account,
    this.onToggleSync,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Accounts without session credentials are accounts that were signed in on
    // this device before (only the last snapshot is kept and it is never
    // refreshed remotely)
    final l10n = context.l10n;
    final onToggleSync = this.onToggleSync;
    final badge = onToggleSync == null
        ? l10n.backupBadgeCurrent
        : account.spDc.isEmpty && account.accessToken.isEmpty
        ? l10n.backupBadgePrevious
        : l10n.backupBadgeExternal;
    return SettingsTile(
      title: l10n.backupAccountTitle(account.title, badge),
      subtitle: l10n.backupAccountSubtitle(
        l10n.likedSongCount(account.likedTracks.length),
        l10n.playlistCount(account.playlists.length),
      ),
      trailing: onToggleSync == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: l10n.backupIncludeInSync,
                  child: AppSwitch(
                    value: account.syncToLocal,
                    onChanged: onToggleSync,
                  ),
                ),
                if (onRemove != null)
                  IconButton(
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: colorScheme.error,
                    ),
                    tooltip: l10n.backupRemoveAccount,
                    onPressed: onRemove,
                  ),
              ],
            ),
    );
  }
}

/// A backed-up playlist row:
/// - The checkbox on the left lets you select some playlists for a batch
///   import;
/// - Tapping the row opens [PlaylistDetailScreen] showing that account's liked
///   songs or playlist (some tracks can also be selected for import on the
///   detail page);
/// - The "Pick tracks" button on the right opens a dialog to select some tracks
///   in this playlist and import them into this account in one go;
/// - A mark after the subtitle says whether the playlist is public.
///
/// Rows of the signed-in account's own backup ([thisAccount]) say so and
/// have nothing to select.
class _BackedUpPlaylistTile extends StatelessWidget {
  final SpotifyPlaylist playlist;
  final bool selected;
  final ValueChanged<bool?>? onSelectedChanged;
  final VoidCallback? onPickTracks;

  /// Set for a playlist of the signed-in account's own backup.
  final BackupAccount? thisAccount;

  /// Leaves the checkbox's room empty when there is none.
  final bool reserveCheckbox;

  const _BackedUpPlaylistTile({
    required this.playlist,
    this.selected = false,
    this.onSelectedChanged,
    this.onPickTracks,
    this.thisAccount,
    this.reserveCheckbox = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final isLiked = playlist.id.startsWith(BackupAccount.backupLikedPrefix);
    final backupService = context.read<PlaylistBackupService?>();
    final isExternalBackupLiked =
        isLiked &&
        (backupService?.isExternalBackupLikedPlaylist(playlist.id) ?? true);
    final count = playlist.tracks.isNotEmpty
        ? playlist.tracks.length
        : playlist.totalTracks;
    // The track count alone would read as if they were all saved
    final songs = playlist.tracks.isEmpty && count > 0
        ? l10n.backupTracksNotSaved(l10n.songCount(count))
        : l10n.songCount(count);
    // The count comes before the owner, so that a narrow row cuts off the
    // owner. This account as the owner goes without saying
    final own = thisAccount;
    final owner = playlist.ownerName;
    final subtitle = own == null
        ? l10n.subtitleJoin(songs, owner)
        : l10n.subtitleJoin(
            l10n.backupFromThisAccount,
            owner == own.title || owner == own.displayName
                ? songs
                : l10n.subtitleJoin(songs, owner),
          );
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );

    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      borderRadius: context.tokens.radius(12),
      onTap: () => AppRoutes.openPlaylist(context, playlist),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            if (onSelectedChanged != null || reserveCheckbox) ...[
              Visibility(
                visible: onSelectedChanged != null,
                maintainState: true,
                maintainAnimation: true,
                maintainSize: true,
                child: AppCheckbox(
                  value: selected,
                  onChanged: onSelectedChanged,
                ),
              ),
              const SizedBox(width: 4),
            ] else
              const SizedBox(width: 4),
            if (isLiked)
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: context.tokens.radius(8),
                  gradient: kLikedSongsGradient,
                ),
                child: const Icon(
                  Icons.favorite_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              )
            else
              CoverImage(
                url: playlist.coverUrl,
                size: 48,
                borderRadius: context.tokens.radius(8),
                placeholderIcon: Icons.queue_music_rounded,
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: subtitleStyle,
                        ),
                      ),
                      if (playlist.publicAccess case final public?) ...[
                        const SizedBox(width: 8),
                        _PublicMark(public: public, style: subtitleStyle),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            if (onPickTracks != null)
              IconButton(
                icon: const Icon(Icons.checklist_rounded, size: 22),
                tooltip: isExternalBackupLiked
                    ? l10n.backupPickTracksImport
                    : l10n.backupPickTracks,
                onPressed: onPickTracks,
              ),
            Icon(
              Icons.chevron_right_rounded,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// Whether a playlist can be opened without signing in, as an icon and a word.
class _PublicMark extends StatelessWidget {
  const _PublicMark({required this.public, this.style});

  final bool public;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Tooltip(
      message: public ? l10n.backupPublicHint : l10n.backupNotPublicHint,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            public ? Icons.public_rounded : Icons.lock_outline_rounded,
            size: 14,
            color: style?.color,
          ),
          const SizedBox(width: 3),
          Text(
            public ? l10n.backupPublic : l10n.backupNotPublic,
            maxLines: 1,
            style: style,
          ),
        ],
      ),
    );
  }
}

/// A dialog to select some tracks from a playlist or an account's "Liked Songs"
/// and import them into the current account in one go.
class _TrackImportDialog extends StatefulWidget {
  final SpotifyPlaylist playlist;
  final PlaylistBackupService backupService;
  final LibraryProvider library;

  const _TrackImportDialog({
    required this.playlist,
    required this.backupService,
    required this.library,
  });

  @override
  State<_TrackImportDialog> createState() => _TrackImportDialogState();
}

class _TrackImportDialogState extends State<_TrackImportDialog> {
  late final Set<String> _selectedIds = {
    for (final t in widget.playlist.tracks)
      if (t.id.isNotEmpty) t.id,
  };

  List<SpotifyTrack> get _selectedTracks => [
    for (final t in widget.playlist.tracks)
      if (_selectedIds.contains(t.id)) t,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tracks = widget.playlist.tracks;
    final allIds = tracks.map((t) => t.id).where((id) => id.isNotEmpty).toSet();
    final allSelected =
        allIds.isNotEmpty && _selectedIds.length == allIds.length;
    final isExternalBackupLiked = widget.backupService
        .isExternalBackupLikedPlaylist(widget.playlist.id);
    final selected = _selectedTracks;

    return FlutifyDialog(
      title: isExternalBackupLiked
          ? l10n.backupDialogImportTitle(widget.playlist.name)
          : l10n.backupDialogPickTitle(widget.playlist.name),
      // CheckboxListTile needs a Material ancestor
      content: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: 520,
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AppButton.icon(
                    style: M3EButtonStyle.text,
                    onPressed: () {
                      setState(() {
                        if (allSelected) {
                          _selectedIds.clear();
                        } else {
                          _selectedIds.addAll(allIds);
                        }
                      });
                    },
                    icon: Icon(
                      allSelected
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: 20,
                    ),
                    label: Text(
                      allSelected ? l10n.backupDeselectAll : l10n.menuSelectAll,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    l10n.backupSelectedCount(selected.length, tracks.length),
                  ),
                ],
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  itemCount: tracks.length,
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    final checked = _selectedIds.contains(track.id);
                    void toggle(bool? v) {
                      setState(() {
                        if (v == true) {
                          _selectedIds.add(track.id);
                        } else {
                          _selectedIds.remove(track.id);
                        }
                      });
                    }

                    return ListTile(
                      leading: AppCheckbox(value: checked, onChanged: toggle),
                      onTap: () => toggle(!checked),
                      title: Text(
                        track.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        track.artistNames,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        AppButton.text(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        if (isExternalBackupLiked)
          AppButton.icon(
            style: M3EButtonStyle.outlined,
            onPressed: selected.isEmpty
                ? null
                : () {
                    final imported = widget.playlist.copyWith(
                      id: 'imported_${DateTime.now().millisecondsSinceEpoch}',
                      uri: '',
                      tracks: selected,
                      totalTracks: selected.length,
                    );
                    widget.library.upsertLocalPlaylist(imported);
                    Navigator.of(context).pop();
                    AppToast.show(
                      context,
                      l10n.backupImportedAsPlaylist(
                        l10n.songCount(selected.length),
                        widget.playlist.name,
                      ),
                      icon: Icons.playlist_add_check_rounded,
                      tone: ToastTone.success,
                    );
                  },
            icon: const Icon(Icons.library_add_rounded, size: 18),
            label: Text(l10n.backupImportAsPlaylist(selected.length)),
          ),
        AppButton.icon(
          style: M3EButtonStyle.filled,
          onPressed: selected.isEmpty
              ? null
              : () async {
                  final added = await widget.backupService
                      .importSelectedTracksToLiked(selected);
                  if (!context.mounted) return;
                  Navigator.of(context).pop();
                  AppToast.show(
                    context,
                    isExternalBackupLiked
                        ? l10n.backupLikedMerged(
                            l10n.songCount(selected.length),
                            added,
                          )
                        : l10n.backupLikedSaved(
                            l10n.songCount(selected.length),
                            added,
                          ),
                    icon: Icons.favorite_rounded,
                    tone: ToastTone.success,
                  );
                },
          icon: const Icon(Icons.favorite_rounded, size: 18),
          label: Text(
            isExternalBackupLiked
                ? l10n.backupMergeLiked(selected.length)
                : l10n.backupSaveSelected(selected.length),
          ),
        ),
      ],
    );
  }
}
