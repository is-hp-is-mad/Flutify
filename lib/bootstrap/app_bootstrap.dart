import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:path_provider/path_provider.dart';

import '../app/flutify_app.dart';
import '../core/platform/flutify_platform.dart';
import '../core/platform/tv_mode.dart';
import '../core/rust_core.dart';
import '../core/utils/local_device_name.dart';
import '../core/utils/system_ui_setup.dart';
import '../models/app_preferences.dart';
import '../models/appearance.dart';
import '../self_test/e2e_runner.dart';
import '../self_test/launch_args.dart';
import '../self_test/mock_services.dart';
import '../self_test/mock_super_screen_platform.dart';
import '../services/audio/audio_engine.dart';
import '../services/audio/routed_audio_engine.dart';
import '../services/audio_player_service.dart';
import '../services/auth/desktop_session_service.dart';
import '../services/auth/login_region_check.dart';
import '../services/auth/playplay_desktop_auth_service.dart';
import '../services/auth/session_http_client.dart';
import '../services/auth/spotify_auth_service.dart';
import '../services/auth/web_token_service.dart';
import '../services/backup/playlist_backup_service.dart';
import '../services/cache/artwork_cache.dart';
import '../services/cache/cache_directory_access.dart';
import '../services/cache/cache_location.dart';
import '../services/diagnostics/android_log_storage.dart';
import '../services/eme/eme_audio_engine.dart';
import '../services/eme/eme_player.dart';
import '../services/eme/license_client.dart';
import '../services/eme/native_drm_audio_engine.dart';
import '../services/eme/native_drm_player.dart';
import '../services/eme/unsupported_drm_audio_engine.dart';
import '../services/immersive/immersive_glass.dart';
import '../services/lyric_bridge/lyric_bridge_channel.dart';
import '../services/lyric_bridge/lyric_metadata_controls.dart';
import '../services/lyrics/amll_ttml_source.dart';
import '../services/lyrics/lrclib_client.dart';
import '../services/lyrics/lrclib_lyrics_source.dart';
import '../services/lyrics/lyrics_disk_cache.dart';
import '../services/lyrics/netease_client.dart';
import '../services/lyrics/netease_translation_source.dart';
import '../services/lyrics/qq_music_client.dart';
import '../services/lyrics/qq_translation_source.dart';
import '../services/lyrics/smart_lyrics_cache.dart';
import '../services/media_controls/multi_media_controls.dart';
import '../services/media_controls/system_media_controls.dart';
import '../services/network/http2_client.dart';
import '../services/network/network_proxy.dart';
import '../services/network/system_proxy_channel.dart';
import '../services/network/windows_trust_store.dart';
import '../services/ohos/ohos_features.dart';
import '../services/ohos/ohos_features_channel.dart';
import '../services/platform_features/platform_feature_services.dart';
import '../services/playback/playback_region_gate.dart';
import '../services/playback_session_store.dart';
import '../services/protocol/eme_track_audio_source.dart';
import '../services/protocol/playplay_track_audio_source.dart';
import '../services/spotify_api_service.dart';
import '../services/storage_service.dart';
import '../services/super_screen/super_screen_channel.dart';
import '../services/super_screen/super_screen_controls.dart';
import '../services/taskbar_lyrics/taskbar_lyrics_channel.dart';
import '../services/taskbar_lyrics/taskbar_lyrics_controls.dart';
import '../services/updates/update_installer.dart';
import '../services/updates/update_service.dart';
import '../services/widget/widget_bridge.dart';
import '../ui/shell/desktop/desktop_window.dart';
import '../ui/widgets/hyper_icons.dart';

bool _savedHyperMaterial(PreferencesStore preferences) {
  try {
    final json = jsonDecode(preferences.appearanceJson);
    return json is Map<String, dynamic> &&
        AppearanceSettings.fromJson(json).glassMaterial == GlassMaterial.hyper;
  } catch (_) {
    return false;
  }
}

Future<Widget> _initializeMockApp(
  ValueChanged<String> reportStage,
  LaunchArgs launchArgs,
) async {
  reportStage('Preparing mock self-test environment');
  await RustCore.initialize();
  await TvMode.initialize();
  await SystemUiSetup.instance.apply();
  await ImmersiveGlass.instance.initialize();

  reportStage('Initializing mock data and local cover server');
  final mock = await MockBootstrap.create();

  reportStage('Preparing window');
  await DesktopWindow.init(mock.storageService.preferences);
  DesktopWindow.addBeforeCloseHook(() => mock.coverServer.close());

  // Computers only. The self test needs a second display, which CI machines
  // lack.
  final mobile = FlutifyPlatform.isMobile;
  final testScreens = mobile || launchArgs.e2eOutputDir == null
      ? null
      : MockSuperScreenPlatform();
  final superScreen = mobile
      ? null
      : SuperScreenControls(testScreens ?? MethodChannelSuperScreen());

  final e2eRunner = launchArgs.e2eOutputDir == null
      ? null
      : E2ERunner(
          requestedOutputDir: launchArgs.e2eOutputDir!,
          bootstrap: mock,
          superScreen: testScreens,
          onCompleteExit: (_) async {
            if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
              await DesktopWindow.quit();
              await Future<void>.delayed(const Duration(milliseconds: 600));
              await ServicesBinding.instance.exitApplication(
                ui.AppExitType.required,
              );
            } else {
              await SystemNavigator.pop();
            }
          },
        );

  return FlutifyApp(
    mediaControls: superScreen == null
        ? null
        : MultiMediaControls([superScreen]),
    superScreen: superScreen,
    storageService: mock.storageService,
    audioEngine: mock.audioEngine,
    emePlayer: mock.emePlayer,
    spotifyApiService: mock.spotifyApiService,
    authService: mock.authService,
    webTokenService: WebTokenService(
      mock.storageService.auth,
      MockOfflineHttpClient(),
    ),
    trackAudioLoader: mock.trackAudioLoader,
    playbackSessionStore: mock.playbackSessionStore,
    networkProxy: NetworkProxy.instance,
    audioCacheLocation: mock.audioCacheLocation,
    playbackRegionGate: mock.playbackRegionGate,
    updateService: mock.updateService,
    audioOutputBackend: mock.audioOutputBackend,
    enableConnectReceiver: false,
    automation: e2eRunner,
  );
}

/// Whether a song that iOS stopped may play on by itself, see
/// `PlaybackInterruption` in AppDelegate.swift.
Future<bool> _iosMayPlayOn() async {
  const channel = MethodChannel('com.flutify/playback_transition');
  final answer = await channel.invokeMapMethod<String, Object?>('interruption');
  debugPrint('[ios-play] 能不能接着放：$answer');
  return answer?['mayPlayOn'] == true;
}

/// Records how long a startup subtask takes, so the log shows where the time
/// goes.
Future<void> _timedStep(String name, Future<void> Function() step) async {
  final watch = Stopwatch()..start();
  try {
    await step();
  } finally {
    debugPrint('[Startup]   $name: ${watch.elapsedMilliseconds}ms');
  }
}

/// Wires up app startup dependencies: prepares, in order, the runtime
/// environment, persistent storage, network proxy, DRM audio engine, media
/// controls and cache directories.
Future<Widget> initializeFlutifyApp(
  ValueChanged<String> reportStage,
  LaunchArgs launchArgs,
) async {
  if (launchArgs.mockMode) {
    return _initializeMockApp(reportStage, launchArgs);
  }
  reportStage('Preparing runtime');
  unawaited(AndroidLogStorage.refreshAndApply());
  await _timedStep('TLS root certificates', WindowsTrustStore.initialize);

  // just_audio has no Windows / Linux implementation of its own, so the
  // media_kit backend must be registered before any AudioPlayer is created;
  // Android / iOS / HarmonyOS do not use libmpv / media_kit.
  if (Platform.isWindows || Platform.isLinux) {
    JustAudioMediaKit.ensureInitialized();
  }

  // Rust core (pilot: LRC parsing); on failure every call site falls back to
  // the Dart implementation automatically
  await _timedStep('Rust core', RustCore.initialize);

  await TvMode.initialize();

  // Transparent system bars with content drawn edge-to-edge; FlutifyApp sets
  // the icon brightness from the current theme.
  // Phones are locked to portrait (tablets / desktop are not). When the media
  // service starts the app in the background these two calls get no reply, so
  // move on after a timeout and apply them again once the UI is up; see
  // SystemUiSetup.
  await SystemUiSetup.instance.apply();
  await ImmersiveGlass.instance.initialize();

  reportStage('Loading settings');
  final storageService = await StorageService.init();
  // Soft-light glass icons must be in place before the first frame, otherwise
  // Material icons flash briefly at startup
  if (_savedHyperMaterial(storageService.preferences)) {
    await HyperIcons.ensure();
  }
  if (FlutifyPlatform.supportsInAppWebView || FlutifyPlatform.isLinuxDesktop) {
    storageService.auth.clearWebViewCookies = EmePlayer.clearSessionCookies;
    try {
      await storageService.auth.retryCookieCleanup();
    } catch (_) {
      debugPrint('[auth] WebView Cookie 清理未完成，下次登录前重试');
    }
  }
  await CacheDirectoryAccess.restore();

  installMacOSSystemProxyReader();
  installWindowsSystemProxyReader();
  installOhosSystemProxyReader();
  ProxyHttpOverrides.install(NetworkProxy.instance);
  ProxyHttpOverrides.certificateRejectionLogger = debugPrint;
  if (Platform.isWindows) {
    ProxyHttpOverrides.certificateRejectionHandler = (certificate) =>
        unawaited(WindowsTrustStore.learnRootFor(certificate));
  }
  reportStage('Configuring network');
  await loadLocalDeviceName();
  final initialPrefs = AppPreferences.decode(
    storageService.preferences.preferencesJson,
  );
  await NetworkProxy.instance
      .configure(
        mode: initialPrefs.proxyMode,
        proxyHost: initialPrefs.proxyHost,
        proxyPort: initialPrefs.proxyPort,
        gateway: initialPrefs.gateway,
        proxyUsername: initialPrefs.proxyUsername,
        proxyPassword: storageService.preferences.proxyPassword,
      )
      .timeout(const Duration(milliseconds: 1500), onTimeout: () {});

  reportStage('Initializing audio service');
  final audioPlayerService = AudioPlayerService();
  final spotifyApiService = SpotifyApiService(storageService.auth);
  final authService = SpotifyAuthService(storageService.auth);
  final desktopSession = DesktopSessionService(storageService.auth);
  authService.attachDesktopSession(desktopSession);

  // --- EME (Widevine) full-track playback path ---
  final webTokenService = WebTokenService(storageService.auth);
  final emePlayer = EmePlayer();
  if (Platform.isIOS) emePlayer.mayPlayOn = _iosMayPlayOn;
  // iOS can suspend the app during sign-in. Bind its loopback listener
  // just before the first WebView load instead of keeping an idle socket.
  if (!Platform.isIOS) {
    reportStage('Starting local playback service');
    await emePlayer.init();
  }
  final licenseClient = WidevineLicenseClient(
    client: SessionHttpClient(storageService.auth, appHttpClient()),
    webToken: webTokenService.ensureWebAccessToken,
    clientToken: authService.ensureClientToken,
  );
  // Skipped tracks must not use up license requests (Spotify limits them)
  Future<Uint8List> postLicense(Uint8List request) {
    final generation = emePlayer.playGeneration;
    return licenseClient.postLicense(
      request,
      isWanted: () => emePlayer.playGeneration == generation,
    );
  }

  final AudioEngine drmEngine;
  if (FlutifyPlatform.isOhos) {
    // HarmonyOS DRM audio decryption is intentionally omitted; local/non-DRM
    // playback still routes through AudioPlayerService (just_audio).
    drmEngine = UnsupportedDrmAudioEngine();
  } else if (Platform.isAndroid) {
    drmEngine = NativeDrmAudioEngine(
      server: emePlayer,
      player: NativeDrmPlayer(),
      licensePoster: postLicense,
      certFetcher: licenseClient.fetchCert,
    );
  } else {
    await EmePlayer.ensureEnvironment();
    final webEngine = EmeAudioEngine(
      player: emePlayer,
      licensePoster: postLicense,
      certFetcher: licenseClient.fetchCert,
      initialize: () async {
        EmePlayer.hlsJsSource = await rootBundle.loadString(
          'assets/js/hls.min.js',
        );
        await EmePlayer.ensureEnvironment();
        await emePlayer.start();
      },
    );
    drmEngine = webEngine;
  }
  final audioEngine = RoutedAudioEngine(
    local: audioPlayerService,
    eme: drmEngine,
  );

  reportStage('Resolving app directory');
  final supportDir = await getApplicationSupportDirectory();
  PlaylistBackupService.defaultDiskFile = File(
    '${supportDir.path}${Platform.pathSeparator}playlist_backups.json',
  );
  final legacyArtworkDirectory =
      '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}libCachedImageData';
  final audioCacheLocation = CacheLocation(
    storageService.cache,
    supportDir.path,
    legacyArtworkDirectory: legacyArtworkDirectory,
  );
  reportStage('Preparing cache directory');
  await audioCacheLocation.initialize();
  final artworkCache = ArtworkCache(audioCacheLocation);
  final sessionStore = FilePlaybackSessionStore(
    File('${supportDir.path}${Platform.pathSeparator}playback_session.json'),
  );

  reportStage('Preparing window');
  await DesktopWindow.init(storageService.preferences);
  DesktopWindow.addBeforeCloseHook(EmePlayer.disposeExternalBrowser);

  reportStage('Connecting system media controls');
  final systemControls = await SystemMediaControls.create(
    iosNowPlaying: emePlayer.updateNowPlaying,
    artworkFile: (url) async => (await artworkCache.getSingleFile(url)).path,
    artworkCache: artworkCache,
  );
  final taskbarLyrics = Platform.isWindows
      ? TaskbarLyricsControls(MethodChannelTaskbarLyrics())
      : null;
  final lyricBridge =
      (Platform.isAndroid || Platform.isIOS) && systemControls != null
      ? LyricMetadataControls(systemControls, MethodChannelLyricBridge())
      : null;
  final widgetBridge = FlutifyPlatform.isMobile
      ? WidgetBridge(
          canPin: Platform.isAndroid || FlutifyPlatform.isOhos,
          artworkFile: (url) async =>
              (await artworkCache.getSingleFile(url)).path,
        )
      : null;
  final superScreen = Platform.isIOS
      ? null
      : SuperScreenControls(MethodChannelSuperScreen());
  final ohosFeatures = FlutifyPlatform.isOhos
      ? OhosFeatures(MethodChannelOhosFeatures())
      : null;
  final platformFeatures = PlatformFeatureServices.forPlatform(
    store: storageService.preferences,
    artworkFile: (url) async => (await artworkCache.getSingleFile(url)).path,
  );
  final allControls = [
    ?lyricBridge ?? systemControls,
    ?taskbarLyrics,
    ?ohosFeatures,
    ?superScreen,
    ...platformFeatures.mediaControls,
  ];
  final mediaControls = switch (allControls) {
    [] => null,
    [final only] => only,
    _ => MultiMediaControls(allControls),
  };

  final amllLyrics = AmllTtmlLyricsSource(
    appHttpClient(),
    useRustBackend: true,
    cache: LyricsDiskCache(
      audioCacheLocation.lyricsDirectory,
      directoryProvider: () => audioCacheLocation.lyricsDirectory,
      lock: audioCacheLocation.lock,
    ),
  );
  final lyricsFallback = LrclibLyricsSource(
    LrclibClient(appHttpClient(), useRustBackend: true),
    cache: LyricsDiskCache(
      audioCacheLocation.lyricsDirectory,
      directoryProvider: () => audioCacheLocation.lyricsDirectory,
      lock: audioCacheLocation.lock,
    ),
  );
  final qqLyricsTranslation = QqTranslationSource(
    QqMusicClient(appHttpClient(), useRustBackend: true),
    cache: LyricsDiskCache(
      audioCacheLocation.lyricsDirectory,
      directoryProvider: () => audioCacheLocation.lyricsDirectory,
      lock: audioCacheLocation.lock,
    ),
  );
  final lyricsTranslation = NeteaseTranslationSource(
    NeteaseClient(appHttpClient(), useRustBackend: true),
    cache: LyricsDiskCache(
      audioCacheLocation.lyricsDirectory,
      directoryProvider: () => audioCacheLocation.lyricsDirectory,
      lock: audioCacheLocation.lock,
    ),
  );
  final smartLyricsCache = SmartLyricsCache(
    audioCacheLocation.lyricsDirectory,
    directoryProvider: () => audioCacheLocation.lyricsDirectory,
    lock: audioCacheLocation.lock,
    sourceCaches: [
      amllLyrics.cache!,
      lyricsFallback.cache!,
      qqLyricsTranslation.cache!,
      lyricsTranslation.cache!,
    ],
  );

  final emeTrackSource = EmeTrackAudioSource(
    setupTimeout: Platform.isIOS ? const Duration(seconds: 7) : null,
    client: SessionHttpClient(storageService.auth, appHttpClient()),
    cacheDirectory: supportDir.path,
    cacheDirectoryProvider: () =>
        audioCacheLocation.rootFor(CacheCategory.audio),
    playingPath: () => emePlayer.currentAudioPath,
    cacheLock: audioCacheLocation.lock,
    webSessionReady: () => webTokenService.hasSpDc,
    accessToken: () async {
      try {
        await authService.ensureAccessToken();
      } catch (_) {}
      return storageService.auth.accessToken;
    },
    clientToken: () => authService.ensureClientToken(),
    clientHeaders: () => authService.clientHeaders,
  );

  bool desktopApiEnabled() => AppPreferences.decode(
    storageService.preferences.preferencesJson,
  ).useDesktopPlayPlayApi;

  bool debugSaveDesktopOgg() => AppPreferences.decode(
    storageService.preferences.preferencesJson,
  ).debugSaveDesktopOgg;

  final playPlayDesktopAuth = PlayPlayDesktopAuthService(
    storageService.auth,
    isEnabled: desktopApiEnabled,
    // A Desktop OAuth 401 must never invalidate a valid Web session.
    client: appHttpClient(),
  );
  // Wait for any in-flight Desktop refresh token rotation to finish writing
  // before the window exits (prevents invalid_grant on next launch).
  DesktopWindow.addBeforeCloseHook(
    playPlayDesktopAuth.settle,
    timeout: const Duration(seconds: 3),
  );
  spotifyApiService.attachDesktopAuth(playPlayDesktopAuth);
  // Does nothing unless the user has turned on Desktop API playback
  unawaited(playPlayDesktopAuth.tryImportLocalDbrts());

  final trackAudioSource = PlayPlayTrackAudioSource(
    desktopAuth: playPlayDesktopAuth,
    authService: authService,
    fallback: emeTrackSource,
    cacheDirectory: supportDir.path,
    useDesktopApi: desktopApiEnabled,
    debugSaveOgg: debugSaveDesktopOgg,
    debugOggDirectoryProvider: () => AndroidLogStorage.resolveDebugOggDirectory(
      audioCacheLocation.rootFor(CacheCategory.audio),
    ),
    cacheDirectoryProvider: () =>
        audioCacheLocation.rootFor(CacheCategory.audio),
    cacheLock: audioCacheLocation.lock,
    // Use appHttpClient directly so a Desktop token 401 never invalidates the
    // Web session; PlayPlayTrackAudioSource handles Desktop 401 retry itself.
    client: appHttpClient(),
  );

  audioCacheLocation.audioInUse = trackAudioSource.isCacheFileInUse;
  audioCacheLocation.prepareLegacyArtwork = () =>
      ArtworkCache.prepareLegacy(audioCacheLocation.legacyArtworkDirectory!);
  audioCacheLocation.prepareLyricsMigration = smartLyricsCache.flushUnlocked;
  reportStage('Migrating old cache');
  await audioCacheLocation.resumeMigrations();
  trackAudioSource.maxCacheBytes =
      storageService.cache.audioCacheLimitMb * 1024 * 1024;
  audioCacheLocation.addListener(() => unawaited(trackAudioSource.trimCache()));
  audioCacheLocation.artworkMaintenance = artworkCache.maintain;
  CachedNetworkImageProvider.defaultCacheManager = artworkCache;

  final playbackRegionGate = PlaybackRegionGate(
    enabled: () => AppPreferences.decode(
      storageService.preferences.preferencesJson,
    ).regionCheckEnabled,
    recheckOnNetworkChange: () => AppPreferences.decode(
      storageService.preferences.preferencesJson,
    ).regionCheckOnNetworkChange,
    skipThisRun: () => LoginRegionCheck.skippedThisRun,
  );
  EmePlayer.environmentReady = playbackRegionGate.attachEnvironment;
  unawaited(playbackRegionGate.warmUp());

  return FlutifyApp(
    storageService: storageService,
    audioEngine: audioEngine,
    emePlayer: emePlayer,
    spotifyApiService: spotifyApiService,
    authService: authService,
    webTokenService: webTokenService,
    desktopSession: desktopSession,
    playPlayDesktopAuth: playPlayDesktopAuth,
    trackAudioLoader: trackAudioSource,
    playbackSessionStore: sessionStore,
    mediaControls: mediaControls,
    networkProxy: NetworkProxy.instance,
    audioCacheLocation: audioCacheLocation,
    amllLyrics: amllLyrics,
    lyricsFallback: lyricsFallback,
    lyricsTranslation: lyricsTranslation,
    qqLyricsTranslation: qqLyricsTranslation,
    smartLyricsCache: smartLyricsCache,
    taskbarLyrics: taskbarLyrics,
    superScreen: superScreen,
    ohosFeatures: ohosFeatures,
    lyricBridge: lyricBridge,
    widgetBridge: widgetBridge,
    platformFeatures: platformFeatures,
    playbackRegionGate: playbackRegionGate,
    showOnboarding: true,
    updateService: UpdateService(
      storage: storageService.updates,
      installer: PlatformUpdateInstaller(
        closeWindows: DesktopWindow.closeForUpdate,
      ),
    ),
  );
}
