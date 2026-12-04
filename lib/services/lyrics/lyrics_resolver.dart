import 'dart:async';

import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../../models/lyrics_source.dart';
import 'amll_ttml_source.dart';
import 'community_lyrics.dart';
import 'lrclib_lyrics_source.dart';
import 'lyrics_disk_cache.dart';
import 'lyrics_language.dart';
import 'lyrics_translation.dart';
import 'netease_translation_source.dart';
import 'qq_translation_source.dart';
import 'translation_source.dart';
import 'zh_script.dart';

/// 合并后的歌词与是否可以缓存（网络问题导致的结果不缓存，下次打开会重试）。
class ResolvedLyrics {
  final SpotifyLyrics lyrics;
  final bool cacheable;

  const ResolvedLyrics(this.lyrics, {this.cacheable = true});
}

/// 歌词来源合并：按用户在设置中配置的优先级（[LyricsSource]）查找原文、逐字富歌词、
/// 中文译词与行级发音（罗马音 / 拼音）。
///
/// 当 [preferRichLyrics] 与 [fallbackEnabled] 同时开启时，采用**质量感知（Quality-Aware）**策略：
/// - 首个返回 `SYLLABLE_SYNCED` 的富歌词源立即采用；
/// - 若排在前面的来源（例如 Spotify 官方）仅返回 `LINE_SYNCED`，将其保留为 `bestLineFallback`
///   并立即通过 `onPreliminary` 回调给上层做快速首帧展示，同时继续顺延查询剩余富歌词源
///   （`amllTtml` / `qqMusic` / `netease` / `lrclib`）；
/// - 命中 `SYLLABLE_SYNCED` 即升级返回；若均无逐字数据则回退到 `bestLineFallback`
///   （若查询富源时遇到网络错误，标记 `cacheable: false` 以便下次重试）。
///
/// 附挂外部译文与发音时，完整保留原文的全部富同步字段（区间终点、逐词时间轴、伴唱、
/// 对唱声部与词曲署名）。
class LyricsResolver {
  final Future<SpotifyLyrics> Function(String trackId) _official;

  /// AMLL TTML DB 逐字富歌词来源；为 null 时跳过。
  final AmllTtmlLyricsSource? amllTtml;

  /// LRCLIB 补全来源；为 null 时只用官方歌词。
  final LrclibLyricsSource? fallback;

  /// 网易云译文 / YRC 富歌词来源；为 null 时不查网易云（兼容原有构造参数）。
  final TranslationSource? translation;

  /// QQ 中文译文 / QRC 富歌词来源；为空时保持原有来源链。
  final TranslationSource? qqTranslation;

  Iterable<TranslationSource> get translationSources sync* {
    if (qqTranslation != null) yield qqTranslation!;
    if (translation != null) yield translation!;
  }

  /// 当前解析配置签名：任一影响解析结果的设置变更都会改变签名，使旧解析缓存自动失效。
  String get configSignature {
    final rich = _richLyricsEnabled();
    return [
      'v3',
      rich ? '1' : '0',
      _sourceOrder().map((s) => s.name).join(','),
      _fallbackEnabled() ? '1' : '0',
      _translationEnabled() ? '1' : '0',
      (rich && _preferRichLyrics()) ? '1' : '0',
      (rich && _pronunciationEnabled()) ? '1' : '0',
      rich ? (amllTtml?.effectiveMirrorUrl ?? '') : '',
    ].join('|');
  }

  /// 该曲目在所有外部歌词来源磁盘缓存中的对应键，供智能缓存过期时联动清理。
  List<String> sourceCacheKeys(LyricsQuery query) => [
    if (_richLyricsEnabled()) AmllTtmlLyricsSource.cacheKey(query),
    LrclibLyricsSource.cacheKey(query),
    QqTranslationSource.cacheKey(query),
    NeteaseTranslationSource.cacheKey(query),
  ];

  /// 当前解析器关联的全部去重外部来源磁盘缓存实例。
  List<LyricsDiskCache> get sourceDiskCaches {
    final result = <LyricsDiskCache>[];
    void add(LyricsDiskCache? cache) {
      if (cache != null && !result.contains(cache)) result.add(cache);
    }

    add(amllTtml?.cache);
    add(fallback?.cache);
    for (final source in translationSources) {
      add(source.cache);
    }
    return result;
  }

  /// 是否启用 Apple Music 逐句 / 逐字富歌词总开关（App 中绑定到 `prefs.richLyricsEnabled`，
  /// 默认关闭；独立单测构造时默认 true 以保持单测最小契约）。
  final bool Function() _richLyricsEnabled;

  /// 设置里是否开启了补全；为 false 时行为与只用官方歌词相同。
  final bool Function() _fallbackEnabled;

  /// 是否优先查找逐字富同步歌词（App 中绑定到 `prefs.richLyricsEnabled && prefs.lyricsPreferRich`；
  /// 独立构造时默认 false 以保持旧单测的最小请求契约）。
  final bool Function() _preferRichLyrics;

  /// 是否在加载原文时预取双语歌词；主动翻译由 translate 单独处理。
  final bool Function() _translationEnabled;

  /// 是否主动向外部来源查询并附挂行级发音 / 罗马音（绑定到
  /// `prefs.richLyricsEnabled && prefs.lyricsAutoPronunciation`）。
  final bool Function() _pronunciationEnabled;

  /// 歌词来源优先级，每次查询时读取（解析途中改顺序以改后为准）。
  final List<LyricsSource> Function() _sourceOrder;

  /// 选定来源超过这段时间还没返回时，同时按优先级自动解析，先把结果作为首帧交给上层，
  /// 选定来源返回后再替换（例如 AMLL 镜像超时要等 10 秒左右才回退 GitHub）。
  final Duration pinnedSourceGrace;

  LyricsResolver(
    this._official, {
    this.amllTtml,
    this.fallback,
    bool Function()? richLyricsEnabled,
    bool Function()? fallbackEnabled,
    bool Function()? preferRichLyrics,
    this.translation,
    this.qqTranslation,
    bool Function()? translationEnabled,
    bool Function()? pronunciationEnabled,
    List<LyricsSource> Function()? sourceOrder,
    this.pinnedSourceGrace = const Duration(milliseconds: 1500),
  }) : _richLyricsEnabled = richLyricsEnabled ?? (() => true),
       _fallbackEnabled = fallbackEnabled ?? (() => true),
       _preferRichLyrics = preferRichLyrics ?? (() => false),
       _translationEnabled = translationEnabled ?? (() => true),
       _pronunciationEnabled = pronunciationEnabled ?? (() => false),
       _sourceOrder = sourceOrder ?? (() => LyricsSource.defaultOrder);

  /// 翻译按钮或自动翻译明确发起的查询，不依赖「预加载双语歌词」开关。
  /// QQ / 网易云提供中文译词；只转换译词字形，不把原文转字形冒充翻译。
  /// 部分译文允许继续查已有备用源；只换成覆盖更多且不丢行的整份译词，
  /// 保留准确的来源标识。补查失败时返回已有译文，无任何译文才报告网络错误。
  Future<LyricsTranslation?> translate(
    LyricsQuery query,
    SpotifyLyrics lyrics,
    String target,
  ) async {
    final found = await _findTranslation(query, lyrics, target);
    if (found.translation == null && found.networkError) {
      throw StateError('Lyrics translation source unavailable');
    }
    return found.translation;
  }

  /// 预加载、主动翻译与自动翻译共享同一覆盖率规则和来源顺序。
  Future<({LyricsTranslation? translation, bool networkError})>
  _findTranslation(
    LyricsQuery query,
    SpotifyLyrics lyrics,
    String target,
  ) async {
    var best = LyricsTranslationController.official(lyrics, target);
    if ((best?.isCompleteFor(lyrics) ?? false) ||
        !lyrics.isSynced ||
        lyrics.lines.isEmpty) {
      return (translation: best, networkError: false);
    }
    void consider(LyricsTranslation? candidate) {
      if (candidate?.improvesCoverageOf(best, lyrics) ?? false) {
        best = candidate;
      }
    }

    final language = LyricsLanguage.normalize(target);
    var networkError = false;
    // 按设置里的优先级依次查询：QQ / 网易云只提供中文译词，LRCLIB 受「补全歌词」开关控制。
    for (final id in _sourceOrder()) {
      if (id == LyricsSource.lrclib) {
        if (!_fallbackEnabled()) continue;
        try {
          consider(await fallback?.findTranslation(query, lyrics, target));
        } catch (_) {
          networkError = true;
        }
      } else {
        final source = switch (id) {
          LyricsSource.qqMusic => qqTranslation,
          LyricsSource.netease => translation,
          _ => null,
        };
        if (source == null || !language.startsWith('zh')) continue;
        if (best?.provider == source.provider) continue;
        try {
          final found = await source.find(query, lyrics.lines);
          networkError |= found.networkError;
          final lines = found.lines;
          if (lines != null &&
              lines.length == lyrics.lines.length &&
              lines.any((line) => line.words.trim().isNotEmpty)) {
            final code = LyricsLanguage.of(
              'und',
              lines.map((l) => l.words).join('\n'),
            );
            if (code.startsWith('zh')) {
              consider(
                LyricsTranslation(
                  List.unmodifiable(
                    lines.map(
                      (line) => ZhScript.convert(
                        line.words,
                        toSimplified: language != 'zh-Hant',
                      ),
                    ),
                  ),
                  source.provider,
                ),
              );
            }
          }
        } catch (_) {
          networkError = true;
        }
      }
      if (best?.isCompleteFor(lyrics) ?? false) {
        return (translation: best, networkError: networkError);
      }
    }
    return (translation: best, networkError: networkError);
  }

  /// 歌词页「歌词来源」里可以手动选的来源，按设置里的优先级排列：
  /// 只列出已接入的来源；AMLL TTML 随富歌词总开关隐藏（与设置页一致）。
  List<LyricsSource> get selectableSources => [
    for (final id in _sourceOrder())
      if (switch (id) {
        LyricsSource.spotify => true,
        LyricsSource.amllTtml => _richLyricsEnabled() && amllTtml != null,
        LyricsSource.qqMusic => qqTranslation is OriginalLyricsSource,
        LyricsSource.netease => translation is OriginalLyricsSource,
        LyricsSource.lrclib => fallback != null,
      })
        id,
  ];

  /// 只向 [source] 一个来源查原文（用户在「歌词来源」里明确选择，不受「补全歌词」开关影响），
  /// 不做跨来源升级与 AMLL 替换；关闭富歌词时剥离富字段。来源未接入时返回空结果。
  Future<SourceLyricsLookup> lookupSource(
    LyricsQuery query,
    LyricsSource source,
  ) async {
    SpotifyLyrics? lyrics;
    var networkError = false;
    if (source == LyricsSource.spotify) {
      try {
        lyrics = await _official(query.trackId);
      } catch (_) {
        networkError = true;
      }
    } else {
      final found = await _lookupSource(source, query, explicit: true);
      lyrics = found?.lyrics;
      networkError = (found?.networkError ?? false) || (found?.failed ?? false);
    }
    if (lyrics == null || lyrics.lines.isEmpty) {
      return SourceLyricsLookup(null, networkError: networkError);
    }
    return SourceLyricsLookup(
      _richLyricsEnabled() ? lyrics : _stripRichFields(lyrics),
    );
  }

  /// 解析最终歌词。若传入 [onPreliminary]，在开启「优先富同步歌词」且先拿到逐行歌词
  /// 后继续查富源前，会先将快速逐行结果回调给调用方用于无延迟首帧渲染。
  ///
  /// [preferred] 为用户给这首歌选定的来源：先只查它，有歌词就直接采用（不再向其他来源升级）；
  /// 它没有歌词时按优先级自动选，因网络错误落空时结果不缓存，下次仍先试选定的来源。
  /// 选定来源超过 [pinnedSourceGrace] 还没返回时，同时开始自动解析，
  /// 自动结果（或其逐行首帧）先经 [onPreliminary] 交出去，免得长时间只显示加载中。
  Future<ResolvedLyrics> resolve(
    LyricsQuery query, {
    void Function(SpotifyLyrics preliminary)? onPreliminary,
    LyricsSource? preferred,
  }) async {
    ResolvedLyrics? resolved;
    var pinnedFailed = false;
    Future<ResolvedLyrics>? auto;
    if (preferred != null) {
      final pinnedFuture = lookupSource(query, preferred);
      if (onPreliminary != null && !await _settlesWithin(pinnedFuture)) {
        // 选定来源已采用后，自动解析的结果不再当首帧交出（它会在后台跑完后被丢弃）
        var pinnedWon = false;
        var emitted = false;
        void emit(SpotifyLyrics lyrics) {
          if (pinnedWon || emitted) return;
          emitted = true;
          onPreliminary(lyrics);
        }

        final started = _resolveOriginal(query, onPreliminary: emit);
        auto = started;
        unawaited(
          started.then((r) {
            if (r.lyrics.lines.isNotEmpty) emit(r.lyrics);
          }, onError: (_) {}),
        );
        final pinned = await pinnedFuture;
        final lyrics = pinned.lyrics;
        if (lyrics != null) {
          pinnedWon = true;
          resolved = ResolvedLyrics(lyrics);
        } else {
          pinnedFailed = pinned.networkError;
        }
      } else {
        final pinned = await pinnedFuture;
        final lyrics = pinned.lyrics;
        if (lyrics != null) {
          resolved = ResolvedLyrics(lyrics);
        } else {
          pinnedFailed = pinned.networkError;
        }
      }
    }
    resolved ??=
        await (auto ?? _resolveOriginal(query, onPreliminary: onPreliminary));
    if (pinnedFailed && resolved.cacheable) {
      resolved = ResolvedLyrics(resolved.lyrics, cacheable: false);
    }
    final translated = await _attachTranslation(query, resolved);
    if (translated != null) resolved = translated;
    final withPronunciation = await _attachPronunciation(query, resolved);
    return withPronunciation ?? resolved;
  }

  /// [future] 是否在 [pinnedSourceGrace] 内完成（不论成败）。用可取消的 Timer，
  /// 提前完成时不留下挂起的计时器。
  Future<bool> _settlesWithin(Future<Object?> future) {
    if (pinnedSourceGrace <= Duration.zero) return Future.value(false);
    final settled = Completer<bool>();
    final timer = Timer(pinnedSourceGrace, () {
      if (!settled.isCompleted) settled.complete(false);
    });
    future.then<void>((_) {}, onError: (_) {}).whenComplete(() {
      timer.cancel();
      if (!settled.isCompleted) settled.complete(true);
    });
    return settled.future;
  }

  /// 删除各路本地缓存（「重新获取歌词」），并作废来源内的进行中缓存写入。
  Future<void> forget(LyricsQuery query) async {
    await amllTtml?.forget(query);
    await fallback?.forget(query);
    for (final source in translationSources) {
      await source.forget(query);
    }
  }

  Future<ResolvedLyrics> _resolveOriginal(
    LyricsQuery query, {
    void Function(SpotifyLyrics preliminary)? onPreliminary,
  }) async {
    SpotifyLyrics? official;
    Object? error;
    StackTrace? stack;
    var officialLoaded = false;
    var cacheable = true;

    /// Spotify 官方歌词请求失败（网络 / 鉴权 / 5xx）。此时由排在后面的来源补上的结果
    /// 不能落盘：否则闲置 TTL 随每次播放续期，官方歌词就再也不会被重新请求。
    var officialFailed = false;

    Future<void> loadOfficial() async {
      officialLoaded = true;
      try {
        official = await _official(query.trackId);
      } catch (e, s) {
        error = e;
        stack = s;
        officialFailed = true;
        cacheable = false;
      }
    }

    final order = _sourceOrder();
    final richEnabled = _richLyricsEnabled();
    final wantRich = richEnabled && _preferRichLyrics() && _fallbackEnabled();
    SpotifyLyrics? bestLineFallback;
    var preliminaryEmitted = false;

    bool hasRemainingRichSource(int afterIndex) {
      if (!wantRich) return false;
      for (var j = afterIndex + 1; j < order.length; j++) {
        switch (order[j]) {
          case LyricsSource.amllTtml:
            if (amllTtml != null) return true;
          case LyricsSource.qqMusic:
            if (qqTranslation is OriginalLyricsSource) return true;
          case LyricsSource.netease:
            if (translation is OriginalLyricsSource) return true;
          case LyricsSource.lrclib:
            if (fallback != null) return true;
          case LyricsSource.spotify:
            break;
        }
      }
      return false;
    }

    void emitPreliminary(SpotifyLyrics lyrics) {
      if (preliminaryEmitted) return;
      preliminaryEmitted = true;
      onPreliminary?.call(lyrics);
    }

    // 求逐字时并发查询：排最前的富源与 Spotify 同时发出，AMLL 与其后一个富源同时发出
    // （AMLL 走海外 CDN，最慢）；结果仍严格按优先级逐个采用，排前面的来源未返回前不会越级。
    final pending = <int, Future<_SourceResult?>>{};
    Future<_SourceResult?> lookup(int index) =>
        pending.putIfAbsent(index, () => _lookupSource(order[index], query));
    void prefetchNextRich(int afterIndex) {
      for (var j = afterIndex + 1; j < order.length; j++) {
        if (order[j] == LyricsSource.spotify) continue;
        lookup(j);
        if (order[j] != LyricsSource.amllTtml) return;
      }
    }

    if (wantRich) prefetchNextRich(-1);

    for (var i = 0; i < order.length; i++) {
      final id = order[i];
      if (id == LyricsSource.spotify) {
        // 已有逐行保底时不再为求富同步而回头请求 Spotify（Spotify 仅提供逐行歌词）
        if (bestLineFallback != null) continue;
        await loadOfficial();
        final lyrics = official;
        if (lyrics != null && lyrics.isSynced) {
          if (!richEnabled) {
            return ResolvedLyrics(_stripRichFields(lyrics));
          }
          if (lyrics.isSyllableSynced) return ResolvedLyrics(lyrics);
          if (!hasRemainingRichSource(i)) {
            return ResolvedLyrics(
              lyrics,
              cacheable: wantRich ? cacheable : true,
            );
          }
          bestLineFallback = lyrics;
          emitPreliminary(lyrics);
        }
        continue;
      }
      if (wantRich && id == LyricsSource.amllTtml) prefetchNextRich(i);
      final found = await lookup(i);
      if (found == null) continue;
      if (found.failed) {
        cacheable = false;
        continue;
      }
      var lyrics = found.lyrics;
      // QQ 音乐 / 网易云的逐字时间轴常比实际演唱晚 100–200ms；排在它们前面的 AMLL 若按
      // 同一首歌的平台 ID 收录了精校逐字，就用 AMLL（Spotify ID 常是单曲 / 专辑的另一个版本）。
      var retryAmll = false;
      final platformId = found.platformId;
      if (richEnabled &&
          platformId != null &&
          lyrics != null &&
          lyrics.isSynced &&
          _amllRanksBefore(order, i)) {
        final byId = await _amllByPlatformId(query, platformId);
        final amll = byId.lyrics;
        if (amll != null &&
            amll.isSynced &&
            (amll.isSyllableSynced || !lyrics.isSyllableSynced)) {
          lyrics = amll;
        } else {
          retryAmll = byId.networkError;
        }
      }
      if (lyrics != null && lyrics.isSynced) {
        if (!richEnabled) {
          return ResolvedLyrics(
            _stripRichFields(lyrics),
            cacheable: !officialFailed,
          );
        }
        if (lyrics.isSyllableSynced) {
          // Spotify 少数曲目自带逐字，排在前面时本应优先采用，失败时同样不落盘
          return ResolvedLyrics(
            lyrics,
            cacheable: !retryAmll && !officialFailed,
          );
        }
        if (retryAmll) cacheable = false;
        bestLineFallback ??= lyrics;
        if (!hasRemainingRichSource(i)) {
          return ResolvedLyrics(
            bestLineFallback,
            cacheable: (wantRich ? cacheable : true) && !officialFailed,
          );
        }
        emitPreliminary(bestLineFallback);
      } else if (found.networkError) {
        cacheable = false;
      }
    }

    if (bestLineFallback != null) {
      return ResolvedLyrics(
        richEnabled ? bestLineFallback : _stripRichFields(bestLineFallback),
        cacheable: cacheable,
      );
    }

    // 顺序里缺了 Spotify（不应出现）也要给出官方结果或错误
    if (!officialLoaded) await loadOfficial();
    if (error != null) Error.throwWithStackTrace(error!, stack!);
    final result = official ?? const SpotifyLyrics(lines: []);
    return ResolvedLyrics(
      richEnabled ? result : _stripRichFields(result),
      cacheable: cacheable,
    );
  }

  bool _amllRanksBefore(List<LyricsSource> order, int index) {
    final amll = order.indexOf(LyricsSource.amllTtml);
    return amllTtml != null && amll >= 0 && amll < index;
  }

  Future<SourceLyricsLookup> _amllByPlatformId(
    LyricsQuery query,
    PlatformTrackId platformId,
  ) async {
    final amll = amllTtml;
    if (amll == null || !_fallbackEnabled()) {
      return const SourceLyricsLookup(null);
    }
    try {
      return await amll.findByPlatformId(query, platformId);
    } catch (_) {
      return const SourceLyricsLookup(null, networkError: true);
    }
  }

  /// 查询单个非 Spotify 来源的原文；来源未配置或被设置关闭时返回 null，抛错记为 [_SourceResult.failed]。
  /// 开关在发起查询时读取；[explicit]（用户手动选来源）时不受「补全歌词」开关限制。
  Future<_SourceResult?> _lookupSource(
    LyricsSource id,
    LyricsQuery query, {
    bool explicit = false,
  }) async {
    if (!explicit && !_fallbackEnabled()) return null;
    try {
      switch (id) {
        case LyricsSource.amllTtml:
          final amll = amllTtml;
          if (!_richLyricsEnabled() || amll == null) return null;
          final found = await amll.findLyrics(query);
          return _SourceResult(found.lyrics, networkError: found.networkError);
        case LyricsSource.lrclib:
          final fallback = this.fallback;
          if (fallback == null) return null;
          final found = await fallback.find(query);
          return _SourceResult(found.lyrics, networkError: found.networkError);
        case LyricsSource.qqMusic || LyricsSource.netease:
          // QQ 音乐 / 网易云也自带逐字与逐行原文、译文与发音，同样受「补全歌词」控制
          final source = id == LyricsSource.qqMusic
              ? qqTranslation
              : translation;
          if (source is! OriginalLyricsSource) return null;
          final found = await (source as OriginalLyricsSource).findLyrics(
            query,
          );
          return _SourceResult(
            found.lyrics,
            networkError: found.networkError,
            platformId: found.platformId,
          );
        case LyricsSource.spotify:
          return null;
      }
    } catch (_) {
      return const _SourceResult(null, failed: true);
    }
  }

  /// 经典模式下剥离富歌词字段（逐字时间轴、伴唱、对唱声部、发音与词曲署名），
  /// 将 `SYLLABLE_SYNCED` 降级为干净的 `LINE_SYNCED` 供经典视图与缓存使用。
  static SpotifyLyrics _stripRichFields(SpotifyLyrics lyrics) {
    final nextSyncType = lyrics.syncType == 'SYLLABLE_SYNCED'
        ? 'LINE_SYNCED'
        : lyrics.syncType;
    final needsStrip =
        nextSyncType != lyrics.syncType ||
        lyrics.songwriters.isNotEmpty ||
        lyrics.lines.any(
          (l) =>
              l.endTimeMs != null ||
              l.wordTimings.isNotEmpty ||
              l.backgroundWords.isNotEmpty ||
              l.backgroundText.isNotEmpty ||
              l.backgroundTranslation.isNotEmpty ||
              l.backgroundPronunciation.isNotEmpty ||
              l.pronunciation.isNotEmpty ||
              l.agentId != null ||
              l.alignment != LyricAlignment.full,
        );
    if (!needsStrip) return lyrics;
    return SpotifyLyrics(
      syncType: nextSyncType,
      language: lyrics.language,
      provider: lyrics.provider,
      translationProvider: lyrics.translationProvider,
      alternatives: lyrics.alternatives,
      songwriters: const [],
      lines: [
        for (final l in lyrics.lines)
          LyricLine(
            startTimeMs: l.startTimeMs,
            words: l.words,
            translation: l.translation,
            syllables: l.syllables,
          ),
      ],
    );
  }

  /// 预取中文译文；完整内嵌译文保持原样，部分译文只由不丢行的更完整来源替换。
  /// 开关在这一刻读取，解析途中切换以切换后的为准。
  Future<ResolvedLyrics?> _attachTranslation(
    LyricsQuery query,
    ResolvedLyrics resolved,
  ) async {
    if (translationSources.isEmpty || !_translationEnabled()) return null;
    final lyrics = resolved.lyrics;
    final lines = lyrics.lines;
    if (!lyrics.isSynced || lines.isEmpty) return null;
    // Preload only adds Chinese translations to foreign originals. Preserve
    // the existing skip before reaching LRCLIB, not merely inside QQ/NetEase.
    if (LyricsLanguage.of(
      'und',
      lines.map((line) => line.words).join('\n'),
    ).startsWith('zh'))
      return null;
    final inline = LyricsTranslation(
      lines.map((line) => line.translation).toList(),
      lyrics.translationProvider ?? lyrics.provider,
    );
    if (inline.isCompleteFor(lyrics)) return null;
    // Preloading has no target locale: do not replace a complete supplied
    // translation in any language just to fetch another Chinese version.
    for (final alternative in lyrics.alternatives) {
      if (LyricsTranslationController.official(
            lyrics,
            alternative.language,
          )?.isCompleteFor(lyrics) ??
          false) {
        return null;
      }
    }
    final existing =
        LyricsTranslationController.official(lyrics, 'zh-Hans') ??
        LyricsTranslationController.official(lyrics, 'zh-Hant');
    // Preserve partial embedded translations in another language as before;
    // an explicit target-language request may independently query sources.
    if (existing == null &&
        inline.lines.any((line) => line.trim().isNotEmpty)) {
      return null;
    }
    final target = existing == null
        ? 'zh-Hans'
        : LyricsLanguage.of('und', existing.lines.join('\n'));
    final found = await _findTranslation(query, lyrics, target);
    final selected = found.translation;
    final cacheable = resolved.cacheable && !found.networkError;
    if (selected == null || !selected.improvesCoverageOf(existing, lyrics)) {
      return cacheable == resolved.cacheable
          ? null
          : ResolvedLyrics(lyrics, cacheable: cacheable);
    }
    // 按下标对齐（译文源保证与 lines 等长）：同一时间戳的两句原文各拿各的译文，
    // 完整保留行终点、逐词时间轴、伴唱、发音、声部与词曲作者署名。
    return ResolvedLyrics(
      SpotifyLyrics(
        syncType: lyrics.syncType,
        language: lyrics.language,
        provider: lyrics.provider,
        translationProvider: selected.provider,
        alternatives: lyrics.alternatives,
        songwriters: lyrics.songwriters,
        lines: [
          for (final (i, l) in lines.indexed)
            l.copyWith(translation: selected.lines[i]),
        ],
      ),
      cacheable: cacheable,
    );
  }

  static bool _hasPronunciation(SpotifyLyrics lyrics) => lyrics.lines.any(
    (l) =>
        l.pronunciation.trim().isNotEmpty ||
        l.wordTimings.any((w) => w.pronunciation.trim().isNotEmpty),
  );

  static SpotifyLyrics _copyWithPronunciation(
    SpotifyLyrics lyrics,
    List<String> pronunciations,
  ) => SpotifyLyrics(
    syncType: lyrics.syncType,
    language: lyrics.language,
    provider: lyrics.provider,
    translationProvider: lyrics.translationProvider,
    alternatives: lyrics.alternatives,
    songwriters: lyrics.songwriters,
    lines: [
      for (final (i, l) in lyrics.lines.indexed)
        l.copyWith(pronunciation: pronunciations[i]),
    ],
  );

  /// 附挂外部行级发音 / 罗马音（当原文尚未包含发音时）。
  ///
  /// 1. 先检查内存中刚命中的 QQ/网易云会话包体（零 I/O、零网络请求），即使该包体不含译文也能免费复用其罗马音；
  /// 2. 若开启了 [pronunciationEnabled]，再按来源优先级主动查询 [PronunciationSource]。
  Future<ResolvedLyrics?> _attachPronunciation(
    LyricsQuery query,
    ResolvedLyrics resolved,
  ) async {
    if (!_richLyricsEnabled()) return null;
    final lyrics = resolved.lyrics;
    final lines = lyrics.lines;
    if (!lyrics.isSynced || lines.isEmpty || _hasPronunciation(lyrics)) {
      return null;
    }

    for (final id in _sourceOrder()) {
      final source = switch (id) {
        LyricsSource.qqMusic => qqTranslation,
        LyricsSource.netease => translation,
        _ => null,
      };
      if (source is! PronunciationSource) continue;
      final cached = (source as PronunciationSource).cachedPronunciation(
        query,
        lines,
      );
      if (cached != null &&
          cached.length == lines.length &&
          cached.any((p) => p.trim().isNotEmpty)) {
        return ResolvedLyrics(
          _copyWithPronunciation(lyrics, cached),
          cacheable: resolved.cacheable,
        );
      }
    }

    if (!_pronunciationEnabled()) return null;
    var cacheable = resolved.cacheable;
    for (final id in _sourceOrder()) {
      final source = switch (id) {
        LyricsSource.qqMusic => qqTranslation,
        LyricsSource.netease => translation,
        _ => null,
      };
      if (source is! PronunciationSource) continue;
      try {
        final found = await (source as PronunciationSource).findPronunciation(
          query,
          lines,
        );
        if (found.networkError) cacheable = false;
        final pronLines = found.lines;
        if (pronLines != null &&
            pronLines.length == lines.length &&
            pronLines.any((p) => p.trim().isNotEmpty)) {
          return ResolvedLyrics(
            _copyWithPronunciation(lyrics, pronLines),
            cacheable: cacheable,
          );
        }
      } catch (_) {
        cacheable = false;
      }
    }

    return cacheable == resolved.cacheable
        ? null
        : ResolvedLyrics(lyrics, cacheable: cacheable);
  }
}

class _SourceResult {
  final SpotifyLyrics? lyrics;
  final bool networkError;
  final bool failed;
  final PlatformTrackId? platformId;

  const _SourceResult(
    this.lyrics, {
    this.networkError = false,
    this.failed = false,
    this.platformId,
  });
}
