import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:provider/provider.dart';

import '../models/app_preferences.dart';
import '../models/playback_context.dart';
import '../providers/appearance_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/connect_provider.dart';
import '../providers/download_provider.dart';
import '../providers/library_provider.dart';
import '../providers/playback_provider.dart';
import '../providers/preferences_provider.dart';
import '../providers/sleep_timer_provider.dart';
import '../providers/spotify_provider.dart';
import '../services/audio/audio_engine.dart';
import '../services/audio/audio_output_service.dart';
import '../services/auth/desktop_session_service.dart';
import '../services/auth/playplay_desktop_auth_service.dart';
import '../services/auth/spotify_auth_service.dart';
import '../services/auth/web_token_service.dart';
import '../services/backup/playlist_backup_service.dart';
import '../services/cache/cache_location.dart';
import '../services/eme/eme_player.dart';
import '../services/lyric_bridge/lyric_metadata_controls.dart';
import '../services/lyrics/amll_ttml_source.dart';
import '../services/lyrics/lrclib_lyrics_source.dart';
import '../services/lyrics/lyrics_resolver.dart';
import '../services/lyrics/netease_translation_source.dart';
import '../services/lyrics/qq_translation_source.dart';
import '../services/lyrics/smart_lyrics_cache.dart';
import '../services/media_controls/connect_media_source.dart';
import '../services/media_controls/media_controls_sync.dart';
import '../services/media_controls/system_media_controls.dart';
import '../services/network/network_proxy.dart';
import '../services/ohos/ohos_features.dart';
import '../services/platform_features/platform_feature_services.dart';
import '../services/playback/playback_region_gate.dart';
import '../services/playback_session_store.dart';
import '../services/protocol/audio_cache_store.dart';
import '../services/protocol/track_audio_loader.dart';
import '../services/spotify_api_service.dart';
import '../services/storage_service.dart';
import '../services/super_screen/super_screen_controls.dart';
import '../services/taskbar_lyrics/taskbar_lyrics_controls.dart';
import '../services/updates/update_service.dart';
import '../services/widget/widget_bridge.dart';
import '../ui/app_automation.dart';
import '../ui/flutify_material_app.dart';
import '../ui/shell/desktop/desktop_window.dart';
import '../ui/widgets/automatic_gateway_binding.dart';
import '../ui/widgets/dynamic_accent_sync.dart';
import '../ui/widgets/playback_session_keeper.dart';
import 'wiring/connect_wiring.dart';
import 'wiring/equalizer_wiring.dart';
import 'wiring/lyrics_preferences_binding.dart';
import 'wiring/network_proxy_sync.dart';
import 'wiring/played_track_recorder.dart';
import 'wiring/update_resume_wiring.dart';

/// The composition root: installs every service and state provider, wires
/// them together, and shows [FlutifyMaterialApp] below them.
///
/// Only the services are passed in (by the bootstrap code or by tests); the
/// state providers are created here. Optional services left null switch the
/// matching feature off, which is how widget tests keep network and platform
/// code out of the way.
class FlutifyApp extends StatelessWidget {
  final StorageService storageService;
  final AudioEngine audioEngine;

  /// EME player (a headless web view; not part of the widget tree).
  final EmePlayer emePlayer;
  final SpotifyApiService spotifyApiService;

  /// Login5 authentication. When null, a default instance is created from
  /// [storageService] (tests can inject a fake).
  final SpotifyAuthService? authService;

  /// Web token service (mints web access tokens from sp_dc + TOTP). When null,
  /// settings hide the web sign-in entry and no Connect receiver runs.
  final WebTokenService? webTokenService;

  /// Sign-in with the Desktop API alone. When null, the sign-in page only
  /// offers the Web sign-in.
  final DesktopSessionService? desktopSession;

  /// Optional Desktop OAuth service for the current Web account.
  final PlayPlayDesktopAuthService? playPlayDesktopAuth;

  /// Source of full-track audio (protocol pipeline). When null, no track can
  /// play and playback reports "please sign in first".
  final TrackAudioSource? trackAudioLoader;

  /// Storage for the last playback session. When null, nothing is restored or
  /// saved.
  final PlaybackSessionStore? playbackSessionStore;

  /// System media controls. When null (tests, unsupported platforms), the app
  /// does not register with the system.
  final SystemMediaControls? mediaControls;

  /// Network proxy policy. When null, settings only show the mode and do not
  /// probe the system proxy.
  final NetworkProxy? networkProxy;
  final CacheLocation? audioCacheLocation;

  /// AMLL TTML word-by-word rich lyrics. When null, AMLL is skipped.
  final AmllTtmlLyricsSource? amllLyrics;

  /// LRCLIB lyrics fallback. When null, only Spotify's own lyrics are used.
  final LrclibLyricsSource? lyricsFallback;

  /// NetEase lyrics translation fallback. When null, NetEase is not queried.
  final NeteaseTranslationSource? lyricsTranslation;

  /// QQ Music lyrics translation, preferred over NetEase. When null, QQ Music
  /// is not queried.
  final QqTranslationSource? qqLyricsTranslation;

  /// Persistent lyrics cache that evicts tracks not played for a while. When
  /// null, lyrics are only cached in memory.
  final SmartLyricsCache? smartLyricsCache;

  /// Taskbar lyrics (Windows). Already part of [mediaControls]; passed here
  /// so the UI can bind its settings and lyrics source.
  final TaskbarLyricsControls? taskbarLyrics;

  /// Bluetooth (car) lyrics and Flyme status-bar lyrics (Android). Already
  /// part of [mediaControls]; passed here so the UI can bind them.
  final LyricMetadataControls? lyricBridge;

  /// Super screen lyrics (computers and Android). Already part of
  /// [mediaControls]; passed here so the UI can bind and open it.
  final SuperScreenControls? superScreen;

  /// Features only HarmonyOS has. Already part of [mediaControls]; passed
  /// here so the UI can bind them. Null on other platforms.
  final OhosFeatures? ohosFeatures;

  /// Android home-screen widget bridge. Pushes playback state to the native
  /// Glance widget from the same diffing point as the media controls. Null on
  /// other platforms.
  final WidgetBridge? widgetBridge;

  /// What the platform offers outside the window (icon menu, menu bar player,
  /// Linux media controls). Null in tests and self-test mode.
  final PlatformFeatureServices? platformFeatures;

  /// Gate that checks the network exit region before playback starts. When
  /// null, no region check happens.
  final PlaybackRegionGate? playbackRegionGate;
  final UpdateService? updateService;
  final AudioOutputBackend? audioOutputBackend;

  /// Whether to register this app as a Spotify Connect receiver.
  final bool enableConnectReceiver;

  /// Open the onboarding flow after sign-in when it has not been completed.
  /// Only the real launch path turns this on; tests and self-test mode leave
  /// it off so it does not cover the screens under test. The entry under
  /// settings is not affected.
  final bool showOnboarding;

  /// Optional external driver, such as the self-test E2E runner.
  final AppAutomation? automation;

  const FlutifyApp({
    super.key,
    required this.storageService,
    required this.audioEngine,
    required this.emePlayer,
    required this.spotifyApiService,
    this.authService,
    this.webTokenService,
    this.desktopSession,
    this.playPlayDesktopAuth,
    this.trackAudioLoader,
    this.playbackSessionStore,
    this.mediaControls,
    this.networkProxy,
    this.audioCacheLocation,
    this.amllLyrics,
    this.lyricsFallback,
    this.lyricsTranslation,
    this.qqLyricsTranslation,
    this.smartLyricsCache,
    this.taskbarLyrics,
    this.lyricBridge,
    this.superScreen,
    this.ohosFeatures,
    this.widgetBridge,
    this.platformFeatures,
    this.playbackRegionGate,
    this.updateService,
    this.audioOutputBackend,
    this.enableConnectReceiver = true,
    this.showOnboarding = false,
    this.automation,
  });

  @override
  Widget build(BuildContext context) {
    // Created with the playback provider, then pointed at Connect once the
    // Connect provider exists.
    MediaControlsSync? mediaSync;
    return MultiProvider(
      providers: [
        ..._storageProviders(),
        ChangeNotifierProvider(
          create: (_) => DownloadProvider(storageService.library)..refresh(),
        ),
        Provider<SpotifyAuthService>(lazy: false, create: (_) => _createAuth()),
        ChangeNotifierProvider(
          create: (ctx) {
            final playback = _createPlayback(ctx);
            final controls = mediaControls;
            if (controls != null) {
              mediaSync = MediaControlsSync(
                playback,
                controls,
                widget: widgetBridge,
                webMediaEvents: Platform.isIOS
                    ? emePlayer.mediaControlEvents
                    : null,
              );
            }
            return playback;
          },
        ),
        ChangeNotifierProvider(
          create: (ctx) => SleepTimerProvider(ctx.read<PlaybackProvider>()),
        ),
        ChangeNotifierProvider(
          create: (_) => LibraryProvider(
            storageService.library,
            source: spotifyApiService.library,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => AppearanceProvider(storageService.preferences),
        ),
        ChangeNotifierProvider(create: (_) => _createPreferences()),
        ChangeNotifierProvider(
          create: (ctx) => PlaylistBackupService(
            storageService.auth,
            storageService.preferences,
            storageService.library,
            library: ctx.read<LibraryProvider>(),
            preferences: ctx.read<PreferencesProvider>(),
            apiService: spotifyApiService,
          ),
        ),
        ChangeNotifierProvider(create: _createSpotify),
        ChangeNotifierProvider<AudioOutputService?>(
          lazy: false,
          create: _createAudioOutput,
        ),
        Provider<TaskbarLyricsControls?>.value(value: taskbarLyrics),
        Provider<DesktopSessionService?>.value(value: desktopSession),
        Provider<PlayPlayDesktopAuthService?>.value(value: playPlayDesktopAuth),
        Provider<LyricMetadataControls?>.value(value: lyricBridge),
        ListenableProvider<SuperScreenControls?>.value(value: superScreen),
        ListenableProvider<OhosFeatures?>.value(value: ohosFeatures),
        Provider<WidgetBridge?>.value(value: widgetBridge),
        Provider<PlatformFeatureServices?>.value(value: platformFeatures),
        Provider<AudioCacheStore?>.value(
          value: trackAudioLoader is AudioCacheStore
              ? trackAudioLoader as AudioCacheStore
              : null,
        ),
        ChangeNotifierProvider(
          lazy: false,
          create: (ctx) => _createConnect(ctx, mediaSync: () => mediaSync),
        ),
        ChangeNotifierProvider(create: _createAuthState),
      ],
      child: PlaybackSessionKeeper(
        onInactive: Platform.isIOS
            ? () => mediaSync?.refreshLocalControls(
                emePlayer.refreshIosMediaControls,
              )
            : null,
        child: AutomaticGatewayBinding(
          regionGate: playbackRegionGate,
          child: DynamicAccentSync(
            child: FlutifyMaterialApp(
              automation: automation,
              showOnboarding: showOnboarding,
            ),
          ),
        ),
      ),
    );
  }

  /// Storage and plain service instances, exposed as-is to the widget tree.
  List<InheritedProvider<Object?>> _storageProviders() => [
    Provider<StorageService>.value(value: storageService),
    Provider<AuthSessionStore>.value(value: storageService.auth),
    Provider<PreferencesStore>.value(value: storageService.preferences),
    Provider<PlaybackPrefsStore>.value(value: storageService.playback),
    Provider<CachePrefsStore>.value(value: storageService.cache),
    Provider<LibraryCacheStore>.value(value: storageService.library),
    Provider<UpdateStateStore>.value(value: storageService.updates),
    ListenableProvider<UpdateService?>.value(value: updateService),
    Provider<AudioEngine>.value(value: audioEngine),
    Provider<EmePlayer>.value(value: emePlayer),
    Provider<SpotifyApiService>.value(value: spotifyApiService),
    if (webTokenService != null)
      Provider<WebTokenService>.value(value: webTokenService!),
    Provider<NetworkProxy?>.value(value: networkProxy),
    ListenableProvider<CacheLocation?>.value(value: audioCacheLocation),
  ];

  SpotifyAuthService _createAuth() {
    final auth = authService ?? SpotifyAuthService(storageService.auth);
    spotifyApiService.attachAuth(auth);
    DesktopWindow.addBeforeCloseHook(
      auth.settle,
      timeout: const Duration(seconds: 5),
    );
    return auth;
  }

  static void _iosTransition(bool active) {
    const channel = MethodChannel('com.flutify/playback_transition');
    channel.invokeMethod<void>('setActive', active).ignore();
  }

  PlaybackProvider _createPlayback(BuildContext ctx) {
    final playback = PlaybackProvider(
      audioEngine,
      storageService.playback,
      audioLoader: trackAudioLoader,
      downloads: ctx.read<DownloadProvider>(),
      onTransition: Platform.isIOS ? _iosTransition : null,
      sessionStore: playbackSessionStore,
      regionGate: playbackRegionGate,
      defaultRepeatMode: AppPreferences.decode(
        storageService.preferences.preferencesJson,
      ).defaultRepeatMode,
    );
    // When the queue runs out, continue with the radio of the last track.
    playback.autoplaySource = (seed) async {
      final radio = await spotifyApiService.getSongRadio(seed);
      final full = await spotifyApiService.getPlaylist(radio.id);
      return (
        tracks: full.tracks,
        context: PlaybackContext.radio(
          seed.name,
          uri: full.uri.isNotEmpty ? full.uri : 'spotify:playlist:${radio.id}',
        ),
      );
    };
    DesktopWindow.addBeforeCloseHook(playback.flushSession);
    wireResumeAfterUpdate(
      updateService: updateService,
      updateState: storageService.updates,
      playback: playback,
      auth: ctx.read<SpotifyAuthService>(),
    );
    return playback;
  }

  PreferencesProvider _createPreferences() {
    final preferences = PreferencesProvider(storageService.preferences);
    final bridge = widgetBridge;
    if (bridge != null) {
      unawaited(bridge.syncLanguage(preferences.prefs.language));
      preferences.addListener(
        () => unawaited(bridge.syncLanguage(preferences.prefs.language)),
      );
    }
    bindEqualizer(preferences: preferences, engine: audioEngine);
    final proxy = networkProxy;
    if (proxy != null) {
      bindNetworkProxyToPreferences(
        preferences: preferences,
        proxy: proxy,
        store: storageService.preferences,
      );
    }
    return preferences;
  }

  SpotifyProvider _createSpotify(BuildContext ctx) {
    final preferences = ctx.read<PreferencesProvider>();
    final playback = ctx.read<PlaybackProvider>();
    amllLyrics?.mirrorUrlProvider = () => preferences.prefs.amllMirrorUrl;
    final smartCache = smartLyricsCache;
    final spotify = SpotifyProvider(
      spotifyApiService,
      storageService.library,
      smartLyricsCache: smartCache,
      lyricsCacheTtlDays: () => preferences.prefs.lyricsCacheTtlDays,
      lyricsPreliminaryGrace: const Duration(milliseconds: 1500),
      lyrics: _createLyricsResolver(preferences),
    );
    if (smartCache != null) {
      DesktopWindow.addBeforeCloseHook(smartCache.flush);
      audioCacheLocation?.addListener(
        () => unawaited(smartCache.initialize(forceReload: true)),
      );
      recordLocalPlays(playback: playback, spotify: spotify);
    }
    bindLyricsPreferences(preferences: preferences, spotify: spotify);
    return spotify;
  }

  LyricsResolver _createLyricsResolver(PreferencesProvider preferences) {
    AppPreferences prefs() => preferences.prefs;
    return LyricsResolver(
      spotifyApiService.getLyrics,
      amllTtml: amllLyrics,
      fallback: lyricsFallback,
      richLyricsEnabled: () => prefs().richLyricsEnabled,
      fallbackEnabled: () => prefs().lyricsFallback,
      preferRichLyrics: () =>
          prefs().richLyricsEnabled && prefs().lyricsPreferRich,
      translation: lyricsTranslation,
      qqTranslation: qqLyricsTranslation,
      translationEnabled: () => prefs().lyricsBilingual,
      pronunciationEnabled: () =>
          prefs().richLyricsEnabled && prefs().lyricsAutoPronunciation,
      sourceOrder: () => prefs().lyricsSourceOrder,
    );
  }

  AudioOutputService? _createAudioOutput(BuildContext ctx) {
    if (!AudioOutputService.platformSupported) return null;
    final preferences = ctx.read<PreferencesProvider>();
    return AudioOutputService(
      audioOutputBackend ?? MediaKitAudioOutputBackend(),
      initial: preferences.prefs.audioOutputDevice,
      onSelected: (id) =>
          preferences.update(preferences.prefs.copyWith(audioOutputDevice: id)),
      labelSink: (label) => unawaited(EmePlayer.setOutputDeviceLabel(label)),
    );
  }

  /// [mediaSync] is read only after the playback provider exists, because
  /// creating that provider is what creates the media controls sync.
  ConnectProvider _createConnect(
    BuildContext ctx, {
    required MediaControlsSync? Function() mediaSync,
  }) {
    final playback = ctx.read<PlaybackProvider>();
    final preferences = ctx.read<PreferencesProvider>();
    final auth = ctx.read<SpotifyAuthService>();
    final connect = ConnectProvider(
      spotifyApiService.connect,
      available: () =>
          spotifyApiService.supportsConnect && preferences.prefs.connectEnabled,
      resolveTrack: spotifyApiService.getTrackByUri,
      resolveContextName: spotifyApiService.getContextName,
    );
    // While another device plays, the system media controls show and steer it.
    mediaSync()?.override = ConnectMediaSource(connect, playback);
    playback.addListener(() {
      if (playback.isPlaying) connect.localPlaybackStarted();
    });
    if (smartLyricsCache != null) {
      recordRemotePlays(
        connect: connect,
        spotify: () => ctx.read<SpotifyProvider>(),
      );
    }
    final remotePlay = ConnectRemotePlay(
      connect: connect,
      playback: playback,
      auth: auth,
      preferences: preferences,
    );
    playback.remotePlay = remotePlay.call;
    playback.remoteReorder = remotePlay.reorder;
    if (enableConnectReceiver) {
      remotePlay.receiverHost = startConnectReceiver(
        connect: connect,
        playback: playback,
        preferences: preferences,
        tokens: webTokenService,
        sessionStore: storageService.auth,
        auth: auth,
        api: spotifyApiService,
      );
      if (desktopSession != null) {
        startConnectDevice(
          connect: connect,
          playback: playback,
          preferences: preferences,
          sessionStore: storageService.auth,
          api: spotifyApiService,
        );
      }
    } else {
      connect.receiverDeviceId = storageService.auth.receiverDeviceId;
    }
    return connect;
  }

  AuthProvider _createAuthState(BuildContext ctx) {
    late final AuthProvider auth;
    auth = AuthProvider(ctx.read<SpotifyAuthService>())
      ..onSessionChanged = () {
        ctx.read<SpotifyProvider>().loadInitialData();
        ctx.read<LibraryProvider>().refresh();
        ctx.read<ConnectProvider>().sessionChanged();
        if (!auth.isSignedIn) {
          unawaited(ctx.read<PlaybackProvider>().discardSession());
          // Pinned lyrics sources are keyed by track id; do not hand them to
          // the next account that signs in.
          ctx.read<SpotifyProvider>().clearLyricsSourcePins();
        }
      };
    return auth;
  }
}
