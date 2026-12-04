import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';

import '../../../../core/debug_toggles.dart';
import '../../../../core/perf_flags.dart';
import '../../../../core/theme/flutify_tokens.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/app_preferences.dart';
import '../../../../models/lyrics.dart';
import '../../../../models/lyrics_query.dart';
import '../../../../models/track.dart';
import '../../../../providers/connect_provider.dart';
import '../../../../providers/playback_provider.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../providers/spotify_provider.dart';
import '../../../../services/lyrics/lyrics_translation.dart';
import '../../../widgets/connect/connect_actions.dart';
import '../../../widgets/empty_state.dart';
import '../../../widgets/liquid_artwork_background.dart';
import 'apple_music_motion.dart';
import 'breathing_dots.dart';
import 'karaoke_line_view.dart';
import 'lyric_line_view.dart';
import 'lyrics_source_label.dart';
import 'lyrics_view_parts.dart';

/// 歌词滚动区。
///
/// 行为（对齐 Apple Music 7.0）：
/// - 支持逐字/逐音节卡拉 OK（[KaraokeLineView]）与逐行同步（[LyricLineView]）；
/// - 支持双端 `[startTimeMs, endTimeMs]` 区间多行同时聚焦（`Set<int> _activeIndices`）
///   以及基于真实 `endTimeMs` 的无人声间隙检测（`>= 7000ms` 自动收焦并展开呼吸点）；
/// - 逐词模式下根据 `next.startTimeMs - curr.endTimeMs` 动态联动提前切行量与级联位移时长
///   （`480..750ms`）；
/// - 暗色流动背景上启用 `BlendMode.plus` 单层提亮合成（高亮度封面与省电模式自动回落）；
/// - 用户手动拖动浏览时，非焦点行保持 `0.45` 透明度 + `0.98` 缩放，当前行保持焦点锚点；
/// - 点击任意行跳转到该行时间点；非同步歌词（UNSYNCED）全部清晰显示、不可点击。
class LyricsView extends StatefulWidget {
  /// 曲目：官方歌词按 ID 取，LRCLIB 补全按曲名 / 歌手 / 专辑 / 时长匹配。
  final SpotifyTrack track;

  /// 顶部 / 底部被玻璃控件覆盖的高度，歌词可从其下方滚过。
  final double topInset;
  final double bottomInset;

  /// 歌词字号：手机 / 右栏 30，桌面沉浸式更大。
  final double fontSize;

  /// 歌词区左右留白。
  final double horizontalPadding;

  /// 跟随正在遥控的远程设备：进度取 [ConnectProvider.position]，点行跳转发给远程设备。
  /// 创建后不可切换，调用方用包含它的 key 让本地 / 远程切换时重建。
  final bool remote;
  final bool appleMusicStyle;

  /// 是否启用逐字卡拉 OK 渲染（默认开启；需同时开启富歌词且歌词行具备 `wordTimings` 时生效）。
  final bool karaokeEnabled;

  /// 覆写富歌词总开关（默认 null，跟随 `PreferencesProvider.prefs.richLyricsEnabled`）。
  final bool? richLyricsOverride;

  /// Apple 样式下的歌词字号 / 左右留白（全屏场景 30 / 32；右栏歌词卡用更小的值）。
  final double appleFontSize;
  final double applePadding;

  /// 可跳转歌词行的鼠标指针；沉浸式传 [MouseCursor.defer]，由外层控制隐藏光标。
  final MouseCursor lineCursor;

  const LyricsView({
    super.key,
    required this.track,
    this.topInset = 0,
    this.bottomInset = 0,
    this.fontSize = 30,
    this.horizontalPadding = 28,
    this.remote = false,
    this.lineCursor = SystemMouseCursors.click,
    this.appleMusicStyle = false,
    this.karaokeEnabled = true,
    this.richLyricsOverride,
    this.appleFontSize = 30,
    this.applePadding = 32,
  });

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const Duration _browseHold = Duration(seconds: 3);
  static const Duration _appleBrowseHold = Duration(seconds: 5);

  /// 提前切行量（经典模式）：进度流约 200ms 一次，加上对焦/滚动动画耗时。
  static const int _leadMs = 300;

  /// 第一句开唱前的留白至少这么长才显示前奏呼吸点（经典模式）。
  static const int _minIntroMs = 3000;

  /// 间奏短于这个时长不显示呼吸点（经典模式）。
  static const int _minGapMs = 1500;

  /// 切行滚动与间奏收起 / 展开共用的时长与曲线（两者同步，位置才不会跳）。
  static const Duration _scrollDuration = Duration(milliseconds: 560);
  static const Curve _scrollCurve = Cubic(0.22, 1.0, 0.36, 1.0);

  /// 「歌词来源」小字字号。
  static const double _sourceLabelFontSize = 12;

  /// 歌词区可视高度（由 LayoutBuilder 写入），用于定位当前行。
  double _viewportHeight = 0;
  double _viewportWidth = 0;

  late final ValueListenable<Duration> _position;
  late final void Function(Duration position) _seek;
  late final ScrollController _scroll = LyricsReflowScrollController(
    reflowTarget: _translationLayoutTarget,
  );

  SpotifyLyrics? _lyrics;
  late final LyricsTranslationController _translation;
  late final bool _ownsTranslation;
  SpotifyLyrics? _translationLyrics;
  String? _translationTrackUri;
  late final AnimationController _translationReveal = AnimationController(
    vsync: this,
  )..addListener(_onTranslationFrame);
  late final AnimationController _pronunciationReveal = AnimationController(
    vsync: this,
  )..addListener(_onPronunciationFrame);
  List<String>? _visibleTranslations;
  double _translationTarget = 0;
  double _translationScrollStart = 0;
  double _translationScrollDelta = 0;
  bool _translationFramePending = false;
  double _pronunciationTarget = 0;
  bool _pronunciationFramePending = false;
  bool _bgReflowPending = false;
  int _loadRevision = 0;
  List<GlobalKey> _lineKeys = const [];
  final Map<int, GlobalKey> _preGapKeys = {};
  final GlobalKey _introKey = GlobalKey();
  final GlobalKey _sourceKey = GlobalKey();

  /// 每行是否为空行（间奏占位：空串或 ♪）。
  List<bool> _blank = const [];

  /// 空行所在间奏的结束时间（其后第一句有词歌词的开始）；歌曲末尾的空行为 null。
  List<int?> _gapEnd = const [];

  /// 基于 `endTimeMs` 的真实无人声空隙：索引 `i` 非空表示在行 `i` 之前存在一段起于
  /// `_preGapStart[i]`、止于 `lines[i].startTimeMs` 且长度 `>= 7000ms` 的纯伴奏间隙。
  List<int?> _preGapStart = const [];

  /// 每行有效结束时间（取 `line.endTimeMs` 与词/和声末尾的最大值）。
  List<int?> _effectiveEndMs = const [];

  /// 每行预计算的 Apple Music 7.0 级联位移时长及精确触发时刻。
  List<int> _lineMoveDurationMs = const [];
  List<int> _lineTriggerMs = const [];

  /// 每行退出激活集合的时刻：前后两句不重叠时为下一句的触发时刻（不晚于本行结束），
  /// 真正重叠的两句（对唱、叠唱）仍为本行有效结束时间；没有结束时间时为 null。
  List<int?> _lineExitMs = const [];
  bool _timingsSyllableMode = false;
  bool _timingsRichMode = false;

  /// 歌词是否携带有效的双端 `endTimeMs` 区间。
  bool _hasEndTimings = false;

  /// 第一句之前是否有足够长的前奏（第一行本身就是空行时由该行承担前奏）。
  bool _hasIntro = false;
  int _activeIndex = -1;
  Set<int> _activeIndices = const {};
  bool _browsing = false;
  Timer? _browseTimer;

  /// 与 [KaraokeLineView] 共享的高精度外推播放时钟与一次性事件调度器
  /// （对齐 AM 7.0 `Handler.sendMessageDelayed(message_lyrics_process_events)`），
  /// 切行不再受 `positionNotifier` ~200ms 轮询间隔延迟影响，事件之间零额外帧开销。
  bool _isPlaying = false;
  int _anchorMs = 0;
  int _timerFloorMs = 0;
  int _driftHoldMs = 0;
  final Stopwatch _anchorStopwatch = Stopwatch();
  Timer? _deadlineTimer;
  int _moveDurationMs = 750;
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: const Duration(
      milliseconds: 750 + AppleMusicMotion.maxCascadeDelayMs,
    ),
    value: 1,
  );
  Map<int, double> _moveOffsets = {};
  Map<int, int> _rowOrder = {};
  int _moveFocus = 0;
  int? _renderedFocus;
  int? _renderedGapRowId;
  final Set<int> _touches = {};
  bool _userScrolling = false;
  bool _pendingAnchor = false;
  bool _gapReflowPending = false;
  bool _appActive = true;
  bool _tickerEnabled = true;

  bool get _interactionActive => _appActive && _tickerEnabled;

  /// 当前视图是否启用 Apple Music 7.0 逐句 / 逐字富歌词（可被 [LyricsView.richLyricsOverride] 覆写）。
  bool get _richLyricsEnabled =>
      widget.richLyricsOverride ?? _style.richLyricsEnabled;

  /// 是否启用基于双端 `endTimeMs` 的多行重叠聚焦与真实无声间隙检测。
  bool get _useEndTimings => _richLyricsEnabled && _hasEndTimings;

  bool get _isSyllableMode =>
      _richLyricsEnabled &&
      widget.appleMusicStyle &&
      widget.karaokeEnabled &&
      _style.lyricsKaraoke &&
      (_lyrics?.isSyllableSynced ?? false);

  GlobalKey? _rowKey(int rowId) {
    if (rowId == -1) return _introKey;
    if (rowId < -1) return _preGapKeys[-(rowId + 2)];
    if (rowId < _lineKeys.length) return _lineKeys[rowId];
    if (rowId == _lineKeys.length) return _sourceKey;
    return null;
  }

  Iterable<int> get _allRowIds sync* {
    yield -1;
    for (var i = 0; i < _lineKeys.length; i++) {
      if (_richLyricsEnabled && _preGapKeys.containsKey(i)) yield -(i + 2);
      yield i;
    }
    yield _lineKeys.length;
  }

  void _recomputeRowOrder() {
    _rowOrder = {};
    var ord = 0;
    for (final id in _allRowIds) {
      _rowOrder[id] = ord++;
    }
  }

  double _moveOffset(int rowId) {
    final base = _moveOffsets[rowId];
    if (base == null || base == 0) return 0;
    final focusOrd = _rowOrder[_moveFocus] ?? _moveFocus;
    final rowOrd = _rowOrder[rowId] ?? rowId;
    final totalMs = _moveDurationMs + AppleMusicMotion.maxCascadeDelayMs;
    return base *
        AppleMusicMotion.remainingMove(
          rowOrd - focusOrd,
          _move.value * totalMs,
          moveDurationMs: _moveDurationMs,
        );
  }

  Map<int, double> _captureRows() => {
    for (final rowId in _allRowIds)
      if (_rowKey(rowId) case final key?)
        if (_boxOf(key) case final box?)
          rowId: box.localToGlobal(Offset.zero).dy + _moveOffset(rowId),
  };

  /// 歌词样式（设置页「歌词」分组）；没有 PreferencesProvider（部分测试）时用默认值。
  AppPreferences _style = AppPreferences.defaults;

  bool get _isSynced => _lyrics?.isSynced ?? false;
  bool get _translationIsCurrent =>
      identical(_lyrics, _translationLyrics) &&
      widget.track.uri == _translationTrackUri;

  int get _remoteLeadMs => widget.remote ? _style.remoteLyricsLeadMs : 0;

  int get _reportedRawMs => _position.value.inMilliseconds + _remoteLeadMs;

  int get _extrapolatedRawMs {
    if (!_richLyricsEnabled || !_isPlaying || !_interactionActive) {
      return _reportedRawMs;
    }
    final wallMs = _anchorMs + _anchorStopwatch.elapsedMilliseconds;
    return math.max(wallMs, _timerFloorMs);
  }

  int get _rawMs => _extrapolatedRawMs;

  int _classicAppleLeadMs(int raw) {
    final next = _indexFor(raw + 750);
    if (next > 0 && !_blank[next] && _blank[next - 1]) {
      var head = next - 1;
      while (head > 0 && _blank[head - 1]) {
        head--;
      }
      return AppleMusicMotion.leadMs(
        silentGapMs:
            _lyrics!.lines[next].startTimeMs - _lyrics!.lines[head].startTimeMs,
      );
    }
    return AppleMusicMotion.leadMs();
  }

  int _computeActiveIndex(int raw) {
    if (_richLyricsEnabled && widget.appleMusicStyle) {
      return _activeIndexFor(raw);
    }
    final lead = widget.appleMusicStyle ? _classicAppleLeadMs(raw) : _leadMs;
    return _indexFor(raw + lead);
  }

  void _syncRichModeState() {
    _timingsRichMode = _richLyricsEnabled;
    if (_lyrics == null) {
      _timingsSyllableMode = _isSyllableMode;
      return;
    }
    _recomputeRowOrder();
    _recomputeLineTriggers();
    final reported = _reportedRawMs;
    _anchorMs = reported;
    _timerFloorMs = reported;
    _driftHoldMs = 0;
    if (_richLyricsEnabled && _isPlaying && _interactionActive) {
      _anchorStopwatch
        ..reset()
        ..start();
    } else {
      _anchorStopwatch.stop();
      _deadlineTimer?.cancel();
      _deadlineTimer = null;
    }
    if (!_richLyricsEnabled) {
      _moveDurationMs = 750;
    }
    final raw = _rawMs;
    _activeIndex = _computeActiveIndex(raw);
    _activeIndices = _computeActiveIndices(raw, _currentGapAt(raw));
    _scheduleNextDeadline();
  }

  static int? _effectiveEndFor(LyricLine line) {
    var end = line.endTimeMs ?? line.startTimeMs;
    for (final w in line.wordTimings) {
      if (w.endTimeMs > end) end = w.endTimeMs;
    }
    for (final w in line.backgroundWords) {
      if (w.endTimeMs > end) end = w.endTimeMs;
    }
    return end > line.startTimeMs ? end : null;
  }

  void _recomputeLineTriggers() {
    final lines = _lyrics?.lines;
    if (lines == null || lines.isEmpty) {
      _lineMoveDurationMs = const [];
      _lineTriggerMs = const [];
      _lineExitMs = const [];
      _timingsSyllableMode = _isSyllableMode;
      return;
    }
    final moves = List<int>.filled(lines.length, 750);
    final triggers = List<int>.filled(lines.length, 0);
    final syllable = _isSyllableMode;
    for (var i = 0; i < lines.length; i++) {
      if (_blank[i]) {
        final lead = widget.appleMusicStyle
            ? AppleMusicMotion.lineLeadDefaultMs
            : _leadMs;
        moves[i] = 750;
        triggers[i] = lines[i].startTimeMs - lead;
        continue;
      }
      var precededByLongGap = false;
      int? shortBlankGapMs;
      if (i == 0 && _hasIntro) {
        precededByLongGap = true;
      } else if (_preGapStart[i] != null) {
        precededByLongGap = true;
      } else if (i > 0 && _blank[i - 1]) {
        var head = i - 1;
        while (head > 0 && _blank[head - 1]) {
          head--;
        }
        final gapStart = head == 0 ? 0 : lines[head].startTimeMs;
        final gapDur = lines[i].startTimeMs - gapStart;
        if (gapDur >= AppleMusicMotion.minimumGapMs) {
          precededByLongGap = true;
        } else {
          shortBlankGapMs = gapDur;
        }
      }

      late final int lead;
      late final int moveDur;
      if (!widget.appleMusicStyle) {
        lead = _leadMs;
        moveDur = 750;
      } else if (precededByLongGap) {
        lead = AppleMusicMotion.lineLeadGapExitMs;
        moveDur = 750;
      } else if (syllable) {
        var prevIdx = i - 1;
        while (prevIdx >= 0 && _blank[prevIdx]) {
          prevIdx--;
        }
        if (prevIdx >= 0 && _effectiveEndMs[prevIdx] != null) {
          final silentGap = lines[i].startTimeMs - _effectiveEndMs[prevIdx]!;
          final d = AppleMusicMotion.dynamicSyllableDurationMs(silentGap);
          lead = d;
          moveDur = d;
        } else {
          lead = AppleMusicMotion.lineLeadDefaultMs;
          moveDur = 750;
        }
      } else if (shortBlankGapMs != null) {
        lead = AppleMusicMotion.leadMs(silentGapMs: shortBlankGapMs);
        moveDur = 750;
      } else {
        lead = AppleMusicMotion.lineLeadDefaultMs;
        moveDur = 750;
      }
      moves[i] = moveDur;
      triggers[i] = lines[i].startTimeMs - lead;
    }
    _lineMoveDurationMs = moves;
    _lineTriggerMs = triggers;
    _lineExitMs = _lineExitsFor(lines, triggers);
    _timingsSyllableMode = syllable;
  }

  /// 前后两句重叠不超过这么久仍按先后唱处理（时间轴取整、`<p end>` 与下一句开头相接）。
  static const int _handoffOverlapToleranceMs = 150;

  /// 下一句进入提前量、焦点滚过去时，前一句就退出激活：剩下没扫完的字由
  /// [AppleMusicMotion.exitCatchUpMs] 内的收尾快扫补齐，而不是照实时速度在焦点上方
  /// 慢慢扫完（唱得快的两句，提前量里前一句还剩 300–500ms，滚到上面了高光还没走完）。
  /// 两句真正重叠时（对唱、叠唱）前一句仍唱到自己的结束时间。
  List<int?> _lineExitsFor(List<LyricLine> lines, List<int> triggers) {
    final exits = List<int?>.filled(lines.length, null);
    for (var i = 0; i < lines.length; i++) {
      final end = _blank[i] ? null : _effectiveEndMs.elementAtOrNull(i);
      if (end == null) continue;
      final next = _nextVocalIndex(i + 1);
      final sequential =
          next >= 0 &&
          lines[next].startTimeMs >= end - _handoffOverlapToleranceMs;
      exits[i] = sequential && triggers[next] > triggers[i]
          ? math.min(end, triggers[next])
          : end;
    }
    return exits;
  }

  @override
  void initState() {
    super.initState();
    _style =
        context.read<PreferencesProvider?>()?.prefs ?? AppPreferences.defaults;
    _timingsRichMode = _richLyricsEnabled;
    _appActive =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_releasePointer);
    final shared = context.read<LyricsTranslationController?>();
    _ownsTranslation = shared == null;
    _translation =
        shared ??
        LyricsTranslationController(
          lookup: context.read<SpotifyProvider>().fetchLyricsTranslation,
        );
    _translation.addListener(_onTranslation);
    if (widget.remote) {
      final connect = context.read<ConnectProvider>();
      _position = connect.position;
      _seek = (d) =>
          ConnectActions.run(context, () => connect.seekTo(d.inMilliseconds));
    } else {
      final playback = context.read<PlaybackProvider>();
      _position = playback.positionNotifier;
      _seek = playback.seekTo;
    }
    _anchorMs = _reportedRawMs;
    _timerFloorMs = _anchorMs;
    _position.addListener(_onPosition);
    _load();
  }

  /// 已加载的歌词对应的缓存代数（[SpotifyProvider.lyricsGenerationFor] 当前曲目），
  /// 变化时重新加载；别的曲目后台升级完成不会改变它。
  int _generation = 0;

  void _load() {
    final revision = ++_loadRevision;
    final spotify = context.read<SpotifyProvider>();
    _generation = spotify.lyricsGenerationFor(widget.track.id);
    final cached = spotify.cachedLyrics(widget.track.id);
    if (cached != null) {
      _setLyrics(cached);
      return;
    }
    final generation = _generation;
    spotify.fetchLyrics(LyricsQuery.fromTrack(widget.track)).then((lyrics) {
      if (mounted && generation == _generation && revision == _loadRevision) {
        setState(() => _setLyrics(lyrics));
      }
    });
  }

  void _setLyrics(SpotifyLyrics lyrics) {
    _moveDurationMs = 750;
    _move.duration = const Duration(
      milliseconds: 750 + AppleMusicMotion.maxCascadeDelayMs,
    );
    _move.value = 1;
    _moveOffsets = {};
    _browseTimer?.cancel();
    _browsing = false;
    _pendingAnchor = false;
    _gapReflowPending = false;
    _bgReflowPending = false;
    _translationReveal.stop();
    _pronunciationReveal.stop();
    _translationLyrics = null;
    _translationTrackUri = null;
    _visibleTranslations = null;
    _translationTarget = 0;
    _translationScrollStart = 0;
    _translationScrollDelta = 0;
    _translationReveal.value = 0;
    _translationFramePending = false;
    _pronunciationTarget = 0;
    _pronunciationReveal.value = 0;
    _pronunciationFramePending = false;
    _lyrics = lyrics;
    _lineKeys = List.generate(lyrics.lines.length, (_) => GlobalKey());
    _preGapKeys.clear();
    final lines = lyrics.lines;
    _blank = [for (final l in lines) _isBlankWords(l.words)];
    _gapEnd = List<int?>.filled(lines.length, null);
    int? next;
    for (var i = lines.length - 1; i >= 0; i--) {
      if (_blank[i]) {
        _gapEnd[i] = next;
      } else {
        next = lines[i].startTimeMs;
      }
    }

    // Detect endTimeMs availability and true >=7000ms instrumental holes
    // between non-blank lines that have no explicit blank line in between.
    _effectiveEndMs = [
      for (var i = 0; i < lines.length; i++)
        _blank[i] ? null : _effectiveEndFor(lines[i]),
    ];
    _hasEndTimings = _effectiveEndMs.any((end) => end != null);
    _preGapStart = List<int?>.filled(lines.length, null);
    int? maxEndSoFar;
    var hadBlankSinceLastVocal = false;
    for (var i = 0; i < lines.length; i++) {
      if (_blank[i]) {
        hadBlankSinceLastVocal = true;
        continue;
      }
      final line = lines[i];
      if (!hadBlankSinceLastVocal &&
          maxEndSoFar != null &&
          line.startTimeMs - maxEndSoFar >= AppleMusicMotion.minimumGapMs) {
        _preGapStart[i] = maxEndSoFar;
        _preGapKeys[i] = GlobalKey();
      }
      hadBlankSinceLastVocal = false;
      final end = _effectiveEndMs[i];
      if (end != null) {
        maxEndSoFar = maxEndSoFar == null ? end : math.max(maxEndSoFar, end);
      } else {
        maxEndSoFar = null;
      }
    }

    _timingsRichMode = _richLyricsEnabled;
    _recomputeRowOrder();

    _hasIntro =
        lines.isNotEmpty &&
        !_blank[0] &&
        lines[0].startTimeMs >=
            (widget.appleMusicStyle
                ? AppleMusicMotion.minimumGapMs
                : _minIntroMs);
    _recomputeLineTriggers();
    _anchorMs = _reportedRawMs;
    _timerFloorMs = _anchorMs;
    _driftHoldMs = 0;
    if (_richLyricsEnabled && _isPlaying && _interactionActive) {
      _anchorStopwatch
        ..reset()
        ..start();
    } else {
      _anchorStopwatch.stop();
    }
    final raw = _rawMs;
    _activeIndex = _computeActiveIndex(raw);
    _activeIndices = _computeActiveIndices(raw, _currentGapAt(raw));
    _scheduleNextDeadline();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _scrollToActive(animate: false),
    );
  }

  void _onTranslation() {
    if (!mounted) return;
    final lines = _translationIsCurrent ? _translation.lines : null;
    if (lines != null) _visibleTranslations = lines;
    final target = lines == null ? 0.0 : 1.0;
    final pronTarget =
        _translationIsCurrent && _translation.showPronunciation ? 1.0 : 0.0;
    setState(() {});
    if (target != _translationTarget ||
        (!_translationReveal.isAnimating &&
            _translationReveal.value != target)) {
      _animateTranslationTo(target);
    }
    if (pronTarget != _pronunciationTarget ||
        (!_pronunciationReveal.isAnimating &&
            _pronunciationReveal.value != pronTarget)) {
      _pronunciationTarget = pronTarget;
      _pronunciationReveal.animateTo(
        pronTarget,
        duration: context.motion(_scrollDuration),
        curve: _scrollCurve,
      );
    }
  }

  void _animateTranslationTo(double target) {
    _translationTarget = target;
    _translationScrollStart = _translationReveal.value;
    final position = _scroll.hasClients ? _scroll.position : null;
    _translationScrollDelta = position == null
        ? 0
        : (_activeScrollTarget() ?? position.pixels) - position.pixels;
    if (!_browsing && position is ScrollPositionWithSingleContext) {
      position.goIdle();
    }
    _translationReveal.animateTo(
      target,
      duration: context.motion(_scrollDuration),
      curve: _scrollCurve,
    );
  }

  void _onTranslationFrame() {
    if (!mounted) return;
    setState(() {
      _translationFramePending = true;
      if (_translationTarget == 0 && _translationReveal.value == 0) {
        _visibleTranslations = null;
      }
    });
  }

  void _onPronunciationFrame() {
    if (!mounted) return;
    setState(() {
      _pronunciationFramePending = true;
    });
  }

  void _onBackgroundReflow() {
    if (!mounted) return;
    _bgReflowPending = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (tickerEnabled != _tickerEnabled) {
      _tickerEnabled = tickerEnabled;
      _onVisibilityChanged();
    }
    if (context.reduceMotion) {
      if (_translationReveal.isAnimating) {
        _translationReveal.value = _translationTarget;
      }
      if (_pronunciationReveal.isAnimating) {
        _pronunciationReveal.value = _pronunciationTarget;
      }
      _move.value = 1;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    _onVisibilityChanged();
  }

  void _onVisibilityChanged() {
    if (!_interactionActive) {
      _deadlineTimer?.cancel();
      _deadlineTimer = null;
      _anchorStopwatch.stop();
      if (!widget.appleMusicStyle) return;
      _browseTimer?.cancel();
      // A system interruption or covered route can lose the final pointer event.
      _touches.clear();
      _userScrolling = false;
      _pendingAnchor = true;
      _move.stop();
      final position = _scroll.hasClients ? _scroll.position : null;
      if (position is ScrollPositionWithSingleContext) position.goIdle();
      return;
    }
    if (_richLyricsEnabled && _isPlaying) {
      final reported = _reportedRawMs;
      _anchorMs = reported;
      _timerFloorMs = reported;
      _driftHoldMs = 0;
      _anchorStopwatch
        ..reset()
        ..start();
      _scheduleNextDeadline();
    }
    if (!widget.appleMusicStyle) return;
    if (_browsing) {
      _scheduleBrowseResume();
    } else if (_pendingAnchor) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _scrollToActive();
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  void _releasePointer(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointerUp(event.pointer);
    }
  }

  @override
  void didUpdateWidget(covariant LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.uri != widget.track.uri) {
      _deadlineTimer?.cancel();
      _deadlineTimer = null;
      _lyrics = null;
      _load();
    } else {
      if (oldWidget.richLyricsOverride != widget.richLyricsOverride) {
        _syncRichModeState();
      } else if (oldWidget.appleMusicStyle != widget.appleMusicStyle ||
          oldWidget.karaokeEnabled != widget.karaokeEnabled) {
        if (_lyrics != null) {
          _recomputeLineTriggers();
          _scheduleNextDeadline();
        }
      }
      if (oldWidget.richLyricsOverride != widget.richLyricsOverride ||
          oldWidget.karaokeEnabled != widget.karaokeEnabled ||
          oldWidget.appleFontSize != widget.appleFontSize ||
          oldWidget.applePadding != widget.applePadding ||
          oldWidget.topInset != widget.topInset ||
          oldWidget.bottomInset != widget.bottomInset) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _scrollToActive(animate: false),
        );
      }
    }
  }

  static bool _isBlankWords(String words) {
    final t = words.trim();
    return t.isEmpty || t == '♪';
  }

  /// 正在进行的无人声片段（显示呼吸点）；不在其中时为 null。
  ///
  /// 同时支持：
  /// 1. 前奏留白（第一句之前 `>= 7000ms`）；
  /// 2. 传统空行 / `♪` 间奏占位；
  /// 3. Apple Music 7.0 基于双端 `endTimeMs` 的真实纯伴奏空隙（无空行且间隔 `>= 7000ms`）。
  LyricsGap? _currentGapAt(int raw) {
    if (!_isSynced || _blank.isEmpty) return null;
    final lines = _lyrics!.lines;
    final index = widget.appleMusicStyle ? _indexFor(raw) : _activeIndex;
    LyricsGap? gap;
    if (index < 0) {
      if (_blank[0] && _gapEnd[0] != null) {
        gap = LyricsGap(0, 0, _gapEnd[0]!);
      } else if (_hasIntro) {
        gap = LyricsGap(-1, 0, lines[0].startTimeMs);
      }
    } else if (_blank[index] && _gapEnd[index] != null) {
      var head = index;
      while (head > 0 && _blank[head - 1]) {
        head--;
      }
      gap = LyricsGap(
        head,
        head == 0 ? 0 : lines[head].startTimeMs,
        _gapEnd[index]!,
      );
    } else if (widget.appleMusicStyle && _useEndTimings) {
      // Check if we are inside a true endTimeMs-based silent hole (>= 7000ms)
      // where NO vocal line is active at rawMs.
      final anyVocalAtRaw = _hasAnyVocalAt(raw);
      if (!anyVocalAtRaw) {
        for (var i = index + 1; i < lines.length; i++) {
          final start = _preGapStart[i];
          if (start != null && raw >= start && raw < lines[i].startTimeMs) {
            gap = LyricsGap(i, start, lines[i].startTimeMs, beforeLine: true);
            break;
          }
          if (!_blank[i] && lines[i].startTimeMs > raw) break;
        }
      }
    }
    if (gap == null) return null;
    if (widget.appleMusicStyle && raw >= gap.endMs - 300) return null;
    final minMs = widget.appleMusicStyle
        ? AppleMusicMotion.minimumGapMs
        : gap.entry < 0
        ? _minIntroMs
        : _minGapMs;
    return gap.endMs - gap.startMs >= minMs ? gap : null;
  }

  bool _hasAnyVocalAt(int ms) {
    final lines = _lyrics?.lines ?? const <LyricLine>[];
    for (var i = 0; i < lines.length; i++) {
      if (_blank[i]) continue;
      final line = lines[i];
      if (line.startTimeMs > ms) break;
      final end = _effectiveEndMs[i];
      if (end != null) {
        if (ms < end) return true;
      } else if (i == _indexFor(ms)) {
        return true;
      }
    }
    return false;
  }

  int _lastStartedVocalIndex(int rawMs) {
    final lines = _lyrics?.lines ?? const <LyricLine>[];
    final idx = _indexFor(rawMs);
    for (var i = math.min(idx, lines.length - 1); i >= 0; i--) {
      if (!_blank[i]) return i;
    }
    return -1;
  }

  int _nextVocalIndex(int startIndex) {
    for (var i = startIndex; i < _blank.length; i++) {
      if (!_blank[i]) return i;
    }
    return -1;
  }

  int _activeIndexFor(int rawMs) {
    final lines = _lyrics?.lines ?? const <LyricLine>[];
    var result = -1;
    for (var i = 0; i < lines.length; i++) {
      if (_blank[i]) {
        if (lines[i].startTimeMs <= rawMs) {
          result = i;
        }
        continue;
      }
      if (_lineTriggerMs[i] <= rawMs) {
        result = i;
      } else if (lines[i].startTimeMs - AppleMusicMotion.lineLeadGapExitMs >
          rawMs) {
        break;
      }
    }
    return result;
  }

  Set<int> _computeActiveIndices(int rawMs, LyricsGap? gap) {
    if (!_isSynced || _lyrics == null || _lyrics!.lines.isEmpty) {
      return const {};
    }
    final lines = _lyrics!.lines;
    if (!widget.appleMusicStyle || !_useEndTimings) {
      final focus = _legacyFocusEntryFor(rawMs, gap);
      if (focus >= 0 && focus < lines.length && !_blank[focus]) {
        return {focus};
      }
      return const {};
    }

    // During a >= 7000ms instrumental gap before its 1300ms exit window,
    // keep vocal lines unfocused so BreathingDots take center stage.
    if (gap != null &&
        rawMs < gap.endMs - AppleMusicMotion.lineLeadGapExitMs) {
      return const {};
    }

    final active = <int>{};
    for (var i = 0; i < lines.length; i++) {
      if (_blank[i]) continue;
      if (rawMs < _lineTriggerMs[i]) {
        if (lines[i].startTimeMs - AppleMusicMotion.lineLeadGapExitMs > rawMs) {
          break;
        }
        continue;
      }
      final exit = _lineExitMs.elementAtOrNull(i);
      if (exit != null) {
        if (rawMs < exit) {
          active.add(i);
        }
      } else if (i == _activeIndex) {
        active.add(i);
      }
    }

    // Apple Music 7.0 (`PlayerLyricsViewFragment.f:441` + `C4011x.java:1779`
    // `g1.E` / `S0.java:636`):
    // - On `< 7000ms` inter-line breaths (`gap == null`), keep the most
    //   recently started line gracefully lit until the next line enters its
    //   lookahead window rather than snapping dark prematurely.
    // - When a sustained outer line outlives an inner overlapping line, also
    //   hold `lastStarted` whenever `lastStarted > max(active)` so focus never
    //   jumps backward when the active set shrinks to a subset.
    if (gap == null) {
      final lastStarted = _lastStartedVocalIndex(rawMs);
      if (lastStarted >= 0 &&
          (active.isEmpty || lastStarted > active.reduce(math.max))) {
        final end = _effectiveEndMs[lastStarted];
        final nextIdx = _nextVocalIndex(lastStarted + 1);
        final isLongTailAfterLastLine =
            nextIdx < 0 &&
            end != null &&
            rawMs - end >= AppleMusicMotion.minimumGapMs;
        if (!isLongTailAfterLastLine) {
          active.add(lastStarted);
        }
      }
    }

    return active;
  }

  int _legacyFocusEntryFor(int rawMs, LyricsGap? gap) {
    if (gap != null) {
      if (widget.appleMusicStyle &&
          rawMs >= gap.endMs - AppleMusicMotion.lineLeadGapExitMs) {
        if (gap.beforeLine) return gap.entry;
        for (var i = gap.entry + 1; i < _blank.length; i++) {
          if (!_blank[i]) return i;
        }
      }
      return gap.rowId;
    }
    if (_activeIndex < 0) return 0;
    if (_activeIndex < _blank.length && _blank[_activeIndex]) {
      for (var i = _activeIndex - 1; i >= 0; i--) {
        if (!_blank[i]) return i;
      }
    }
    return _activeIndex;
  }

  /// 对焦项：呼吸点所在项（-1 为前奏，负值 `-(i+2)` 为 `endTimeMs` 间隙）或最新进入的激活行
  /// （对齐 AM 7.0 `treeSet.last()`：重叠行进入提前量时立即滚动到新行，不再卡在旧行顶部）。
  int _focusEntryFor(int rawMs, LyricsGap? gap, {Set<int>? activeSet}) {
    if (gap != null) {
      if (widget.appleMusicStyle &&
          rawMs >= gap.endMs - AppleMusicMotion.lineLeadGapExitMs) {
        if (gap.beforeLine) return gap.entry;
        for (var i = gap.entry + 1; i < _blank.length; i++) {
          if (!_blank[i]) return i;
        }
      }
      return gap.rowId;
    }
    final active = activeSet ?? _activeIndices;
    if (widget.appleMusicStyle && _useEndTimings && active.isNotEmpty) {
      return active.reduce(math.max);
    }
    return _legacyFocusEntryFor(rawMs, null);
  }

  double get _focusTopY {
    if (widget.appleMusicStyle) {
      final visibleHeight = math.max(0.0, _viewportHeight - widget.topInset);
      return math.max(
        widget.topInset,
        widget.topInset + visibleHeight * _style.lyricsFocusPosition - 2,
      );
    }
    return (widget.topInset +
            (_viewportHeight - widget.topInset - widget.bottomInset).clamp(
              0.0,
              double.infinity,
            ) *
                _style.lyricsFocusPosition)
        .clamp(0.0, _viewportHeight);
  }

  /// 最后一个 startTimeMs <= ms 的行；在第一行之前返回 -1。
  int _indexFor(int ms) {
    final lines = _lyrics?.lines ?? const <LyricLine>[];
    var lo = 0, hi = lines.length - 1, result = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].startTimeMs <= ms) {
        result = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return result;
  }

  void _syncPlayingState(bool isPlaying) {
    if (_isPlaying == isPlaying) return;
    _isPlaying = isPlaying;
    final reported = _reportedRawMs;
    _anchorMs = reported;
    _timerFloorMs = reported;
    _driftHoldMs = 0;
    if (_richLyricsEnabled && _isPlaying && _interactionActive) {
      _anchorStopwatch
        ..reset()
        ..start();
      _scheduleNextDeadline();
    } else {
      _anchorStopwatch.stop();
      _deadlineTimer?.cancel();
      _deadlineTimer = null;
    }
  }

  int? _nextTransitionDeadlineMs(int nowMs) {
    final lines = _lyrics?.lines;
    if (lines == null || lines.isEmpty) return null;
    int? best;
    void consider(int candidate) {
      if (candidate > nowMs && (best == null || candidate < best!)) {
        best = candidate;
      }
    }

    if (widget.appleMusicStyle) {
      for (var i = 0; i < lines.length; i++) {
        if (_blank[i]) {
          consider(lines[i].startTimeMs);
          continue;
        }
        consider(_lineTriggerMs[i]);
        final preGapStart = _preGapStart[i];
        if (preGapStart != null) consider(preGapStart);
        if (_activeIndices.contains(i)) {
          final end = _effectiveEndMs[i];
          if (end != null) {
            consider(_lineExitMs.elementAtOrNull(i) ?? end);
            if (_nextVocalIndex(i + 1) < 0) {
              consider(end + AppleMusicMotion.minimumGapMs);
            }
          }
        }
      }
      final gap = _currentGapAt(nowMs);
      if (gap != null) {
        consider(gap.endMs - AppleMusicMotion.lineLeadGapExitMs);
        consider(gap.endMs - 300);
      }
    } else {
      for (var i = 0; i < lines.length; i++) {
        consider(lines[i].startTimeMs - _leadMs);
      }
    }
    return best;
  }

  void _scheduleNextDeadline() {
    _deadlineTimer?.cancel();
    _deadlineTimer = null;
    if (!_richLyricsEnabled ||
        !mounted ||
        !_isSynced ||
        !_isPlaying ||
        !_interactionActive) {
      return;
    }
    final nowMs = _rawMs;
    final nextMs = _nextTransitionDeadlineMs(nowMs);
    if (nextMs == null) return;
    final delayMs = math.max(1, (nextMs - nowMs) + _driftHoldMs);
    _deadlineTimer = Timer(
      Duration(milliseconds: delayMs),
      () => _onDeadline(nextMs),
    );
  }

  void _onDeadline(int targetRawMs) {
    _deadlineTimer = null;
    if (!_richLyricsEnabled ||
        !mounted ||
        !_isSynced ||
        !_isPlaying ||
        !_interactionActive) {
      return;
    }
    _timerFloorMs = math.max(_timerFloorMs, targetRawMs);
    _driftHoldMs = 0;
    _syncPlaybackState();
  }

  void _onPosition() {
    final reported = _reportedRawMs;
    if (_richLyricsEnabled && _isPlaying && _interactionActive) {
      final current = _extrapolatedRawMs;
      final drift = reported - current;
      if (drift < -220 || drift > 220) {
        _anchorMs = reported;
        _timerFloorMs = reported;
        _driftHoldMs = 0;
        _anchorStopwatch
          ..reset()
          ..start();
      } else if (drift >= 0) {
        _anchorMs = reported;
        _timerFloorMs = reported;
        _driftHoldMs = 0;
        _anchorStopwatch
          ..reset()
          ..start();
      } else {
        // Keep line transitions monotonic on minor negative audio jitter
        // (< 220ms) while biasing the next deadline back to 0ms drift.
        _anchorMs = reported;
        _timerFloorMs = current;
        _driftHoldMs = -drift;
        _anchorStopwatch
          ..reset()
          ..start();
      }
    } else {
      _anchorMs = reported;
      _timerFloorMs = reported;
      _driftHoldMs = 0;
    }
    if (!_isSynced) return;
    _syncPlaybackState();
  }

  void _syncPlaybackState() {
    if (!_isSynced) return;
    final raw = _rawMs;
    final index = _computeActiveIndex(raw);
    final oldIndex = _activeIndex;
    _activeIndex = index;
    final gap = _currentGapAt(raw);
    final nextActive = _computeActiveIndices(raw, gap);
    final activeSetChanged = !setEquals(nextActive, _activeIndices);
    _activeIndices = nextActive;
    final focus = _focusEntryFor(raw, gap, activeSet: nextActive);
    final gapRowId = gap?.rowId;
    final focusChanged = focus != _renderedFocus;
    final gapChanged = gapRowId != _renderedGapRowId;
    _scheduleNextDeadline();
    if (index == oldIndex &&
        !activeSetChanged &&
        (!widget.appleMusicStyle || (!focusChanged && !gapChanged))) {
      return;
    }
    final before = widget.appleMusicStyle && focusChanged
        ? _captureRows()
        : null;
    if (widget.appleMusicStyle && focusChanged) {
      _moveDurationMs =
          _richLyricsEnabled && focus >= 0 && focus < _lineMoveDurationMs.length
          ? _lineMoveDurationMs[focus]
          : 750;
    }
    if (widget.appleMusicStyle && gapChanged && !focusChanged) {
      _gapReflowPending = true;
    }
    setState(() {
      _activeIndex = index;
      _activeIndices = nextActive;
    });
    if (!_browsing && (!widget.appleMusicStyle || focusChanged)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_translationReveal.isAnimating) {
          _animateTranslationTo(_translationTarget);
        } else {
          _scrollToActive(before: before);
        }
      });
    }
  }

  RenderBox? _boxOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    return box != null && box.hasSize ? box : null;
  }

  double? _activeScrollTarget() {
    if (!mounted || _lineKeys.isEmpty || _viewportHeight <= 0) return null;
    final position = _scroll.hasClients ? _scroll.position : null;
    if (position == null || !position.hasContentDimensions) return null;
    final raw = _rawMs;
    final focus = _focusEntryFor(raw, _currentGapAt(raw));
    final key =
        _rowKey(focus) ??
        _lineKeys[focus.clamp(0, _lineKeys.length - 1)];
    final box = _boxOf(key);
    if (box == null) return null;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return null;

    var collapsing = 0.0;
    if (focus >= 0 && !widget.appleMusicStyle) {
      final first = _offsetOf(viewport, _lineKeys.first);
      final intro = _offsetOf(viewport, _introKey);
      if (first != null && intro != null) collapsing += first - intro;
      for (var i = 0; i < focus; i++) {
        if (_blank[i]) {
          final start = _offsetOf(viewport, _lineKeys[i]);
          final end = _offsetOf(viewport, _lineKeys[i + 1]);
          if (start != null && end != null) collapsing += end - start;
        }
      }
    }

    final reveal = viewport.getOffsetToReveal(box, 0, rect: Rect.zero).offset;
    return math.max(position.minScrollExtent, reveal - _focusTopY - collapsing);
  }

  double? _offsetOf(RenderAbstractViewport viewport, GlobalKey key) {
    final box = _boxOf(key);
    return box == null
        ? null
        : viewport.getOffsetToReveal(box, 0, rect: Rect.zero).offset;
  }

  double? _translationLayoutTarget() {
    if (!_translationFramePending &&
        !_pronunciationFramePending &&
        !_gapReflowPending &&
        !_bgReflowPending) {
      return null;
    }
    final translationActive = _translationFramePending;
    _translationFramePending = false;
    _pronunciationFramePending = false;
    _gapReflowPending = false;
    _bgReflowPending = false;
    if (!mounted || _browsing || !_isSynced) return null;
    if (widget.appleMusicStyle &&
        (!_interactionActive || _touches.isNotEmpty || _userScrolling)) {
      _pendingAnchor = true;
      return null;
    }
    final target = _activeScrollTarget();
    if (target == null) return null;
    if (!translationActive) return target;
    final distance = _translationTarget - _translationScrollStart;
    final progress = distance == 0
        ? 1.0
        : ((_translationReveal.value - _translationScrollStart) / distance)
              .clamp(0.0, 1.0);
    return target - _translationScrollDelta * (1 - progress);
  }

  void _scrollToActive({bool animate = true, Map<int, double>? before}) {
    if (!mounted) return;
    if (widget.appleMusicStyle && !_isSynced) return;
    final smooth =
        animate &&
        !context.reduceMotion &&
        !DebugToggles.instance.isOff(DebugToggle.lyricsScroll);
    if (widget.appleMusicStyle &&
        (!_interactionActive ||
            _touches.isNotEmpty ||
            _userScrolling ||
            _browsing)) {
      _pendingAnchor = true;
      return;
    }
    final target = _activeScrollTarget();
    if (target == null) return;
    final position = _scroll.position;
    if (widget.appleMusicStyle) {
      final bounded = target.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      final delta = bounded - position.pixels;
      final snapshots = before ?? _captureRows();
      final raw = _rawMs;
      _moveFocus = _focusEntryFor(raw, _currentGapAt(raw));
      final offsets = <int, double>{};
      for (final rowId in _allRowIds) {
        final key = _rowKey(rowId);
        final box = key == null ? null : _boxOf(key);
        if (box != null && snapshots.containsKey(rowId)) {
          offsets[rowId] =
              snapshots[rowId]! - (box.localToGlobal(Offset.zero).dy - delta);
        }
      }
      _moveOffsets = offsets;
      _move.duration = Duration(
        milliseconds: _moveDurationMs + AppleMusicMotion.maxCascadeDelayMs,
      );
      position.jumpTo(bounded);
      _pendingAnchor = false;
      if (smooth) {
        _move.forward(from: 0);
      } else {
        _move.value = 1;
      }
      return;
    }
    if ((target - position.pixels).abs() < 0.5) return;
    if (smooth) {
      position.animateTo(
        target,
        duration: _scrollDuration,
        curve: _scrollCurve,
      );
    } else {
      position.jumpTo(target);
    }
  }

  bool _onScrollNotification(ScrollNotification n) {
    if (!_isSynced || n.depth != 0) return false;
    if (widget.appleMusicStyle) {
      if ((n is ScrollStartNotification && n.dragDetails != null) ||
          (n is UserScrollNotification &&
              n.direction != ScrollDirection.idle)) {
        _browseTimer?.cancel();
        _userScrolling = true;
        _move.stop();
        if (!_browsing) setState(() => _browsing = true);
      } else if (n is ScrollEndNotification) {
        _userScrolling = false;
        if (_browsing) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _scheduleBrowseResume(),
          );
          WidgetsBinding.instance.ensureVisualUpdate();
        }
      }
      return false;
    }
    if (n is! UserScrollNotification) return false;
    _browseTimer?.cancel();
    if (!_browsing) setState(() => _browsing = true);
    _browseTimer = Timer(_browseHold, _endBrowsing);
    return false;
  }

  void _scheduleBrowseResume() {
    if (!mounted) return;
    _browseTimer?.cancel();
    if (!_interactionActive ||
        !_browsing ||
        _touches.isNotEmpty ||
        _userScrolling) {
      return;
    }
    if (_scroll.hasClients && _scroll.position.isScrollingNotifier.value) {
      return;
    }
    _browseTimer = Timer(_appleBrowseHold, _endBrowsing);
  }

  void _pointerUp(int pointer) {
    if (!_touches.remove(pointer)) return;
    if (_touches.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_browsing) {
          _scheduleBrowseResume();
        } else if (_pendingAnchor) {
          _scrollToActive();
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  void _endBrowsing() {
    if (!mounted) return;
    if (widget.appleMusicStyle &&
        (!_interactionActive ||
            _touches.isNotEmpty ||
            _userScrolling ||
            (_scroll.hasClients &&
                _scroll.position.isScrollingNotifier.value))) {
      return;
    }
    setState(() => _browsing = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive());
  }

  void _seekToLine(LyricLine line) {
    _browseTimer?.cancel();
    if (!widget.remote) {
      final targetRaw = line.startTimeMs + _remoteLeadMs;
      _anchorMs = targetRaw;
      _timerFloorMs = targetRaw;
      _driftHoldMs = 0;
      if (_richLyricsEnabled && _isPlaying && _interactionActive) {
        _anchorStopwatch
          ..reset()
          ..start();
      } else {
        _anchorStopwatch
          ..stop()
          ..reset();
      }
    }
    _seek(Duration(milliseconds: line.startTimeMs));
    if (_browsing) setState(() => _browsing = false);
    if (!widget.remote && _isSynced) {
      _syncPlaybackState();
    }
    if (widget.appleMusicStyle) {
      _pendingAnchor = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_releasePointer);
    _translation.removeListener(_onTranslation);
    if (_ownsTranslation) _translation.dispose();
    _browseTimer?.cancel();
    _deadlineTimer?.cancel();
    _deadlineTimer = null;
    _anchorStopwatch.stop();
    _position.removeListener(_onPosition);
    _translationReveal.dispose();
    _pronunciationReveal.dispose();
    _move.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPlaying = widget.remote
        ? context.select<ConnectProvider, bool>(
            (provider) => provider.player.isAudible,
          )
        : context.select<PlaybackProvider, bool>(
            (provider) => provider.isPlaying && !provider.isBuffering,
          );
    final style = context.select<PreferencesProvider?, AppPreferences>(
      (p) => p?.prefs ?? AppPreferences.defaults,
    );
    if (style.lyricsScale != _style.lyricsScale ||
        style.lyricsAlign != _style.lyricsAlign ||
        style.lyricsFocusPosition != _style.lyricsFocusPosition ||
        style.lyricsBilingual != _style.lyricsBilingual ||
        style.richLyricsEnabled != _style.richLyricsEnabled ||
        style.lyricsKaraoke != _style.lyricsKaraoke) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToActive(animate: false),
      );
    }
    _style = style;
    if (_richLyricsEnabled != _timingsRichMode) {
      _syncRichModeState();
    } else if (_lyrics != null && _isSyllableMode != _timingsSyllableMode) {
      _recomputeLineTriggers();
      _scheduleNextDeadline();
    }
    _syncPlayingState(isPlaying);
    final target = Localizations.localeOf(context).toLanguageTag();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final translationNeedsSync = !_translationIsCurrent;
        _translationLyrics = _lyrics;
        _translationTrackUri = widget.track.uri;
        _translation.configure(
          _lyrics,
          style,
          target,
          query: LyricsQuery.fromTrack(widget.track),
        );
        if (translationNeedsSync) _onTranslation();
      }
    });

    final trackId = widget.track.id;
    final generation = context.select<SpotifyProvider, int>(
      (s) => s.lyricsGenerationFor(trackId),
    );
    if (generation != _generation) {
      // 渐进升级命中缓存时保留当前歌词直至 post-frame 平滑切换，避免闪现加载骨架。
      final upgraded = context.read<SpotifyProvider>().cachedLyrics(
        widget.track.id,
      );
      if (upgraded == null) {
        _lyrics = null;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(_load);
      });
      _generation = generation;
    }
    final lyrics = _lyrics;
    if (lyrics == null) return LyricsLoadingLines(topInset: widget.topInset);
    if (lyrics.lines.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(
          top: widget.topInset,
          bottom: widget.bottomInset,
        ),
        child: Center(
          child: EmptyState(
            icon: Icons.lyrics_outlined,
            title: context.l10n.lyricsUnavailableTitle,
            message: context.l10n.lyricsUnavailableMessage,
            onDark: true,
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxHeight != _viewportHeight ||
            constraints.maxWidth != _viewportWidth) {
          _viewportHeight = constraints.maxHeight;
          _viewportWidth = constraints.maxWidth;
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _scrollToActive(animate: false),
          );
        }
        return _buildLines(lyrics, isPlaying);
      },
    );
  }

  Widget _buildLines(SpotifyLyrics lyrics, bool isPlaying) {
    final focusY = _focusTopY;
    final centered = _style.lyricsAlign == LyricsAlign.center;
    final fontSize =
        (widget.appleMusicStyle ? widget.appleFontSize : widget.fontSize) *
        _style.lyricsScale;
    final lines = lyrics.lines;

    final raw = _rawMs;
    final gap = _currentGapAt(raw);
    final focus = _focusEntryFor(raw, gap);
    _renderedFocus = focus;
    _renderedGapRowId = gap?.rowId;
    final activeSet = _activeIndices;

    final rank = List<int>.filled(lines.length, 0);
    var visible = gap?.rowId == -1 ? 1 : 0;
    for (var i = 0; i < lines.length; i++) {
      rank[i] = visible;
      if (!(_isSynced && _blank[i] && !(gap != null && !gap.beforeLine && gap.entry == i))) {
        visible++;
      }
    }
    final focusRank = focus < 0
        ? 0
        : rank[focus.clamp(0, math.max(0, lines.length - 1))];

    final rich = _richLyricsEnabled;
    final showPron =
        rich &&
        _translationIsCurrent &&
        (_translation.showPronunciation || _pronunciationReveal.value > 0);
    final pronProg = rich && _translationIsCurrent
        ? _pronunciationReveal.value.clamp(0.0, 1.0)
        : 0.0;
    final remoteLead = widget.remote ? _style.remoteLyricsLeadMs : 0;
    final maskEnabled =
        !PerfFlags.noLyricsMask &&
        !DebugToggles.of(context).isOff(DebugToggle.lyricsMask);
    final powerSaving = context.tokens.powerSaving;

    return Listener(
      onPointerDown: widget.appleMusicStyle
          ? (event) {
              _touches.add(event.pointer);
              _browseTimer?.cancel();
            }
          : null,
      onPointerUp: widget.appleMusicStyle
          ? (event) => _pointerUp(event.pointer)
          : null,
      onPointerCancel: widget.appleMusicStyle
          ? (event) => _pointerUp(event.pointer)
          : null,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: ValueListenableBuilder<double?>(
          valueListenable: LiquidArtworkBackground.luminance,
          builder: (context, bgLuminance, _) {
            // Enable Apple Music 7.0 PorterDuff.Mode.ADD (BlendMode.plus) on
            // dark/saturated backdrops so inactive 0.18/0.45 white text picks
            // up flowing artwork hues, while falling back cleanly on bright/white
            // covers (> 0.55 luminance) or powerSaving mode.
            final useAdditive =
                rich &&
                widget.appleMusicStyle &&
                !powerSaving &&
                (bgLuminance == null || bgLuminance <= 0.55);
            return LyricsEdgeMask(
              enabled: maskEnabled,
              additive: useAdditive,
              topClip: widget.topInset,
              shaderCallback: (rect) => widget.appleMusicStyle
                  ? _appleEdgeFade(rect)
                  : _classicEdgeFade(rect),
              child: RawScrollbar(
                controller: _scroll,
                thumbColor: Colors.white38,
                thickness: 5,
                radius: const Radius.circular(3),
                notificationPredicate: (n) => n.depth == 0 && _browsing,
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(scrollbars: false),
                  child: SingleChildScrollView(
                    controller: _scroll,
                    clipBehavior: useAdditive && maskEnabled
                        ? Clip.none
                        : Clip.hardEdge,
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      widget.appleMusicStyle
                          ? widget.applePadding
                          : widget.horizontalPadding,
                      focusY,
                      widget.appleMusicStyle
                          ? widget.applePadding
                          : widget.horizontalPadding,
                      _viewportHeight - focusY,
                    ),
                    child: Column(
                      crossAxisAlignment: centered
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.start,
                      children: [
                        if (!_isSynced)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Text(
                              context.l10n.lyricsUnsynced,
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (_isSynced)
                          KeyedSubtree(
                            key: _introKey,
                            child: _movingRow(
                              -1,
                              _gapEntry(
                                gap != null &&
                                        !gap.beforeLine &&
                                        gap.entry == -1
                                    ? gap
                                    : null,
                                fontSize,
                                centered,
                                alignEnd: rich && _nextVocalIsEndAligned(0),
                                isPlaying: isPlaying,
                              ),
                            ),
                          ),
                        for (var i = 0; i < lyrics.lines.length; i++) ...[
                          if (rich && _isSynced && _preGapKeys.containsKey(i))
                            KeyedSubtree(
                              key: _preGapKeys[i],
                              child: _movingRow(
                                -(i + 2),
                                _gapEntry(
                                  gap != null &&
                                          gap.beforeLine &&
                                          gap.entry == i
                                      ? gap
                                      : null,
                                  fontSize,
                                  centered,
                                  alignEnd:
                                      !centered &&
                                      lines[i].alignment == LyricAlignment.end,
                                  isPlaying: isPlaying,
                                ),
                              ),
                            ),
                          if (_isSynced && _blank[i])
                            KeyedSubtree(
                              key: _lineKeys[i],
                              child: _movingRow(
                                i,
                                _gapEntry(
                                  gap != null &&
                                          !gap.beforeLine &&
                                          gap.entry == i
                                      ? gap
                                      : null,
                                  fontSize,
                                  centered,
                                  alignEnd:
                                      rich && _nextVocalIsEndAligned(i + 1),
                                  isPlaying: isPlaying,
                                ),
                              ),
                            )
                          else
                            _buildVocalRow(
                              i,
                              lines[i],
                              fontSize: fontSize,
                              centered: centered,
                              isPlaying: isPlaying,
                              useRepaintBoundary: !(useAdditive && maskEnabled),
                              isActive: _isSynced
                                  ? (_useEndTimings
                                        ? activeSet.contains(i)
                                        : rank[i] == focusRank)
                                  : true,
                              distance: _isSynced
                                  ? (_useEndTimings
                                        ? (activeSet.contains(i)
                                              ? 0
                                              : (rank[i] - focusRank == 0
                                                    ? 1
                                                    : rank[i] - focusRank))
                                        : rank[i] - focusRank)
                                  : 0,
                              showPronunciation: showPron,
                              pronunciationProgress: pronProg,
                              remoteLeadMs: remoteLead,
                            ),
                        ],
                        KeyedSubtree(
                          key: _sourceKey,
                          child: _movingRow(
                            lyrics.lines.length,
                            _footer(
                              context,
                              lyrics,
                              fontSize: fontSize,
                              centered: centered,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  bool _nextVocalIsEndAligned(int startIndex) {
    final lines = _lyrics?.lines;
    if (lines == null) return false;
    for (var i = startIndex; i < lines.length; i++) {
      if (!_blank[i]) {
        return lines[i].alignment == LyricAlignment.end;
      }
    }
    return false;
  }

  Widget _buildVocalRow(
    int i,
    LyricLine line, {
    required double fontSize,
    required bool centered,
    required bool isPlaying,
    required bool useRepaintBoundary,
    required bool isActive,
    required int distance,
    required bool showPronunciation,
    required double pronunciationProgress,
    required int remoteLeadMs,
  }) {
    final rich = _richLyricsEnabled;
    final translationText = _translationIsCurrent
        ? _visibleTranslations?.elementAtOrNull(i)
        : null;
    final useKaraoke =
        rich &&
        widget.appleMusicStyle &&
        widget.karaokeEnabled &&
        _style.lyricsKaraoke &&
        _isSynced &&
        line.hasWordTimings;

    final Widget lineWidget = useKaraoke
        ? KaraokeLineView(
            line: line,
            position: _position,
            leadMs: remoteLeadMs,
            clockMs: () => _extrapolatedRawMs,
            isPlaying: isPlaying,
            isActive: isActive,
            isBrowsing: _browsing,
            unsynced: !_isSynced,
            fontSize: fontSize,
            centered: centered,
            translation: translationText,
            translationProgress: _translationReveal.value,
            showPronunciation: showPronunciation,
            pronunciationProgress: pronunciationProgress,
            cursor: widget.lineCursor,
            onTap: _isSynced ? () => _seekToLine(line) : null,
            onBackgroundReflow: _onBackgroundReflow,
          )
        : LyricLineView(
            appleMusicStyle: widget.appleMusicStyle,
            text: line.words,
            translation: translationText,
            translationProgress: _translationReveal.value,
            pronunciation: rich && showPronunciation
                ? line.pronunciation
                : null,
            pronunciationProgress: rich ? pronunciationProgress : 0,
            backgroundText: rich && line.hasBackgroundVocals
                ? (line.backgroundText.trim().isNotEmpty
                      ? line.backgroundText
                      : line.backgroundWords.map((w) => w.text).join())
                : null,
            backgroundTranslation: rich ? line.backgroundTranslation : null,
            backgroundPronunciation: rich ? line.backgroundPronunciation : null,
            fontSize: fontSize,
            centered: centered,
            alignment: rich ? line.alignment : LyricAlignment.full,
            distance: distance,
            focusAll: !_isSynced || _browsing,
            isBrowsing: rich && _browsing,
            unsynced: !_isSynced,
            cursor: widget.lineCursor,
            onTap: _isSynced ? () => _seekToLine(line) : null,
            onBackgroundReflow: _onBackgroundReflow,
          );

    if (useRepaintBoundary) {
      return RepaintBoundary(
        key: _lineKeys[i],
        child: _movingRow(i, lineWidget),
      );
    }
    return KeyedSubtree(
      key: _lineKeys[i],
      child: _movingRow(i, lineWidget),
    );
  }

  /// 词曲作者署名行（若存在）+ 歌词来源小字。
  Widget _footer(
    BuildContext context,
    SpotifyLyrics lyrics, {
    required double fontSize,
    bool centered = false,
  }) {
    final songwriters = lyrics.songwriters;
    final sourceWidget = _sourceLabel(
      context,
      lyrics.provider,
      fontSize: fontSize,
      centered: centered,
    );
    if (!_richLyricsEnabled || songwriters.isEmpty) return sourceWidget;
    final prefix = _songwritersPrefix(context);
    return Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Text(
            '$prefix${songwriters.join(', ')}',
            textAlign: centered ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.45),
              fontSize: (fontSize * 0.52).clamp(13.0, 18.0),
              fontWeight: FontWeight.w500,
              height: 1.35,
              letterSpacing: -0.1,
            ),
          ),
        ),
        sourceWidget,
      ],
    );
  }

  static String _songwritersPrefix(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode.toLowerCase();
    return switch (lang) {
      'zh' => '词曲：',
      'ja' => '作詞・作曲：',
      _ => 'Written by ',
    };
  }

  Widget _sourceLabel(
    BuildContext context,
    LyricsProvider provider, {
    required double fontSize,
    bool centered = false,
  }) {
    final source = _translationIsCurrent ? _translation.source : null;
    final lines = [
      LyricsSourceLabel.textOf(context, provider),
      if (source != null && source != provider)
        LyricsSourceLabel.translationOf(context, source),
    ].whereType<String>().toList();
    final progress =
        !widget.appleMusicStyle &&
            _translationIsCurrent &&
            (_visibleTranslations?.isNotEmpty ?? false)
        ? _translationReveal.value.clamp(0.0, 1.0)
        : 0.0;
    return Transform.translate(
      offset: Offset(0, -fontSize * 0.3 * progress),
      child: LyricsSourceLabel(
        lines: lines,
        fontSize: _sourceLabelFontSize,
        duration: context.motion(
          widget.appleMusicStyle
              ? AppleMusicMotion.moveDuration
              : _scrollDuration,
        ),
        curve: widget.appleMusicStyle
            ? AppleMusicMotion.moveCurve
            : _scrollCurve,
        centered: centered,
      ),
    );
  }

  Shader _classicEdgeFade(Rect rect) {
    final h = math.max(1.0, rect.height);
    final topStart = (widget.topInset / h).clamp(0.0, 1.0);
    if (topStart >= 1.0) {
      return const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.transparent],
      ).createShader(rect);
    }
    final visibleFrac = 1.0 - topStart;
    final topFadeEnd = (topStart + 0.14 * visibleFrac).clamp(topStart, 1.0);
    final bottomFadeStart = (topStart + 0.82 * visibleFrac).clamp(
      topFadeEnd,
      1.0,
    );
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [
        Colors.transparent,
        Colors.transparent,
        Colors.black,
        Colors.black,
        Colors.transparent,
      ],
      stops: [0.0, topStart, topFadeEnd, bottomFadeStart, 1.0],
    ).createShader(rect);
  }

  Shader _appleEdgeFade(Rect rect) {
    final h = math.max(1.0, rect.height);
    final topStart = (widget.topInset / h).clamp(0.0, 1.0);
    if (topStart >= 1.0) {
      return const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.transparent],
      ).createShader(rect);
    }
    // Apple Music 7.0 (`fragment_player_lyrics_sheet.xml` + `W1()`):
    // lyrics are 100% masked (`alpha = 0`) across the entire `[0, topInset]`
    // top header region and fade `0 -> 1` over a 7% zone strictly *below* it.
    final visibleFrac = 1.0 - topStart;
    final maxTopFade = 0.07 * visibleFrac;
    final topFadeSpan = ((_focusTopY - widget.topInset) / h).clamp(
      0.0,
      maxTopFade,
    );
    final topFadeEnd = (topStart + topFadeSpan).clamp(topStart, 1.0);
    final controlTop = (1.0 - widget.bottomInset / h).clamp(topFadeEnd, 1.0);
    final fadeStart = math.max(topFadeEnd, controlTop - 0.2775 * visibleFrac);
    final stops = <double>[
      0.0,
      topStart,
      topFadeEnd,
      fadeStart,
      fadeStart + (controlTop - fadeStart) * (0.24 / 0.2775),
      controlTop,
      1.0,
    ];
    const alphas = <double>[0.0, 0.0, 1.0, 1.0, 0x0D / 255, 0.0, 0.0];
    double alphaAt(double t) {
      if (t <= topStart) return 0.0;
      for (var i = 0; i < stops.length - 1; i++) {
        if (t <= stops[i + 1]) {
          final span = stops[i + 1] - stops[i];
          if (span <= 0) return alphas[i + 1];
          final k = ((t - stops[i]) / span).clamp(0.0, 1.0);
          return alphas[i] + (alphas[i + 1] - alphas[i]) * k;
        }
      }
      return alphas.last;
    }

    const edge = 0.01;
    final topEdge = (topStart + edge * visibleFrac).clamp(topStart, 1.0);
    final bottomEdge = (1.0 - edge * visibleFrac).clamp(topStart, 1.0);
    double edgeAt(double t) {
      if (t <= topStart) return 0.0;
      final topK = topEdge > topStart
          ? ((t - topStart) / (topEdge - topStart)).clamp(0.0, 1.0)
          : 1.0;
      final botK = bottomEdge < 1.0
          ? ((1.0 - t) / (1.0 - bottomEdge)).clamp(0.0, 1.0)
          : 1.0;
      return topK * botK;
    }

    final knots = <double>{...stops, topEdge, bottomEdge}.toList()..sort();
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        for (final t in knots)
          Colors.black.withValues(alpha: alphaAt(t) * edgeAt(t)),
      ],
      stops: knots,
    ).createShader(rect);
  }

  Widget _movingRow(int rowId, Widget child) => !widget.appleMusicStyle
      ? child
      : AnimatedBuilder(
          animation: _move,
          child: child,
          builder: (_, child) => Transform.translate(
            offset: Offset(0, _moveOffset(rowId)),
            child: child,
          ),
        );

  Widget _gapEntry(
    LyricsGap? gap,
    double fontSize,
    bool centered, {
    bool alignEnd = false,
    required bool isPlaying,
  }) {
    final child = gap == null
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: EdgeInsets.symmetric(vertical: fontSize * 0.4),
            child: SizedBox(
              width: double.infinity,
              height: fontSize * 1.3,
              child: Align(
                alignment: centered
                    ? Alignment.center
                    : alignEnd
                    ? AlignmentDirectional.centerEnd
                    : AlignmentDirectional.centerStart,
                child: BreathingDots(
                  appleMusicStyle: widget.appleMusicStyle,
                  key: ValueKey(gap.startMs),
                  position: _position,
                  isPlaying: isPlaying,
                  leadMs: widget.appleMusicStyle
                      ? _remoteLeadMs
                      : _leadMs + _remoteLeadMs,
                  startMs: gap.startMs,
                  endMs: gap.endMs,
                  dotSize: widget.appleMusicStyle ? 10 : fontSize * 0.4,
                  centered: centered,
                  alignEnd: alignEnd && !centered,
                ),
              ),
            ),
          );
    if (widget.appleMusicStyle) return child;
    return AnimatedSize(
      duration: context.motion(_scrollDuration),
      curve: _scrollCurve,
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}
