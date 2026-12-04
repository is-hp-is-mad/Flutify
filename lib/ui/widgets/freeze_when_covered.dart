import 'dart:async';

import 'package:flutter/widgets.dart';

/// 所在页面被菜单、底部面板这类弹层盖住时，把 [child] 定格成一张图，之后每帧只画这张图。
///
/// 安卓用 Impeller，没有光栅缓存：弹层的背景模糊每帧都要先把下面整页重画一遍，
/// 播放页的柔光玻璃、歌词、封面全都跟着重算，菜单和分享面板滑动时每帧都超时。
/// 盖住的这段时间下面的内容反正看不清，定格后只多付一帧截图的开销。
///
/// 弹层关掉后再等 [hold]（弹层的退场动画）才恢复实时绘制，退场途中下面也不重画；
/// 从「⋯」菜单点「分享」时菜单关掉、面板弹出在同一帧，中间不会解冻。
/// 子树里有平台视图时截不了图，照常绘制。
class FreezeWhenCovered extends StatefulWidget {
  const FreezeWhenCovered({
    super.key,
    required this.child,
    this.enabled = true,
    this.hold = const Duration(milliseconds: 400),
  });

  final Widget child;
  final bool enabled;
  final Duration hold;

  @override
  State<FreezeWhenCovered> createState() => _FreezeWhenCoveredState();
}

class _FreezeWhenCoveredState extends State<FreezeWhenCovered> {
  final _controller = SnapshotController();
  Timer? _thaw;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(FreezeWhenCovered oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  void _update() {
    final covered = widget.enabled && !(ModalRoute.isCurrentOf(context) ?? true);
    if (covered) {
      _thaw?.cancel();
      _thaw = null;
      _controller.allowSnapshotting = true;
    } else if (!widget.enabled) {
      _thaw?.cancel();
      _thaw = null;
      _controller.allowSnapshotting = false;
    } else if (_controller.allowSnapshotting && _thaw == null) {
      _thaw = Timer(widget.hold, () {
        _thaw = null;
        if (mounted && (ModalRoute.isCurrentOf(context) ?? true)) {
          _controller.allowSnapshotting = false;
        }
      });
    }
  }

  @override
  void dispose() {
    _thaw?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SnapshotWidget(
    controller: _controller,
    mode: SnapshotMode.permissive,
    autoresize: true,
    child: widget.child,
  );
}
