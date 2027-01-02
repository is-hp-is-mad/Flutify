import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/platform/tv_mode.dart';
import '../../../core/utils/qr_code.dart';
import '../../../l10n/l10n.dart';
import '../../../services/auth/device_authorizer.dart';
import '../../../services/auth/playplay_desktop_auth_service.dart';
import '../../../services/playplay/playplay_native_ffi.dart';
import '../../tv/pages/tv_login_page.dart';
import '../../widgets/app_button.dart';
import '../../widgets/toast/app_toast.dart';

/// Spotify Desktop QR code sign-in / authorization screen backed by RFC 8628
/// Device Authorization (`accounts.spotify.com/oauth2/device/authorize`) and
/// pure-Rust QR matrix encoding (`PlayPlayNativeFfi.tryEncodeQr`).
class DesktopQrLoginScreen extends StatefulWidget {
  /// Who gets the authorization: the Desktop sign-in, or the optional Desktop
  /// API playback setting.
  final DeviceAuthorizer auth;

  const DesktopQrLoginScreen({super.key, required this.auth});

  static Future<bool> open(BuildContext context) async {
    final auth = context.read<PlayPlayDesktopAuthService?>();
    if (auth == null) return false;
    return auth.trackQrAuthorization(() => openFor(context, auth));
  }

  static Future<bool> openFor(
    BuildContext context,
    DeviceAuthorizer auth,
  ) async {
    final ok = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => DesktopQrLoginScreen(auth: auth),
      ),
    );
    return ok == true;
  }

  @override
  State<DesktopQrLoginScreen> createState() => _DesktopQrLoginScreenState();
}

class _DesktopQrLoginScreenState extends State<DesktopQrLoginScreen> {
  DeviceAuthorizationSession? _session;
  ({int size, Uint8List modules})? _qr;
  String? _error;
  bool _loading = true;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _cancelled = true;
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _loading = true;
      _error = null;
      _session = null;
      _qr = null;
    });
    try {
      final session = await widget.auth.startDeviceAuthorization();
      if (!mounted || _cancelled) return;
      final qr = PlayPlayNativeFfi.tryEncodeQr(session.verificationUriComplete);
      setState(() {
        _session = session;
        _qr = qr;
        _loading = false;
      });
      final ok = await widget.auth.pollDeviceAuthorization(
        session,
        isCancelled: () => _cancelled || !mounted,
      );
      if (!mounted || _cancelled) return;
      if (ok) {
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _error = Localizations.localeOf(context).languageCode == 'zh'
              ? '二维码已过期或被取消，请点击下方按钮重新生成。'
              : 'QR code expired or cancelled. Tap Refresh to generate a new one.';
        });
      }
    } catch (e) {
      if (!mounted || _cancelled) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  /// Drawn by the TV itself and larger: it is scanned from the sofa.
  Widget _buildTv(BuildContext context, DeviceAuthorizationSession? session) {
    final l10n = context.l10n;
    return TvQrSignIn(
      title: l10n.tvLoginDesktopPair,
      busy: _loading,
      qr: session == null
          ? null
          : QrCode.encode(session.verificationUriComplete),
      steps: [l10n.tvPairStepScan, l10n.tvPairStepConfirm],
      code: session?.userCode ?? '',
      note: l10n.tvPairNote,
      error: _error,
      onRetry: () => unawaited(_start()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final session = _session;
    if (TvMode.isActive) return _buildTv(context, session);

    return Scaffold(
      appBar: AppBar(
        title: Text(isZh ? 'Spotify 扫码登录' : 'Spotify QR Sign-In'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () {
            _cancelled = true;
            Navigator.of(context).pop(false);
          },
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_loading) ...[
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    isZh ? '正在生成登录二维码…' : 'Generating QR code…',
                    style: theme.textTheme.bodyMedium,
                  ),
                ] else if (session != null) ...[
                  if (_qr != null)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.12),
                            blurRadius: 20,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: SizedBox(
                        width: 220,
                        height: 220,
                        child: CustomPaint(
                          painter: _QrMatrixPainter(
                            size: _qr!.size,
                            modules: _qr!.modules,
                          ),
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        Icons.qr_code_2_rounded,
                        size: 96,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  const SizedBox(height: 20),
                  Text(
                    isZh
                        ? '使用手机扫码，或在浏览器打开 spotify.com/pair 输入下方配对码'
                        : 'Scan with your phone or visit spotify.com/pair and enter this code',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SelectableText(
                    session.userCode,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 6,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      AppButton.outlined(
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.maybeOf(context);
                          await Clipboard.setData(
                            ClipboardData(
                              text: session.verificationUriComplete,
                            ),
                          );
                          AppToast.showOn(
                            messenger,
                            isZh ? '已复制配对链接' : 'Pairing link copied',
                            tone: ToastTone.success,
                          );
                        },
                        child: Text(isZh ? '复制配对链接' : 'Copy link'),
                      ),
                      AppButton.text(
                        onPressed: _start,
                        child: Text(isZh ? '刷新二维码' : 'Refresh'),
                      ),
                    ],
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.error,
                    ),
                  ),
                  if (session == null) ...[
                    const SizedBox(height: 12),
                    AppButton.filled(
                      onPressed: _start,
                      child: Text(isZh ? '重试' : 'Retry'),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QrMatrixPainter extends CustomPainter {
  final int size;
  final Uint8List modules;

  const _QrMatrixPainter({required this.size, required this.modules});

  @override
  void paint(Canvas canvas, Size canvasSize) {
    final paint = Paint()..color = Colors.black;
    final cell = canvasSize.width / size;
    for (var r = 0; r < size; r++) {
      for (var c = 0; c < size; c++) {
        if (modules[r * size + c] != 0) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell + 0.3, cell + 0.3),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrMatrixPainter old) =>
      old.size != size || !identical(old.modules, modules);
}
