import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/preferences_provider.dart';
import 'onboarding_screen.dart';

/// 新登录后自动弹出一次入门引导（[OnboardingScreen]）。
///
/// 只在这次运行里看到过未登录、之后登录上、还没走过引导时弹：启动时就已登录的老用户（比如更新后）不弹，
/// 想看可以从设置「启动」里打开。登录页、第二步 Web 登录或其他弹窗还盖在主界面上时先等它们关掉，
/// 免得引导叠在登录流程下面。走完、跳过或返回都记为走过（由引导页自己记），之后不再自动弹出。
class OnboardingPromptBinding extends StatefulWidget {
  final Widget child;

  const OnboardingPromptBinding({super.key, required this.child});

  /// 主界面被盖住时隔多久再看一次。
  @visibleForTesting
  static Duration retryDelay = const Duration(milliseconds: 600);

  @override
  State<OnboardingPromptBinding> createState() => _OnboardingPromptBindingState();
}

class _OnboardingPromptBindingState extends State<OnboardingPromptBinding> {
  AuthProvider? _auth;
  Timer? _retry;
  bool _showing = false;

  /// 这次运行里是否见过未登录：启动时已登录的会话不算新登录。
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
    // 登录页 / 弹窗还在上面：等主界面重新回到最上层再弹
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
