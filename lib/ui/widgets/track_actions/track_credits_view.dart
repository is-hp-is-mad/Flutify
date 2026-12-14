import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/artist.dart';
import '../../../models/track.dart';
import '../../../models/track_credits.dart';
import '../../../services/spotify_api_service.dart';
import '../../navigation/app_routes.dart';
import '../../shell/shell_breakpoints.dart';
import '../app_button.dart';
import '../app_modal.dart';
import '../cover_image.dart';
import '../flutify_progress.dart';

/// `查看制作人员` (show credits): lists contributors grouped by role
/// (performers, composition and lyrics, production and engineering...) along
/// with the copyright sources.
///
/// A centered dialog with large rounded corners on desktop, a bottom sheet on
/// mobile, with the same content.
/// Contributors who have a Spotify artist page can be tapped to open it
/// (closing the dialog first).
class TrackCreditsView extends StatefulWidget {
  final SpotifyTrack track;

  /// The page context from before the dialog opened, used to navigate to the
  /// artist page after the dialog closes.
  final BuildContext hostContext;

  const TrackCreditsView({
    super.key,
    required this.track,
    required this.hostContext,
  });

  static Future<void> show(BuildContext context, SpotifyTrack track) {
    final view = TrackCreditsView(track: track, hostContext: context);
    if (ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)) {
      return showAppDialog(
        context: context,
        builder: (_) => AppDialog(
          borderRadius: BorderRadius.circular(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 640),
            child: view,
          ),
        ),
      );
    }
    return showAppBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
        ),
        child: SafeArea(top: false, child: view),
      ),
    );
  }

  @override
  State<TrackCreditsView> createState() => _TrackCreditsViewState();
}

class _TrackCreditsViewState extends State<TrackCreditsView> {
  late Future<TrackCredits> _future = _load();
  final Map<String, String> _avatars = {};
  bool _avatarsRequested = false;

  @override
  void initState() {
    super.initState();
    for (final artist in widget.track.artists) {
      if (artist.id.isNotEmpty && artist.avatarUrl.isNotEmpty) {
        _avatars[artist.id] = artist.avatarUrl;
      }
    }
  }

  Future<TrackCredits> _load() async {
    final credits = await context.read<SpotifyApiService>().getTrackCredits(
      widget.track.id,
    );
    _fetchMissingAvatars(credits);
    return credits;
  }

  void _fetchMissingAvatars(TrackCredits credits) {
    if (_avatarsRequested) return;
    _avatarsRequested = true;
    final ids = <String>{
      for (final group in credits.groups)
        for (final person in group.people)
          if (person.hasArtistPage && !_avatars.containsKey(person.artistId))
            person.artistId,
    };
    if (ids.isEmpty || !mounted) return;
    final api = context.read<SpotifyApiService>();
    Future.wait(
      ids.map((id) async {
        try {
          final artist = await api.getArtist(id);
          if (artist.avatarUrl.isNotEmpty && mounted) {
            setState(() => _avatars[id] = artist.avatarUrl);
          }
        } catch (_) {}
      }),
    );
  }

  void _retry() => setState(() {
    _avatarsRequested = false;
    _future = _load();
  });

  void _openArtist(CreditPerson person) {
    Navigator.of(context).pop();
    final host = widget.hostContext;
    if (host.mounted) {
      AppRoutes.openArtist(
        host,
        SpotifyArtist(id: person.artistId, name: person.name),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.creditsTitle,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.track.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Flexible(
          child: FutureBuilder<TrackCredits>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: FlutifyLoadingIndicator()),
                );
              }
              if (snapshot.hasError) {
                return _Message(
                  text: l10n.creditsFailed,
                  action: AppButton.text(
                    onPressed: _retry,
                    child: Text(l10n.commonRetry),
                  ),
                );
              }
              final credits = snapshot.data!;
              if (credits.isEmpty) return _Message(text: l10n.creditsEmpty);
              return ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                children: [
                  for (final group in credits.groups) ...[
                    if (group.name.isNotEmpty) _SectionTitle(group.name),
                    for (final person in group.people)
                      _PersonRow(
                        person: person,
                        avatarUrl: person.hasArtistPage
                            ? _avatars[person.artistId]
                            : null,
                        onTap: person.hasArtistPage
                            ? () => _openArtist(person)
                            : null,
                      ),
                    const SizedBox(height: 8),
                  ],
                  if (credits.sources.isNotEmpty) ...[
                    _SectionTitle(l10n.creditsSources),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Text(
                        credits.sources.join('\n'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Group heading: a small bold heading in the accent color.
class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// One contributor: initial badge + name + roles; when there is an artist
/// page, the whole row is tappable with an arrow on the right.
class _PersonRow extends StatelessWidget {
  final CreditPerson person;
  final String? avatarUrl;
  final VoidCallback? onTap;

  const _PersonRow({required this.person, this.avatarUrl, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final initial = person.name.characters.first.toUpperCase();
    final url = avatarUrl;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        mouseCursor: onTap == null
            ? MouseCursor.defer
            : SystemMouseCursors.click,
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              if (url != null && url.isNotEmpty)
                CoverImage(
                  url: url,
                  size: 40,
                  circular: true,
                  placeholderIcon: Icons.person_rounded,
                )
              else
                CircleAvatar(
                  radius: 20,
                  backgroundColor: colorScheme.secondaryContainer,
                  foregroundColor: colorScheme.onSecondaryContainer,
                  child: Text(
                    initial,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      person.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (person.roles.isNotEmpty)
                      Text(
                        person.roles.join('、'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  color: colorScheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Centered message for load failure / no data (optionally with an action
/// button).
class _Message extends StatelessWidget {
  final String text;
  final Widget? action;

  const _Message({required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 8), action!],
        ],
      ),
    );
  }
}
