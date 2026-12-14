#ifndef RUNNER_SYSTEM_PROXY_WINDOWS_H_
#define RUNNER_SYSTEM_PROXY_WINDOWS_H_

#include <flutter/binary_messenger.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

/// Channel that resolves the Windows system proxy auto-config (PAC /
/// auto-detect) (MethodChannel `flutify/system_proxy`, same name as the macOS
/// channel).
///
/// The static proxy (registry ProxyEnable / ProxyServer) is read on the Dart
/// side; this only handles the auto-config that browsers / WebView2 use but
/// Dart cannot evaluate:
/// - `autoProxyInfo`: whether the system has PAC or auto-detect enabled;
/// - `resolveProxyForUrl`: evaluates PAC / auto-detect for a URL with WinHTTP
///   and returns `host:port` (possibly with a `PROXY` prefix or several
///   entries); an empty string means direct.
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreateSystemProxyChannel(flutter::BinaryMessenger* messenger);

#endif
