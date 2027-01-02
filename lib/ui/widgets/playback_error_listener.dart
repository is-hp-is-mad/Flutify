import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/platform/flutify_platform.dart';
import '../../core/platform/tv_mode.dart';
import '../../l10n/l10n.dart';
import '../../models/playback_retry.dart';
import '../../models/track_playback_exception.dart';
import '../../providers/auth_provider.dart';
import '../../providers/playback_provider.dart';
import '../../services/audio/audio_engine.dart';
import '../../services/auth/login_region_check.dart';
import '../../services/eme/fairplay.dart';
import '../../services/eme/webview_runtime.dart';
import '../../services/network/network_failure.dart';
import '../navigation/app_routes.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/web_login_screen.dart';
import '../tv/tv_menu.dart';
import 'flutify_dialog.dart';
import 'toast/app_toast.dart';

/// Subscribes to [PlaybackProvider.playbackErrors] and shows an [AppToast]
/// for every playback failure.
///
/// - Not signed in: asks the user to sign in, with a `登录` button;
/// - Unplayable: says which track cannot play and whether it was skipped
///   automatically; when several tracks in a row failed and playback was
///   paused automatically, adds a `下一首` button;
/// - Network error: asks the user to check the network, with a `重试` button
///   (replays the current track);
/// - Spotify rate limit: says so and that waiting helps, since checking the
///   network would not.
///
/// Lives inside the [MainShell] Scaffold, shared by desktop and mobile.
class PlaybackErrorListener extends StatefulWidget {
  final Widget child;

  const PlaybackErrorListener({super.key, required this.child});

  @override
  State<PlaybackErrorListener> createState() => _PlaybackErrorListenerState();
}

class _PlaybackErrorListenerState extends State<PlaybackErrorListener> {
  StreamSubscription<PlaybackError>? _subscription;
  late PlaybackProvider _playback;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _retryToast;

  @override
  void initState() {
    super.initState();
    _playback = context.read<PlaybackProvider>();
    _subscription = _playback.playbackErrors.listen(_show);
    _playback.retryNotifier.addListener(_showRetry);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _playback.retryNotifier.removeListener(_showRetry);
    super.dispose();
  }

  void _showRetry() {
    if (!mounted) return;
    _retryToast?.close();
    _retryToast = null;
    final retry = _playback.retryNotifier.value;
    if (retry == null) return;
    final l10n = context.l10n;
    final total = retry.throttled
        ? PlaybackRetry.throttleLimit
        : PlaybackRetry.limit;
    final seconds = retry.delay.inSeconds;
    final String message;
    if (!retry.waiting) {
      message = l10n.playbackRetryRunning(retry.attempt, total);
    } else if (retry.throttled) {
      message = l10n.playbackRetryThrottled(retry.attempt, total, seconds);
    } else {
      message = l10n.playbackRetryWaiting(retry.attempt, total, seconds);
    }
    _retryToast = AppToast.show(
      context,
      message,
      icon: retry.throttled ? Icons.schedule_rounded : Icons.wifi_off_rounded,
      // A remote control has a pause key and can't get to a toast
      actionLabel: TvMode.isActive ? null : l10n.commonCancel,
      onAction: _playback.pause,
      duration: retry.waiting
          ? retry.delay + const Duration(seconds: 1)
          : const Duration(minutes: 1),
    );
  }

  /// Opens the unified sign-in page (web sign-in + seamless desktop
  /// authorization); on success, shows a toast and retries the current track.
  Future<void> _openWebLogin(PlaybackProvider playback) async {
    final result = await WebLoginScreen.open(context);
    if (!mounted || !(result?.webSignedIn ?? false)) return;
    AppToast.show(
      context,
      context.l10n.webLoginSuccess,
      icon: Icons.check_circle_rounded,
      tone: ToastTone.success,
    );
    await playback.togglePlayPause();
  }

  /// Leaves the Desktop session for the sign-in page, once the user agrees.
  Future<void> _switchToWebLogin() async {
    final l10n = context.l10n;
    final confirmed = await showConfirmDialog(
      context,
      title: l10n.webLoginAction,
      message: l10n.loginSwitchToWebMessage,
      confirmLabel: l10n.accountSignOutConfirm,
    );
    if (confirmed && mounted) await LoginScreen.signInAgain(context);
  }

  void _show(PlaybackError error) {
    if (!mounted) return;
    // The player is still backing off and retrying this track (the
    // `正在重试` banner already explains it): skip the error toast this time
    // so a dropped stream does not cover the retry banner.
    if (error.retryable) return;
    final l10n = context.l10n;
    final track = error.track.name;
    final playback = context.read<PlaybackProvider>();
    final refusal = _licenseRefusal(error);
    final outdatedWebView = refusal?.outdatedWebView;

    final (
      String message,
      IconData icon,
      ToastTone tone,
      String? actionLabel,
      VoidCallback? onAction,
    ) = switch (error.kind) {
      // Several tracks in a row were unplayable and playback was paused per
      // settings: offer `下一首` so the user can continue manually
      TrackPlaybackFailure.unavailable when error.autoPaused => (
        l10n.playbackErrorAutoPaused(error.consecutiveFailures),
        Icons.pause_circle_rounded,
        ToastTone.warning,
        l10n.playerNext,
        playback.nextTrack,
      ),
      TrackPlaybackFailure.notSignedIn => (
        l10n.playbackErrorSignIn,
        Icons.lock_rounded,
        ToastTone.info,
        l10n.shellSignIn,
        () => LoginScreen.open(context),
      ),
      // A Desktop session has no Web session on purpose: only suggest
      // switching to Web login on platforms that actually support embedded
      // WebView/Widevine/FairPlay DRM (never on HarmonyOS).
      TrackPlaybackFailure.webSignInRequired
          when context.read<AuthProvider>().isDesktopSession &&
              FlutifyPlatform.supportsEmbeddedDrm =>
        (
          l10n.playbackErrorDesktopSession,
          Icons.lock_rounded,
          ToastTone.info,
          l10n.webLoginAction,
          () => unawaited(_switchToWebLogin()),
        ),
      TrackPlaybackFailure.webSignInRequired
          when context.read<AuthProvider>().isDesktopSession =>
        (
          l10n.playbackErrorNetwork(track),
          Icons.wifi_off_rounded,
          ToastTone.error,
          l10n.commonRetry,
          playback.togglePlayPause,
        ),
      // Missing sp_dc (web sign-in state): guide the user through web sign-in,
      // after which playback can be retried
      TrackPlaybackFailure.webSignInRequired => (
        l10n.playbackErrorWebSignIn,
        Icons.key_rounded,
        ToastTone.info,
        l10n.webLoginAction,
        () => _openWebLogin(playback),
      ),
      TrackPlaybackFailure.unavailable => (
        error.skipped
            ? l10n.playbackErrorSkipped(track)
            : l10n.playbackErrorUnavailable(track),
        Icons.music_off_rounded,
        ToastTone.warning,
        null,
        null,
      ),
      // The device lacks DRM / CDM (Widevine on Windows, FairPlay on macOS /
      // iOS): decryption is impossible and retrying is pointless, so only
      // show a message
      TrackPlaybackFailure.network when _isDrmMissing(error) => (
        useFairPlay
            ? l10n.playbackErrorFairPlay(track)
            : l10n.playbackErrorWidevine(track),
        Icons.shield_outlined,
        ToastTone.error,
        null,
        null,
      ),
      // The network exit is in mainland China: suggest switching nodes, and
      // offer `跳过本次` to keep playing
      TrackPlaybackFailure.regionBlocked => (
        l10n.playbackErrorRegionBlocked,
        Icons.public_off_rounded,
        ToastTone.error,
        l10n.playbackErrorRegionSkipAction,
        () {
          LoginRegionCheck.skipForThisRun();
          unawaited(playback.togglePlayPause());
        },
      ),
      // Spotify kept rate-limiting license requests until the automatic
      // retries ran out: checking the network would not help, waiting does
      TrackPlaybackFailure.network when _isRateLimited(error) => (
        l10n.playbackErrorThrottled(track),
        Icons.schedule_rounded,
        ToastTone.warning,
        l10n.commonRetry,
        playback.togglePlayPause,
      ),
      // Spotify refuses every license because the WebView2 that decrypts the
      // songs is far out of date: only updating it helps
      TrackPlaybackFailure.network when outdatedWebView != null => (
        l10n.playbackErrorWebViewOutdated(outdatedWebView),
        Icons.system_update_alt_rounded,
        ToastTone.error,
        l10n.playbackErrorWebViewUpdate,
        () => unawaited(_openWebViewDownload()),
      ),
      TrackPlaybackFailure.network when refusal != null => (
        l10n.playbackErrorLicenseRefused(track),
        Icons.shield_outlined,
        ToastTone.error,
        l10n.commonRetry,
        playback.togglePlayPause,
      ),
      TrackPlaybackFailure.network
          when error.exception.cause is LocalPlaylistException =>
        (
          l10n.playbackErrorUnavailable(track),
          Icons.music_off_rounded,
          ToastTone.error,
          l10n.commonRetry,
          playback.togglePlayPause,
        ),
      TrackPlaybackFailure.network => (
        l10n.playbackErrorNetwork(track),
        Icons.wifi_off_rounded,
        ToastTone.error,
        l10n.commonRetry,
        playback.togglePlayPause,
      ),
    };

    // The region-block message must be visible: the full-screen player /
    // immersive lyrics are routes on the root Navigator, and a bottom toast
    // in MainShell's Scaffold would be fully hidden by them, so leave those
    // pages first.
    final regionBlocked = error.kind == TrackPlaybackFailure.regionBlocked;
    if (TvMode.isActive && onAction != null) {
      unawaited(_showOnTv(message, icon, tone, actionLabel!, onAction));
      return;
    }
    if (regionBlocked) _exitPlayerOverlays();

    final longText = regionBlocked || outdatedWebView != null;

    // When several tracks are skipped in a row, AppToast keeps only the
    // latest one instead of queueing a flood
    AppToast.show(
      context,
      message,
      icon: icon,
      tone: tone,
      actionLabel: actionLabel,
      onAction: onAction,
      // These texts and buttons are long: put the buttons below the text on
      // the right, let the text fill the row, and allow more lines
      maxLines: longText ? 3 : null,
      actionPlacement: longText
          ? ToastActionPlacement.bottomEnd
          : ToastActionPlacement.end,
    );
  }

  /// The frame of a TV can't get to a toast. Trying again is what the play
  /// button does anyway; for anything else there is a panel.
  Future<void> _showOnTv(
    String message,
    IconData icon,
    ToastTone tone,
    String actionLabel,
    VoidCallback onAction,
  ) async {
    final l10n = context.l10n;
    if (actionLabel == l10n.commonRetry) {
      AppToast.show(context, message, icon: icon, tone: tone, maxLines: 3);
      return;
    }
    final go = await showTvConfirm(
      context,
      title: actionLabel,
      message: message,
      confirmLabel: actionLabel,
      cancelLabel: l10n.commonCancel,
    );
    if (go && mounted) onAction();
  }

  /// Leaves the full-screen playback pages that would cover the bottom toast
  /// (full-screen player, immersive lyrics), keeping all other routes.
  void _exitPlayerOverlays() {
    Navigator.of(context, rootNavigator: true).popUntil((route) {
      if (route.isFirst) return true;
      final name = route.settings.name;
      return name != AppRoutes.fullPlayerRouteName &&
          name != AppRoutes.immersiveLyricsRouteName &&
          name != AppRoutes.superScreenRouteName;
    });
  }

  /// Whether this failure is "device lacks DRM / CDM" (the EME engine error
  /// category flag; both missing Widevine on Windows and missing FairPlay on
  /// macOS use this flag).
  bool _isDrmMissing(PlaybackError error) {
    final cause = error.exception.cause;
    return cause is EmePlaybackException && cause.isWidevineMissing;
  }

  /// The engine error when Spotify refused the DRM license (HTTP 403).
  EmePlaybackException? _licenseRefusal(PlaybackError error) {
    final cause = error.exception.cause;
    return cause is EmePlaybackException && cause.licenseRefused ? cause : null;
  }

  Future<void> _openWebViewDownload() async {
    try {
      final opened = await launchUrl(
        WebViewRuntime.downloadPage,
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } catch (_) {
      // The system may have no browser available.
    }
    if (!mounted) return;
    AppToast.show(
      context,
      context.l10n.webLoginBrowserFailed,
      tone: ToastTone.error,
    );
  }

  /// Whether this failure is Spotify rate-limiting DRM license requests.
  bool _isRateLimited(PlaybackError error) =>
      isLicenseThrottled(error.exception);

  @override
  Widget build(BuildContext context) => widget.child;
}
