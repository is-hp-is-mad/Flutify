import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/platform/tv_mode.dart';
import '../../../l10n/l10n.dart';

import '../../../providers/auth_provider.dart';
import '../../../services/auth/desktop_session_service.dart';
import '../../../services/auth/web_token_service.dart';
import '../../shell/desktop/desktop_window.dart';
import '../../shell/desktop/window_frame.dart';
import '../../shell/shell_breakpoints.dart';
import '../../tv/tv_markers.dart';
import '../../widgets/ambient_glow.dart';
import '../../widgets/toast/app_toast.dart';
import 'desktop_login_screen.dart';
import 'desktop_qr_login_screen.dart';
import 'tv_phone_login_screen.dart';
import 'web_login_screen.dart';
import 'widgets/login_intro_view.dart';

/// Spotify account sign-in page: the user picks the Web API or the Desktop API
/// (see [LoginIntroView]).
///
/// The shell only handles switching between the "intro" and "waiting for
/// browser authorization" states (fade in + slight rise + scale), back button
/// semantics, and, on successful sign-in (the browser callback arrives
/// asynchronously), closing the page, returning true, and showing a message.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  /// Opens as a full-screen dialog; returns whether sign-in succeeded.
  static Future<bool> open(BuildContext context) async {
    final result = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const LoginScreen(),
      ),
    );
    return result ?? false;
  }

  /// "Sign in again" when the session has expired: first clears the invalid
  /// session (the sign-in page only works while signed out), then opens the
  /// sign-in page.
  static Future<bool> signInAgain(BuildContext context) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    await context.read<AuthProvider>().signOut();
    final result = await navigator.push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const LoginScreen(),
      ),
    );
    return result ?? false;
  }

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final AuthProvider _auth = context.read<AuthProvider>();
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _auth.addListener(_onAuthChanged);
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    super.dispose();
  }

  /// Whether a page of either sign-in is open on top of this one: when sign-in
  /// finishes there, AuthProvider becomes signed in first, and popping the
  /// root navigator right then would close the sign-in page on top instead
  /// of this page; wrap up after it returns.
  bool _signInOpen = false;

  /// Opens the web sign-in page (system Chrome on Linux, see
  /// [WebLoginScreen.open]).
  Future<void> _signInWeb() => _run(() => WebLoginScreen.open(context));

  Future<void> _signInPhone() => _run(() => TvPhoneLoginScreen.open(context));

  Future<void> _signInDesktop(Future<bool> Function() open) => _run(() async {
    if (await open()) await _auth.completeDesktopSignIn();
  });

  Future<void> _run(Future<void> Function() signIn) async {
    if (_signInOpen) return;
    _signInOpen = true;
    try {
      await signIn();
    } finally {
      _signInOpen = false;
    }
    _onAuthChanged();
  }

  /// After a successful sign-in, closes the page and shows the signed-in
  /// identity on the page below.
  /// The Desktop API sign-in ends here: it needs no Web session. Otherwise, if
  /// there is no web sign-in state (sp_dc) yet, guides straight into step
  /// two: in-app web sign-in to unlock full-track playback.
  void _onAuthChanged() {
    if (_signInOpen || _finished || !_auth.isSignedIn || !mounted) return;
    _finished = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final name = _auth.displayName;
    final l10n = context.l10n;
    // This widget unmounts after pop, so grab the root navigator before
    // closing the page
    final navigator = Navigator.of(context, rootNavigator: true);
    navigator.pop(true);
    AppToast.showOn(
      messenger,
      l10n.loginSignedInAs(name),
      icon: Icons.person_rounded,
      tone: ToastTone.success,
    );
    // Step two: web sign-in (sp_dc). Skippable; can be done later in
    // Settings at any time.
    // On Linux, LinuxWebLoginScreen grabs sp_dc with the system Chrome
    // (needed for the real Widevine keys).
    final tokens = navigator.context.read<WebTokenService?>();
    if (tokens != null && !tokens.hasSpDc && !_auth.isDesktopSession) {
      unawaited(
        Future.microtask(() async {
          final result = await navigator.push<WebLoginResult?>(
            MaterialPageRoute(
              fullscreenDialog: true,
              builder: (_) => const WebLoginScreen(),
            ),
          );
          if (result?.webSignedIn ?? false) {
            AppToast.showOn(
              messenger,
              l10n.loginPlaybackReady,
              icon: Icons.check_circle_rounded,
              tone: ToastTone.success,
            );
          }
        }),
      );
    }
  }

  /// Close button in the top-left.
  void _back() => Navigator.of(context).pop(false);

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final desktop = context.read<DesktopSessionService?>();
    final macTitlebar =
        DesktopWindow.enabled &&
        DesktopWindow.macNativeWindow &&
        ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);

    return PopScope(
      child: Scaffold(
        body: Stack(
          children: [
            const AmbientGlow(),
            if (macTitlebar)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: WindowFrame.captionHeightMac,
                child: WindowDragArea(child: SizedBox.expand()),
              ),
            SafeArea(
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        macTitlebar
                            ? DesktopWindow.macTrafficLightsInsetOf(context)
                            : 8,
                        8,
                        8,
                        8,
                      ),
                      child: TvChrome(
                        child: MouseRegion(
                          child: IconButton(
                            icon: const Icon(Icons.close_rounded),
                            tooltip: context.l10n.commonClose,
                            onPressed: _back,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(28, 0, 28, 40),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: TvMode.isActive
                                ? LoginIntroView.wideWidth
                                : 420,
                          ),
                          child: AnimatedSwitcher(
                            duration: Duration(
                              milliseconds: reduceMotion ? 0 : 420,
                            ),
                            reverseDuration: Duration(
                              milliseconds: reduceMotion ? 0 : 200,
                            ),
                            switchInCurve: Curves.easeOutBack,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: CurvedAnimation(
                                    parent: animation,
                                    curve: const Interval(0, 0.6),
                                  ),
                                  child: SlideTransition(
                                    position: Tween(
                                      begin: const Offset(0, 0.04),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: ScaleTransition(
                                      scale: Tween(
                                        begin: 0.96,
                                        end: 1.0,
                                      ).animate(animation),
                                      child: child,
                                    ),
                                  ),
                                ),
                            child: LoginIntroView(
                              key: const ValueKey('intro'),
                              onPhoneSignIn: TvMode.isActive
                                  ? _signInPhone
                                  : null,
                              onWebSignIn: _signInWeb,
                              onDesktopBrowser: desktop == null
                                  ? null
                                  : () => _signInDesktop(
                                      () => DesktopLoginScreen.open(context),
                                    ),
                              onDesktopQr: desktop == null
                                  ? null
                                  : () => _signInDesktop(
                                      () => DesktopQrLoginScreen.openFor(
                                        context,
                                        desktop,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
