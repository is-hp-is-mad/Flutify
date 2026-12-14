import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../theme/flutify_tokens.dart';
import '../../shell/shell_breakpoints.dart';
import '../../widgets/hyper_surface.dart';
import 'sections/about_section.dart';
import 'sections/accent_section.dart';
import 'sections/appearance_section.dart';
import 'sections/backup_section.dart';
import 'sections/connect_section.dart';
import 'sections/custom_features_section.dart';
import 'sections/external_lyrics_section.dart';
import 'sections/glass_section.dart';
import 'sections/home_widgets_section.dart';
import 'sections/language_section.dart';
import 'sections/lyrics_section.dart';
import 'sections/motion_section.dart';
import 'sections/network_section.dart';
import 'sections/playback_section.dart';
import 'sections/privacy_section.dart';
import 'sections/region_check_section.dart';
import 'sections/startup_section.dart';
import 'sections/storage_section.dart';
import 'sections/taskbar_lyrics_section.dart';
import 'sections/text_shape_section.dart';
import 'sections/update_section.dart';
import 'widgets/account_card.dart';

/// Account area cards. Web login is the only way to sign in: signing in also
/// unlocks full-track playback, so there is no longer a separate Web login
/// card.
List<Widget> _accountCards(BuildContext context) => const [AccountCard()];

/// Settings page (single-column order): Account → Playback → Lyrics →
/// Appearance → Accent color → Glass → Text and shape → Motion → Animation
/// debugging (temporary) → Language → Spotify Connect → Network → Storage →
/// Privacy → Startup → About.
///
/// Every setting takes effect immediately and is saved automatically, with no
/// "Save" button. There are two layouts depending on the window form:
/// - Mobile: an iOS Settings-style single column of groups, with a top AppBar
///   that has a back button;
/// - Desktop: embedded in the main frame's content area (the top bar handles
///   going back), with a large title + horizontal setting rows (title on the
///   left, control on the right); splits into two columns when the content area
///   is wide enough.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  /// Route name used when pushing into the desktop content area, to avoid
  /// opening it twice.
  static const String routeName = '/settings';

  @override
  Widget build(BuildContext context) {
    // Choose the layout by where the page actually lives: only when embedded in
    // the desktop content area (with a top bar handling back) is the desktop
    // layout used. In the phone layout the settings page is pushed full screen
    // on the root Navigator, and it stays a full-screen page even when a tablet
    // turns to landscape and the window gets wider, so it keeps the phone
    // layout with a back button that stays clear of the status bar
    // (width-limited and centered); otherwise there wouldn't even be a button
    // to leave.
    final desktop =
        DesktopContentScope.of(context) &&
        ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);
    return desktop ? const _DesktopSettings() : const _MobileSettings();
  }
}

/// Group order for the single-column layout (mobile, narrow desktop):
/// frequently used playback / lyrics first, one-off actions (storage, privacy)
/// and About last.
const List<Widget> _singleColumn = [
  PlaybackSection(),
  CustomFeaturesSection(),
  LyricsSection(),
  TaskbarLyricsSection(),
  ExternalLyricsSection(),
  HomeWidgetsSection(),
  AppearanceSection(),
  AccentSection(),
  GlassSection(),
  TextShapeSection(),
  MotionSection(),
  LanguageSection(),
  ConnectSection(),
  NetworkSection(),
  RegionCheckSection(),
  BackupSection(),
  StorageSection(),
  PrivacySection(),
  StartupSection(),
  UpdateSection(),
  AboutSection(),
];

/// Mobile: single column, width limited to 720 (so it doesn't stretch too far
/// on a landscape tablet).
class _MobileSettings extends StatefulWidget {
  const _MobileSettings();

  @override
  State<_MobileSettings> createState() => _MobileSettingsState();
}

class _MobileSettingsState extends State<_MobileSettings> {
  final _scroll = ScrollController();
  bool _floating = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    final f = _scroll.hasClients && _scroll.offset > 4;
    if (f != _floating) setState(() => _floating = f);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hyper = context.tokens.hyperMaterial;
    return Scaffold(
      extendBodyBehindAppBar: hyper,
      appBar: AppBar(
        title: Text(context.l10n.commonSettings),
        backgroundColor: hyper ? Colors.transparent : null,
        flexibleSpace: hyper ? const HyperAppBarBackground() : null,
        leading: hyper
            ? HyperBackButton(
                floating: _floating,
                onPressed: () => Navigator.maybePop(context),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(
                16,
                16 +
                    (hyper
                        ? MediaQuery.paddingOf(context).top + kToolbarHeight
                        : 0),
                16,
                MediaQuery.paddingOf(context).bottom + 40,
              ),
              children: [
                ..._accountCards(context),
                const SizedBox(height: 28),
                ..._singleColumn,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Desktop: a large-title page centered horizontally in the content area (title
/// left-aligned with the content column).
///
/// - Content area width ≥ [_twoColumnWidth]: left column "Account /
///   Appearance / Text and shape / Motion / Lyrics / Language / Network /
///   Startup / About", right column "Playback / Accent color / Glass / Spotify
///   Connect / Storage / Privacy" (glass has a preview and is taller), so the
///   two columns are roughly balanced in height;
/// - Narrower: a single column, width limited to [_singleColumnMaxWidth].
class _DesktopSettings extends StatelessWidget {
  const _DesktopSettings();

  static const double _twoColumnWidth = 1040;
  static const double _singleColumnMaxWidth = 760;
  static const double _twoColumnMaxWidth = 1240;
  static const double _columnGap = 24;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final twoColumns = constraints.maxWidth >= _twoColumnWidth;
          final body = twoColumns
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ..._accountCards(context),
                          const SizedBox(height: 28),
                          const AppearanceSection(),
                          const TextShapeSection(),
                          const MotionSection(),
                          const LyricsSection(),
                          const TaskbarLyricsSection(),
                          const ExternalLyricsSection(),
                          const HomeWidgetsSection(),
                          const LanguageSection(),
                          const NetworkSection(),
                          const RegionCheckSection(),
                          const StartupSection(),
                          const UpdateSection(),
                          const AboutSection(),
                        ],
                      ),
                    ),
                    const SizedBox(width: _columnGap),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: const [
                          PlaybackSection(),
                          CustomFeaturesSection(),
                          AccentSection(),
                          GlassSection(),
                          ConnectSection(),
                          BackupSection(),
                          StorageSection(),
                          PrivacySection(),
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ..._accountCards(context),
                    const SizedBox(height: 28),
                    ..._singleColumn,
                  ],
                );

          return SingleChildScrollView(
            // Trailing space = the floating playback bar's footprint
            // (MediaQuery bottom padding) + base spacing
            padding: EdgeInsets.fromLTRB(
              32,
              28,
              32,
              MediaQuery.paddingOf(context).bottom + 48,
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: twoColumns
                      ? _twoColumnMaxWidth
                      : _singleColumnMaxWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      context.l10n.commonSettings,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 24),
                    body,
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
