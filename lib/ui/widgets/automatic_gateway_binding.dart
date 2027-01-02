import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../services/auth/playplay_desktop_auth_service.dart';
import '../../services/auth/spotify_auth_service.dart';
import '../../services/connect/dealer_client.dart';
import '../../services/network/http2_client.dart';
import '../../services/network/network_proxy.dart';
import '../../services/playback/playback_region_gate.dart';

/// Owns the app-lifetime triggers; NetworkProxy coalesces concurrent lookups.
class AutomaticGatewayBinding extends StatefulWidget {
  final Widget child;

  /// Current location gate, created by main and shared with PlaybackProvider;
  /// when null only the proxy half is done.
  final PlaybackRegionGate? regionGate;
  const AutomaticGatewayBinding({
    super.key,
    required this.child,
    this.regionGate,
  });

  @override
  State<AutomaticGatewayBinding> createState() =>
      _AutomaticGatewayBindingState();
}

class _AutomaticGatewayBindingState extends State<AutomaticGatewayBinding>
    with WidgetsBindingObserver {
  NetworkProxy? _proxy;
  Timer? _timer;
  Timer? _debounce;
  Timer? _proxyWatcher;
  StreamSubscription<List<ConnectivityResult>>? _network;
  String? _lastProxyKey;
  DateTime _lastTick = DateTime.now();
  bool _wasBackgrounded = false;

  /// A gap this long between two ticks of [_proxyWatcher] means the app was
  /// suspended (Android freezer, computer asleep).
  static const Duration _suspendedAfter = Duration(seconds: 15);

  /// Connections do not survive a suspension, but nothing says so: a request
  /// sent on one would wait until it times out. Wall-clock time is what
  /// counts, since timers stand still meanwhile.
  void _noteAwake({bool forceReset = false}) {
    final now = DateTime.now();
    final gap = now.difference(_lastTick);
    _lastTick = now;
    if (forceReset || gap > _suspendedAfter) {
      Http2Client.resetConnections();
      _refreshExpiredTokens();
    }
  }

  void _refreshExpiredTokens() {
    if (!mounted) return;
    final auth = context.read<SpotifyAuthService?>();
    if (auth != null) unawaited(auth.refreshIfExpiredOnResume());
    final playPlayAuth = context.read<PlayPlayDesktopAuthService?>();
    if (playPlayAuth != null) {
      unawaited(playPlayAuth.refreshIfExpiredOnResume());
    }
  }

  @override
  void initState() {
    super.initState();
    _proxy = context.read<NetworkProxy?>();
    if (_proxy == null) return;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => _refresh());

    // On Windows, toggling a proxy (Clash / v2rayN switching the system proxy)
    // doesn't necessarily trigger a network adapter disconnect/reconnect, so
    // poll the system proxy state and the live egress of current playback every
    // 2.5 seconds; once the proxy is turned off, playback can be interrupted
    // within seconds.
    _lastProxyKey = _proxy?.system.toString();
    _proxyWatcher = Timer.periodic(const Duration(milliseconds: 2500), (
      _,
    ) async {
      _noteAwake();
      final proxy = _proxy;
      if (proxy == null) return;
      await proxy.refreshSystem();
      final currentKey = proxy.system.toString();
      final changed = currentKey != _lastProxyKey;
      _lastProxyKey = currentKey;
      if (changed) {
        widget.regionGate?.markNetworkChanged();
      } else if (widget.regionGate?.hasActivePlaybackListener == true) {
        widget.regionGate?.recheckLive();
      }
    });

    // connectivity_plus_linux starts its D-Bus connection in an unawaited async
    // onListen handler; on systems without NetworkManager (e.g. headless CI) it
    // rethrows outside the stream's onError callback into PlatformDispatcher.
    runZonedGuarded(() {
      _network = Connectivity().onConnectivityChanged.listen((_) {
        // Connections made through the previous network are dead
        Http2Client.resetConnections();
        _debounce?.cancel();
        _debounce = Timer(const Duration(seconds: 1), () {
          unawaited(_proxy?.refreshGatewayCountry(networkChanged: true));
          // A new network egress means the region should be checked again:
          // detect it on the next playback start (not proactively here, so
          // users who turned detection off in settings aren't bothered by a
          // headless WebView).
          widget.regionGate?.markNetworkChanged();
        });
      }, onError: (Object _) {});
    }, (Object _, StackTrace _) {});
  }

  void _refresh() => unawaited(_proxy?.refreshGatewayCountry());

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasBackgrounded = true;
      return;
    }
    if (state != AppLifecycleState.resumed) return;
    final resumedFromBackground = _wasBackgrounded;
    _wasBackgrounded = false;
    _noteAwake(forceReset: resumedFromBackground);
    if (resumedFromBackground) DealerClient.checkAllAlive();
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _debounce?.cancel();
    _proxyWatcher?.cancel();
    unawaited(_network?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
