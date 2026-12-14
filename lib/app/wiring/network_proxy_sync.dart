import 'dart:async';

import '../../models/app_preferences.dart';
import '../../providers/preferences_provider.dart';
import '../../services/network/network_proxy.dart';
import '../../services/storage/preferences_store.dart';

/// Reconfigures [proxy] whenever a proxy-related preference changes.
///
/// Unrelated preference changes are ignored, so the proxy (and every open
/// connection behind it) is only rebuilt when the route actually changes.
void bindNetworkProxyToPreferences({
  required PreferencesProvider preferences,
  required NetworkProxy proxy,
  required PreferencesStore store,
}) {
  var proxyKey = _proxyKey(preferences.prefs);
  preferences.addListener(() {
    final key = _proxyKey(preferences.prefs);
    if (key == proxyKey) return;
    proxyKey = key;
    unawaited(
      proxy.configure(
        mode: preferences.prefs.proxyMode,
        proxyHost: preferences.prefs.proxyHost,
        proxyPort: preferences.prefs.proxyPort,
        gateway: preferences.prefs.gateway,
        proxyUsername: preferences.prefs.proxyUsername,
        // The password is stored on its own, outside the preferences JSON.
        proxyPassword: store.proxyPassword,
      ),
    );
  });
}

/// The preference fields that decide the network route.
Object _proxyKey(AppPreferences prefs) => (
  prefs.proxyMode,
  prefs.proxyHost,
  prefs.proxyPort,
  prefs.proxyUsername,
  prefs.gateway,
);
