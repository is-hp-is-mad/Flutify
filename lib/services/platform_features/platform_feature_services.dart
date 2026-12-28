import '../media_controls/audio_service_media_controls.dart'
    show ArtworkFileResolver;
import '../media_controls/mpris_media_controls.dart';
import '../media_controls/system_media_controls.dart';
import '../storage/preferences_store.dart';
import 'icon_menu.dart';
import 'menu_bar_player.dart';

/// What the current platform offers outside the app window. A null field means
/// the platform doesn't have it; its setting is then hidden.
class PlatformFeatureServices {
  final MprisMediaControls? mpris;
  final IconMenu? iconMenu;
  final MenuBarPlayer? menuBarPlayer;

  const PlatformFeatureServices({
    this.mpris,
    this.iconMenu,
    this.menuBarPlayer,
  });

  factory PlatformFeatureServices.forPlatform({
    required PreferencesStore store,
    ArtworkFileResolver? artworkFile,
  }) => PlatformFeatureServices(
    mpris: MprisMediaControls.supported
        ? MprisMediaControls(artworkFile: artworkFile)
        : null,
    iconMenu: IconMenu.supported ? IconMenu(store) : null,
    menuBarPlayer: MenuBarPlayer.supported ? MenuBarPlayer() : null,
  );

  bool get isEmpty =>
      mpris == null && iconMenu == null && menuBarPlayer == null;

  /// Those that follow playback the same way as the system media card.
  List<SystemMediaControls> get mediaControls => [?mpris];
}
