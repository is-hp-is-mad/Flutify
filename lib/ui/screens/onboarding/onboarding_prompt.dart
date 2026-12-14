import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/preferences_provider.dart';
import 'onboarding_screen.dart';

/// Automatically shows onboarding ([OnboardingScreen]) once after a fresh
/// sign-in.
///
/// It only appears if this run saw a signed-out state, then signed in, and
/// onboarding has not been done yet: existing users already signed in at
/// launch (e.g. after an update) do not see it, but can open it from the
/// Settings "Startup" section. If the sign-in page, the second-step web
/// sign-in, or another dialog still covers the main UI, it waits for them to
/// close so onboarding does not end up under the sign-in flow. Finishing,
/// skipping, or going back all count as done (recorded by the onboarding
/// page itself), and it never pops up automatically again.
class OnboardingPromptBinding extends StatefulWidget {
  final Widget child;

  const OnboardingPromptBinding({super.key, required this.child});

  /// How long to wait before checking again while the main UI is covered.
  @visibleForTesting
  static Duration retryDelay = const Duration(milliseconds: 600);

  @override
  State<OnboardingPromptBinding> createState() =>
      _OnboardingPromptBindingState();
}

class _OnboardingPromptBindingState extends State<OnboardingPromptBinding> {
  AuthProvider? _auth;
  Timer? _retry;
  bool _showing = false;

  /// Whether this run has seen a signed-out state: a session already signed
  /// in at launch does not count as a new sign-in.
  bool _sawSignedOut = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthProvider>();
    if (identical(auth, _auth)) return;
    _auth?.removeListener(_check);
    _auth = auth;
    if (!auth.isSignedIn) _sawSignedOut = true;
    auth.addListener(_check);
    _check();
  }

  bool get _wanted =>
      mounted &&
      !_showing &&
      _sawSignedOut &&
      (_auth?.isSignedIn ?? false) &&
      !context.read<PreferencesProvider>().onboardingDone;

  void _check() {
    if (_auth?.isSignedIn == false) _sawSignedOut = true;
    if (!_wanted || _retry != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryShow());
  }

  void _tryShow() {
    _retry = null;
    if (!_wanted) return;
    // The sign-in page / a dialog is still on top: wait until the main UI is
    // back on top before showing it
    if (ModalRoute.of(context)?.isCurrent == false) {
      _retry = Timer(OnboardingPromptBinding.retryDelay, _tryShow);
      return;
    }
    _showing = true;
    unawaited(
      OnboardingScreen.open(context).whenComplete(() {
        _showing = false;
      }),
    );
  }

  @override
  void dispose() {
    _retry?.cancel();
    _auth?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
