import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/l10n.dart';
import '../../models/update_release.dart';
import '../../services/storage/update_state_store.dart';
import 'toast/app_toast.dart';

/// Announces once, in self-test builds, that the app is about to enter its next
/// stage. Settings > About keeps showing the line afterwards.
class NextStageNoticeBinding extends StatefulWidget {
  final Widget child;

  /// Overrides the build channel in tests.
  final bool? enabled;

  const NextStageNoticeBinding({super.key, required this.child, this.enabled});

  @override
  State<NextStageNoticeBinding> createState() => _NextStageNoticeBindingState();
}

class _NextStageNoticeBindingState extends State<NextStageNoticeBinding> {
  @override
  void initState() {
    super.initState();
    if (!(widget.enabled ?? UpdateVersion.isSelfTestBuild)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  void _show() {
    if (!mounted) return;
    final store = context.read<UpdateStateStore>();
    if (store.nextStageNoticeShown) return;
    store.setNextStageNoticeShown();
    AppToast.show(
      context,
      context.l10n.nextStageNotice,
      icon: Icons.auto_awesome_rounded,
      duration: const Duration(seconds: 8),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
