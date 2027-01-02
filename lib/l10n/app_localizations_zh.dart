// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String playbackRetryWaiting(int attempt, int total, int seconds) {
    return '网络连接失败，$seconds 秒后第 $attempt/$total 次重试';
  }

  @override
  String playbackRetryRunning(int attempt, int total) {
    return '正在重新连接，第 $attempt/$total 次重试';
  }

  @override
  String playbackRetryThrottled(int attempt, int total, int seconds) {
    return 'Spotify 暂时限流，$seconds 秒后第 $attempt/$total 次自动重试';
  }

  @override
  String get appTitle => 'Flutify';

  @override
  String get shellBack => '返回';

  @override
  String get shellForward => '前进';

  @override
  String get shellHome => '主页';

  @override
  String get shellSearchShortcut => 'Ctrl K';

  @override
  String get shellAccountMenu => '帐号';

  @override
  String get shellCollapseLibrary => '折叠音乐库';

  @override
  String get shellExpandLibrary => '展开音乐库';

  @override
  String get shellPlaybackStatus => '播放状态';

  @override
  String get shellHidePanel => '隐藏';

  @override
  String get shellAboutArtist => '关于艺人';

  @override
  String shellMonthlyFollowers(String count) {
    return '$count 位粉丝';
  }

  @override
  String get shellSignInTitle => '登录后查看你的音乐库';

  @override
  String get shellSignInMessage => '收藏的歌单、专辑和艺人会显示在这里。';

  @override
  String get shellSignIn => '登录';

  @override
  String get windowMinimize => '最小化';

  @override
  String get windowMaximize => '最大化';

  @override
  String get windowRestore => '向下还原';

  @override
  String get windowClose => '关闭';

  @override
  String get menuPlayback => '播放';

  @override
  String get menuNavigate => '浏览';

  @override
  String get menuEdit => '编辑';

  @override
  String get menuUndo => '撤消';

  @override
  String get menuRedo => '重做';

  @override
  String get menuCut => '剪切';

  @override
  String get menuCopy => '复制';

  @override
  String get menuPaste => '粘贴';

  @override
  String get menuSelectAll => '选择全部';

  @override
  String get menuWindow => '窗口';

  @override
  String get menuSettings => '设置…';

  @override
  String get commonCancel => '取消';

  @override
  String get commonCreate => '创建';

  @override
  String get commonDone => '完成';

  @override
  String get commonClose => '关闭';

  @override
  String get commonClear => '清除';

  @override
  String get commonRemove => '删除';

  @override
  String get commonRetry => '重试';

  @override
  String get commonLoadMore => '加载更多';

  @override
  String get commonMoreOptions => '更多选项';

  @override
  String get commonShowAll => '显示全部';

  @override
  String get commonSeeMore => '查看更多';

  @override
  String get commonShowLess => '收起';

  @override
  String get commonSettings => '设置';

  @override
  String get commonShare => '分享';

  @override
  String subtitleJoin(String first, String second) {
    return '$first · $second';
  }

  @override
  String get navHome => '主页';

  @override
  String get navSearch => '搜索';

  @override
  String get navLibrary => '音乐库';

  @override
  String get typeTrack => '歌曲';

  @override
  String get typeArtist => '艺人';

  @override
  String get typePlaylist => '歌单';

  @override
  String get typePodcast => '播客';

  @override
  String podcastEpisodeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 集',
    );
    return '$_temp0';
  }

  @override
  String get podcastPlayed => '已播放';

  @override
  String podcastResumeFrom(String position) {
    return '播至 $position';
  }

  @override
  String get podcastEmpty => '这个节目暂时没有单集';

  @override
  String get podcastLoadFailed => '节目加载失败，请检查网络后重试';

  @override
  String get typeAlbum => '专辑';

  @override
  String get typeSingle => '单曲';

  @override
  String get typeCompilation => '精选辑';

  @override
  String get filterAll => '全部';

  @override
  String get filterMusic => '音乐';

  @override
  String get filterPodcasts => '播客';

  @override
  String get filterSongs => '歌曲';

  @override
  String get filterArtists => '艺人';

  @override
  String get filterPlaylists => '歌单';

  @override
  String get filterAlbums => '专辑';

  @override
  String songCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 首歌曲',
    );
    return '$_temp0';
  }

  @override
  String songCountLoaded(int count) {
    return '已加载 $count 首';
  }

  @override
  String followerCount(String count) {
    return '$count 位粉丝';
  }

  @override
  String durationHoursMinutes(int hours, int minutes) {
    return '$hours 小时 $minutes 分钟';
  }

  @override
  String durationMinutesSeconds(int minutes, int seconds) {
    return '$minutes 分 $seconds 秒';
  }

  @override
  String countAndDuration(String count, String duration) {
    return '$count，$duration';
  }

  @override
  String get greetingMorning => '早晨';

  @override
  String get greetingAfternoon => '下午好';

  @override
  String get greetingEvening => '晚上好';

  @override
  String get likedSongs => '已点赞的歌曲';

  @override
  String get likedSongsDescription => '你喜欢的所有歌曲都在这里。';

  @override
  String get playlistPlayingCachedCopy => '歌单没能刷新，先按本机缓存播放';

  @override
  String get likeAdd => '添加到已点赞的歌曲';

  @override
  String get likeRemove => '从已点赞的歌曲中删除';

  @override
  String get libraryAdd => '收藏至音乐库';

  @override
  String get libraryRemove => '从音乐库中删除';

  @override
  String get homeLoadFailedTitle => '无法加载推荐内容';

  @override
  String get homeLoadFailedMessage => '请稍后重试。';

  @override
  String get homeUpdateRequired => '推荐接口已更新，请更新 Flutify 后重试。';

  @override
  String get desktopGrantFallback => 'Desktop 授权已失效，已切换至 Web API。可在播放设置中重新授权。';

  @override
  String get desktopPlaybackActive => 'Desktop API 已启用';

  @override
  String get desktopPlaybackDisabled => 'Desktop API 播放已关闭';

  @override
  String get desktopPlaybackSignedOut => '请先登录 Spotify';

  @override
  String get desktopPlaybackFallback => '授权已失效，当前使用 Web API';

  @override
  String get desktopPlaybackWeb => '尚未授权，当前使用 Web API';

  @override
  String get desktopPlaybackNeedsGrant => '播放尚未授权，请扫码授权';

  @override
  String get desktopPlaybackAuthorizing => '正在授权 Desktop API…';

  @override
  String get desktopPlaybackReauthorizing => '正在重新授权 Desktop API…';

  @override
  String get desktopPlaybackRefreshing => '正在刷新 Desktop API 令牌…';

  @override
  String get authSessionExpiredTitle => '登录已过期';

  @override
  String get authSessionExpiredMessage => '当前登录已失效，请重新登录 Spotify。';

  @override
  String get authSignInAgain => '重新登录';

  @override
  String get homeEmptyTitle => '这里暂时没有内容';

  @override
  String get homeEmptyMessage => '换个筛选标签看看，或稍后再来。';

  @override
  String get homeClearFilter => '清除筛选条件';

  @override
  String get homePodcastUnsupported => '暂不支持播客，敬请期待';

  @override
  String get homeTypePodcast => '播客';

  @override
  String get homeTypeEpisode => '单集';

  @override
  String get searchHint => '你想听什么？';

  @override
  String get searchRecent => '最近的搜索记录';

  @override
  String get searchClearAll => '全部清除';

  @override
  String get searchBrowseAll => '浏览全部';

  @override
  String get watchFeedDiscoverTitle => '发现新内容';

  @override
  String get watchFeedBadge => '发现流';

  @override
  String get watchFeedPaused => '已暂停，轻点继续播放';

  @override
  String get watchFeedMute => '静音';

  @override
  String get watchFeedUnmute => '取消静音';

  @override
  String watchFeedMonthlyListeners(String count) {
    return '$count 位月度听众';
  }

  @override
  String watchFeedEntityTooltip(String name) {
    return '用短视频探索「$name」';
  }

  @override
  String get searchCategoriesFailedTitle => '无法加载分类';

  @override
  String get searchCategoriesFailedMessage => '请检查网络连接后重试。';

  @override
  String get searchFailedTitle => '无法加载搜索结果';

  @override
  String get searchFailedMessage => '请检查网络连接后重试，已加载的结果会保留。';

  @override
  String searchNoResultsTitle(String query) {
    return '未找到与“$query”相关的结果';
  }

  @override
  String get searchNoResultsMessage => '请检查拼写，或换个关键词试试。';

  @override
  String get searchFilterEmptyTitle => '该分类下暂无结果';

  @override
  String get searchFilterEmptyMessage => '换个筛选条件，查看更多结果。';

  @override
  String searchCategoryMix(String name) {
    return '$name 精选';
  }

  @override
  String searchCategoryMixDescription(String name) {
    return '精选 $name 好歌，新鲜好听。';
  }

  @override
  String get librarySearchHint => '在音乐库中搜索';

  @override
  String get libraryCloseSearch => '关闭搜索';

  @override
  String get libraryCreatePlaylist => '创建歌单';

  @override
  String get libraryClearFilter => '清除筛选条件';

  @override
  String get librarySortRecent => '最近添加的内容';

  @override
  String get librarySortAlphabetical => '按字母顺序';

  @override
  String get libraryListView => '列表视图';

  @override
  String get libraryGridView => '网格视图';

  @override
  String get downloadedSongs => '已下载的歌曲';

  @override
  String get downloadsEmpty => '从歌曲的更多菜单选择「下载歌曲和歌词」，保存的音频会显示在这里。';

  @override
  String get downloadsOnlyNote => '仅限在 Flutify 中下载的歌曲，不能添加或播放其他音频文件。';

  @override
  String get downloadsOnlyShort => '仅限 Flutify 下载';

  @override
  String get downloadSearch => '搜索歌曲或艺人';

  @override
  String get songDownloading => '下载中';

  @override
  String get songDownloaded => '已下载';

  @override
  String get downloadOrderFailed => '无法保存歌曲顺序，请重试。';

  @override
  String get downloadRemove => '移除下载';

  @override
  String get downloadRemoveMessage => '将从设备删除以下音频文件。歌词文件和音乐库收藏会保留。';

  @override
  String get downloadRemoveFailed => '无法移除下载，请检查文件是否正在使用。';

  @override
  String get libraryEmptyTitle => '这里还没有内容';

  @override
  String get libraryEmptyMessage => '收藏的歌单、艺人和专辑会显示在这里。';

  @override
  String libraryNewPlaylistName(int number) {
    return '我的歌单 #$number';
  }

  @override
  String get playlistDelete => '删除歌单';

  @override
  String get playlistLikedEmpty => '你点赞的歌曲会显示在这里。\n点按爱心图标即可收藏歌曲。';

  @override
  String get playlistOwnEmpty => '来为你的歌单找些歌曲吧。\n在任意歌曲的菜单中选择“添加到歌单”。';

  @override
  String get playlistEmpty => '这个歌单还没有歌曲。';

  @override
  String get albumNoTracks => '这张专辑暂无可播放的曲目。';

  @override
  String albumMoreBy(String name) {
    return '$name 的更多作品';
  }

  @override
  String get artistPopular => '热门歌曲';

  @override
  String get artistNoPopular => '暂无热门歌曲。';

  @override
  String get artistNoAlbums => '暂无可显示的专辑。';

  @override
  String get artistNoSongs => '暂无可显示的歌曲。';

  @override
  String get artistDiscography => '唱片目录';

  @override
  String get artistFollow => '关注';

  @override
  String get artistFollowing => '关注中';

  @override
  String get artistLatestRelease => '最新发布';

  @override
  String get artistAlbums => '专辑';

  @override
  String get artistSingles => '单曲和 EP';

  @override
  String get artistRelated => '粉丝也喜欢';

  @override
  String get artistAbout => '关于';

  @override
  String get artistGoToRadio => '转至艺人电台';

  @override
  String artistFeaturing(String name) {
    return '演出者：$name';
  }

  @override
  String get artistDiscoveredOn => '含有此艺人的歌单';

  @override
  String get artistRadioUnavailable => '这位艺人暂时没有艺人电台';

  @override
  String get artistRadioFailed => '无法开始艺人电台，请稍后重试';

  @override
  String artistMonthlyListeners(String count) {
    return '$count 位月听众';
  }

  @override
  String get playingFromPlaylist => '正在播放歌单';

  @override
  String get playingFromAlbum => '正在播放专辑';

  @override
  String get playingFromArtist => '正在播放艺人';

  @override
  String get playingFromSearch => '正在播放搜索结果';

  @override
  String get playingFromLibrary => '正在播放音乐库';

  @override
  String get playingSong => '正在播放歌曲';

  @override
  String get playingFromPodcast => '正在播放播客';

  @override
  String get playingFromRadio => '正在播放电台';

  @override
  String get playingFromQueue => '正在播放队列';

  @override
  String get playingFromFeed => '正在播放发现流';

  @override
  String get playingAutoplay => '为你推荐';

  @override
  String get nowPlaying => '当前播放';

  @override
  String get openNowPlaying => '打开正在播放';

  @override
  String get playerNothingPlayingTitle => '当前没有播放内容';

  @override
  String get playerNothingPlayingMessage => '选择一首歌曲、专辑或歌单，开始收听吧。';

  @override
  String get playerIdleHint => '暂无播放 — 挑点音乐来听吧';

  @override
  String get playerThisDevice => '正在本设备上收听';

  @override
  String get playerShuffleOn => '开启随机播放';

  @override
  String get playerShuffleOff => '关闭随机播放';

  @override
  String get playerRepeatOn => '开启循环播放';

  @override
  String get playerRepeatOneOn => '开启单曲循环';

  @override
  String get playerRepeatOff => '关闭循环播放';

  @override
  String get playerNext => '下一首';

  @override
  String get playerPrevious => '上一首';

  @override
  String get playerMute => '静音';

  @override
  String get playerUnmute => '取消静音';

  @override
  String get playerLyricsFullscreen => '全屏歌词';

  @override
  String get playerSwipeHint => '左右滑动封面切换歌曲';

  @override
  String get playbackErrorSignIn => '登录后才能播放';

  @override
  String get playbackErrorWebSignIn => '全曲播放需要先完成 Web 登录';

  @override
  String get webLoginAction => 'Web 登录';

  @override
  String get webLoginSuccess => 'Web 登录成功，全曲播放已就绪';

  @override
  String playbackErrorUnavailable(String track) {
    return '「$track」暂时无法播放';
  }

  @override
  String playbackErrorSkipped(String track) {
    return '「$track」暂时无法播放，已跳过';
  }

  @override
  String playbackErrorNetwork(String track) {
    return '「$track」加载失败，请检查网络';
  }

  @override
  String playbackErrorThrottled(String track) {
    return 'Spotify 暂时限流，「$track」没能播放，请过几分钟再试';
  }

  @override
  String playbackErrorLicenseRefused(String track) {
    return 'Spotify 拒绝了「$track」的播放许可，换网络或重新登录后再试';
  }

  @override
  String playbackErrorWebViewOutdated(String version) {
    return '歌曲放不出来，很可能是 WebView2 太旧（$version）。更新后重启 Flutify 再试';
  }

  @override
  String get playbackErrorWebViewUpdate => '更新 WebView2';

  @override
  String get playbackErrorRegionBlocked => '当前网络出口在中国大陆，Spotify 无法播放。请切换节点后重试';

  @override
  String get regionCheckSectionTitle => '网络地区检测';

  @override
  String get regionCheckSectionSubtitle => '登录与播放前先确认网络出口，检测到中国大陆就停下列表';

  @override
  String get regionCheckEnabled => '启用地区检测';

  @override
  String get regionCheckEnabledHint => '关闭后不再发起任何检测，也不拦截登录与播放';

  @override
  String get regionCheckOnNetworkChange => '网络变动时自动复查';

  @override
  String get regionCheckOnNetworkChangeHint =>
      '切换 Wi-Fi / 代理后重新检测；关闭则只在起播时沿用上次结果';

  @override
  String get regionCheckSkipThisRun => '本次打开跳过检测';

  @override
  String get regionCheckSkipThisRunHint => '只在本次运行生效，下次启动恢复检测';

  @override
  String get playbackErrorRegionSkipAction => '跳过本次';

  @override
  String playbackErrorWidevine(String track) {
    return '「$track」无法解密播放：此设备缺少 Widevine 组件';
  }

  @override
  String playbackErrorFairPlay(String track) {
    return '「$track」无法解密播放：此设备无法创建 FairPlay 会话';
  }

  @override
  String playbackErrorAutoPaused(int count) {
    return '连续 $count 首无法播放，已暂停';
  }

  @override
  String get detailSignInRequired => '登录后即可查看这里的内容';

  @override
  String get detailLoadFailed => '暂时无法加载，请检查网络后重试';

  @override
  String get queueTitle => '队列';

  @override
  String get queueNextInQueue => '队列中的下一首歌';

  @override
  String get queueClear => '清空队列';

  @override
  String get queueNextUp => '接下来播放';

  @override
  String queueNextFrom(String name) {
    return '接下来播放：$name';
  }

  @override
  String get queueEmpty => '队列中暂无待播歌曲';

  @override
  String get lyricsTitle => '歌词';

  @override
  String get lyricsNotPlaying => '未在播放';

  @override
  String get lyricsNothingPlayingMessage => '播放一首歌曲，即可在这里查看歌词。';

  @override
  String get lyricsUnavailableTitle => '暂无歌词';

  @override
  String get lyricsUnavailableMessage => '这首歌还没有歌词。\n尽情享受音乐吧！';

  @override
  String get lyricsUnsynced => '这些歌词尚未与歌曲同步。';

  @override
  String get lyricsFromLrclib => '歌词来自 LRCLIB';

  @override
  String get lyricsFromQqMusic => '歌词来自 QQ 音乐';

  @override
  String get lyricsFromNetease => '歌词来自网易云音乐';

  @override
  String get lyricsFromAmllTtml => '歌词来自 AMLL TTML';

  @override
  String get lyricsFromSpotify => '歌词来自 Spotify';

  @override
  String get lyricsImmersive => '沉浸式歌词';

  @override
  String get lyricsExpand => '放大歌词';

  @override
  String get lyricsCollapse => '收起歌词';

  @override
  String get lyricsExitImmersive => '退出全屏歌词（Esc）';

  @override
  String get lyricsFillScreen => '铺满整个屏幕（F11）';

  @override
  String get lyricsFillWindow => '只铺满窗口（F11）';

  @override
  String get lyricsPinControls => '固定控制区（不自动收起）';

  @override
  String get lyricsUnpinControls => '取消固定控制区';

  @override
  String get deviceConnectTitle => '连接到设备';

  @override
  String get deviceConnectShort => '畅联';

  @override
  String get deviceConnectDescription =>
      '通过 Spotify Connect，可在电脑、手机或智能音箱上无缝播放。';

  @override
  String get deviceCurrent => '当前收听设备';

  @override
  String get deviceSpotifyConnect => 'Spotify 畅联功能';

  @override
  String get connectThisDevice => '此设备';

  @override
  String get connectTakeOver => '在此设备继续播放';

  @override
  String connectPlayingOn(String device) {
    return '正在 $device 上播放';
  }

  @override
  String get connectOtherDevices => '选择其他设备';

  @override
  String get connectNoDevices => '未发现其他设备';

  @override
  String get connectNoDevicesHint => '在手机、电脑或音箱上打开 Spotify，并登录同一帐号';

  @override
  String get connectUnavailable => '使用桌面版方式登录后，即可遥控其他设备上的 Spotify';

  @override
  String get connectConnecting => '正在连接 Spotify Connect…';

  @override
  String get connectOffline => '连接已断开，正在重试…';

  @override
  String get connectSameNetwork => '同一网络';

  @override
  String get connectCommandFailed => '操作未成功：免费帐号可能不支持远程执行此操作';

  @override
  String connectVolumeUnsupported(String device) {
    return '$device 不支持远程调节音量';
  }

  @override
  String get connectVolume => '设备音量';

  @override
  String get trackAddToPlaylist => '加入歌单';

  @override
  String get trackAddToQueue => '加入播放队列';

  @override
  String get trackGoToAlbum => '转至专辑';

  @override
  String get trackGoToRadio => '转至歌曲电台';

  @override
  String get trackViewCredits => '查看制作人';

  @override
  String get creditsTitle => '制作人员';

  @override
  String get creditsSources => '来源';

  @override
  String get creditsEmpty => '这首歌暂时没有制作人员信息';

  @override
  String get radioUnavailable => '这首歌暂时没有歌曲电台';

  @override
  String trackGoToArtist(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '转至艺人',
    );
    return '$_temp0';
  }

  @override
  String get trackNewPlaylist => '新建歌单';

  @override
  String get trackQuickAdd => '添加';

  @override
  String get trackQuickLike => '点赞';

  @override
  String get trackQuickLiked => '已点赞';

  @override
  String get toastLikeAdded => '已添加到已点赞的歌曲';

  @override
  String get toastLikeRemoved => '已从已点赞的歌曲中移除';

  @override
  String get toastAddedToQueue => '已加入播放队列';

  @override
  String get shareCopyLink => '复制链接';

  @override
  String get shareCopyUri => '复制 URI';

  @override
  String get shareOpenWeb => '网页打开';

  @override
  String get shareCopied => '已复制';

  @override
  String get shareEmbedTitle => '嵌入';

  @override
  String get shareEmbedSubtitle => '粘贴到网页 HTML 中，即可展示 Spotify 播放器';

  @override
  String get shareEmbedStandard => '标准';

  @override
  String get shareEmbedCompact => '紧凑';

  @override
  String get shareEmbedDark => '深色';

  @override
  String get shareEmbedCopy => '复制代码';

  @override
  String get shareEmbedUnavailable => '此设备的系统 WebView 暂不可用，仍可复制下方嵌入代码。';

  @override
  String get shareEmbedFailed => 'Spotify 嵌入播放器加载失败，请检查网络后重试。';

  @override
  String toastAddedTo(String name) {
    return '已添加到「$name」';
  }

  @override
  String toastAddToPlaylistFailed(String name) {
    return '添加到「$name」失败，请稍后重试';
  }

  @override
  String toastAlreadyIn(String name) {
    return '「$name」中已有这首歌';
  }

  @override
  String get createPlaylistTitle => '为歌单命名';

  @override
  String get createPlaylistHint => '歌单名称';

  @override
  String get createPlaylistDefaultName => '我的歌单';

  @override
  String get settingsAppearanceSection => '外观';

  @override
  String get settingsThemeMode => '主题';

  @override
  String get settingsThemeSystem => '跟随系统';

  @override
  String get settingsThemeLight => '浅色';

  @override
  String get settingsThemeDark => '深色';

  @override
  String get settingsPureBlack => '纯黑背景';

  @override
  String get settingsPureBlackSubtitle => '深色模式下使用纯黑底色，OLED 屏幕更省电';

  @override
  String get settingsAccentSection => '强调色';

  @override
  String get settingsAccentCustom => '自定义颜色';

  @override
  String get settingsDynamicAccent => '跟随封面取色';

  @override
  String get settingsDynamicAccentSubtitle => '强调色随正在播放的专辑封面变化';

  @override
  String get settingsGlassSection => '材质';

  @override
  String get settingsGlassPreview => '玻璃预览';

  @override
  String get settingsGlassBlur => '模糊强度';

  @override
  String get settingsGlassOpacity => '不透明度';

  @override
  String get settingsGlassMaterial => '材质';

  @override
  String get settingsGlassMaterialLiquid => 'MD3E';

  @override
  String get settingsGlassMaterialNative => '原生液态玻璃';

  @override
  String get settingsNativeGlassNote =>
      'iOS 26 及以上使用系统液态玻璃，旧版本使用系统磨砂效果。省电模式下关闭原生玻璃。';

  @override
  String get settingsImmersiveGlassNote =>
      '底栏、菜单、确认弹窗和提示由鸿蒙系统绘制，带沉浸光感材质，其余界面用上面选的材质。';

  @override
  String get settingsImmersiveGlassPowerSaving =>
      '省电模式已开启，沉浸光感暂停，底栏、菜单、确认弹窗和提示也用上面选的材质。';

  @override
  String get settingsImmersiveGlassUnsupported =>
      '当前系统或设备没有沉浸光感材质（需要 HarmonyOS 7.0 及以上），底栏、菜单、确认弹窗和提示也用上面选的材质。';

  @override
  String get settingsGlassMaterialHyper => '柔光玻璃（Beta）';

  @override
  String get settingsHyperGlassPreview => '柔光玻璃';

  @override
  String get settingsHyperBlurPreview => '模糊';

  @override
  String get settingsHyperGlassNote =>
      '柔光玻璃（Beta）：菜单、弹窗、底部弹层、提示、底栏和播放页都换成 HyperOS 材质。启动后会在后台编译着色器。';

  @override
  String get settingsTextShapeSection => '文字与形状';

  @override
  String get settingsUiScale => '界面大小';

  @override
  String get settingsUiScaleAuto => '自动调整界面大小';

  @override
  String get settingsUiScaleAutoSubtitle => '按屏幕大小和系统缩放来定，拖动上面的滑块会改成手动';

  @override
  String get settingsFontScale => '字号';

  @override
  String get settingsFontPreview => '夜空中最亮的星';

  @override
  String get settingsCornerStyle => '圆角';

  @override
  String get settingsCornerRounded => '圆润';

  @override
  String get settingsCornerStandard => '标准';

  @override
  String get settingsCornerSquare => '方正';

  @override
  String get settingsPlaybackSection => '播放';

  @override
  String get settingsAutoplay => '自动播放';

  @override
  String get settingsAutoplaySubtitle => '列表播完后自动播放相似的歌曲';

  @override
  String get settingsGestureSection => '滑动手势';

  @override
  String get settingsCategoryAccount => '帐号与连接';

  @override
  String get settingsCategoryPlayback => '播放与歌词';

  @override
  String get settingsCategoryAppearance => '外观与语言';

  @override
  String get settingsCategoryStorage => '存储与备份';

  @override
  String get settingsCategoryStartup => '启动与快捷键';

  @override
  String get settingsCategoryAbout => '应用信息';

  @override
  String get settingsSmartPrevious => '智能上一首';

  @override
  String get settingsSmartPreviousSubtitle =>
      '播放不到 3.5 秒时点「上一首」切到上一首，否则从头播放这首歌';

  @override
  String get settingsSwipePlayNext => '右滑下个播放';

  @override
  String get settingsSwipePlayNextSubtitle => '在歌单和专辑里向右滑动歌曲，把它排到下一首播放';

  @override
  String get settingsSwipeLibrary => '左滑加入音乐库';

  @override
  String get settingsSwipeLibrarySubtitle =>
      '在歌单和专辑里向左滑动歌曲，添加到或移出 Spotify 已点赞的歌曲';

  @override
  String get settingsLyricsKeepAwake => '歌词界面常亮';

  @override
  String get settingsLyricsKeepAwakeSubtitle =>
      '打开歌词时屏幕不会自动熄灭。OLED 屏幕长时间显示同一画面可能烧屏';

  @override
  String get settingsLyricsKeepAwakeWarningTitle => '开启歌词界面常亮？';

  @override
  String get settingsLyricsKeepAwakeWarningMessage =>
      '打开歌词期间屏幕会一直亮着、不会自动熄灭，耗电也会增加。\n\nOLED / AMOLED 屏幕长时间显示同一画面（如歌词背景、按钮）可能留下残影，也就是烧屏。不用时请关闭歌词界面或锁屏。';

  @override
  String get settingsLyricsKeepAwakeEnable => '仍然开启';

  @override
  String get settingsLyricsRhythm => '歌词背景随节奏律动';

  @override
  String get settingsLyricsRhythmSubtitle =>
      '播放时每一拍都会在歌词背景的不同位置亮起封面颜色的光，并带着画面转动，暂停时回到原来的自由流动';

  @override
  String get toastPlayNext => '下个播放';

  @override
  String get settingsPauseAfterFailures => '连续无法播放时暂停';

  @override
  String settingsPauseAfterFailuresSubtitle(int count) {
    return '连续 $count 首无法播放就停下，不再继续自动跳过';
  }

  @override
  String get settingsMotionSection => '动效';

  @override
  String get settingsCollapseMiniPlayer => '上滑时缩小音乐条';

  @override
  String get settingsCollapseMiniPlayerSubtitle =>
      '上滑浏览页面时收起底栏。回到顶部或轻点左侧按钮即可展开。';

  @override
  String get settingsReduceMotion => '减弱动效';

  @override
  String get settingsReduceMotionSubtitle => '关闭流动背景、过渡与悬停等装饰性动画';

  @override
  String get settingsIncreaseContrast => '增加对比度';

  @override
  String get settingsIncreaseContrastSubtitle => '提高前景和背景的颜色对比。打开后专辑页不再使用封面颜色。';

  @override
  String get settingsPowerSaving => '省电模式';

  @override
  String get settingsPowerSavingSubtitle => '玻璃改用磨砂底、歌词页背景不再流动；歌词滚动与动效全部保留';

  @override
  String get settingsFrameRate => '帧率上限';

  @override
  String get settingsFrameRateSubtitle => '降低可明显减少 GPU 占用，动画速度不变';

  @override
  String get settingsFrameRateFollow => '跟随屏幕';

  @override
  String get settingsFrameRateCustom => '自定义';

  @override
  String settingsFrameRateValue(int fps) {
    return '$fps fps';
  }

  @override
  String get settingsResetAppearance => '恢复默认外观';

  @override
  String get settingsCustomColorTitle => '自定义强调色';

  @override
  String get settingsHue => '色相';

  @override
  String get settingsSaturation => '饱和度';

  @override
  String get settingsBrightness => '亮度';

  @override
  String get settingsLanguageSection => '语言';

  @override
  String get settingsLanguage => '界面语言';

  @override
  String get settingsLanguageSubtitle => '同时影响主页推荐等由 Spotify 提供的文案';

  @override
  String get settingsLanguageSystem => '跟随系统';

  @override
  String get settingsLanguageZh => '简体中文';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsStorageSection => '存储';

  @override
  String get settingsAudioCache => '音频缓存';

  @override
  String settingsAudioCacheUsage(String used, String limit) {
    return '已用 $used，上限 $limit';
  }

  @override
  String get settingsAudioCacheCalculating => '正在计算…';

  @override
  String get settingsAudioCacheLimit => '缓存上限';

  @override
  String get settingsAudioCacheLimitSubtitle => '超出后自动删除最久没播放的歌曲';

  @override
  String get settingsClearAudioCache => '清除音频缓存';

  @override
  String get settingsClearAudioCacheTitle => '清除音频缓存？';

  @override
  String get settingsClearAudioCacheMessage =>
      '将清除播放缓存，之后播放时会重新加载。正在播放的歌曲和「已下载的歌曲」中的音频会保留。';

  @override
  String settingsAudioCacheCleared(String size) {
    return '已释放 $size';
  }

  @override
  String get settingsLyricsSection => '歌词';

  @override
  String get settingsLyricsFocusPosition => '当前行位置';

  @override
  String get settingsLyricsFocusPositionSubtitle =>
      '调整当前歌词在可见歌词区域中的高度，数值越大越靠下。';

  @override
  String get lyricsTranslationFromNetease => '译词来自网易云音乐社区';

  @override
  String get lyricsTranslationFromQqMusic => '译词来自 QQ 音乐';

  @override
  String get lyricsTranslationFromAmllTtml => '译词来自 AMLL TTML';

  @override
  String get settingsLyricsSize => '歌词字号';

  @override
  String get settingsLyricsAlign => '对齐方式';

  @override
  String get settingsLyricsAlignLeft => '左对齐';

  @override
  String get settingsLyricsAlignCenter => '居中';

  @override
  String get settingsLyricsImmersiveScreen => '全屏歌词铺满整个屏幕';

  @override
  String get settingsLyricsImmersiveScreenSubtitle =>
      '关闭时只铺满窗口；在全屏歌词里按 F11 也能切换';

  @override
  String get settingsLyricsFallback => '补全歌词';

  @override
  String get settingsLyricsFallbackSubtitle =>
      'Spotify 没有逐行同步歌词时，从 LRCLIB 开放歌词库补全，并按原唱语言挑选';

  @override
  String get settingsLyricsSourceOrder => '歌词来源优先级';

  @override
  String get settingsLyricsSourceOrderSubtitle =>
      '拖动右侧手柄调整顺序，越靠前越优先。原文与中文译词都按此顺序在各来源之间查找。';

  @override
  String get settingsLyricsSourceAmllTtml => 'AMLL TTML';

  @override
  String get settingsLyricsSourceSpotify => 'Spotify';

  @override
  String get settingsLyricsSourceQqMusic => 'QQ 音乐';

  @override
  String get settingsLyricsSourceNetease => '网易云音乐';

  @override
  String get settingsLyricsSourceLrclib => 'LRCLIB';

  @override
  String get settingsLyricsSourceRoleAmllTtml => '逐字歌词、译文与发音';

  @override
  String get settingsLyricsSourceRoleSpotify => '原文，自带译文';

  @override
  String get settingsLyricsSourceRoleLrclib => '原文与译文';

  @override
  String get settingsLyricsSourceRoleCommunity => '逐字歌词、中文译词与发音';

  @override
  String get settingsLyricsSourceDisabled => '已在「补全歌词」中关闭';

  @override
  String get settingsLyricsSourceDrag => '拖动即可重新排序';

  @override
  String get settingsLyricsBilingual => '社区歌词翻译';

  @override
  String get settingsLyricsBilingualSubtitle =>
      '加载歌词时预取中文译词，依次查 QQ 音乐、网易云，启用补全时最后查 LRCLIB，任务栏歌词同样使用。关闭后仍可手动或自动查询；会向查询来源发送曲名与歌手。';

  @override
  String get settingsTaskbarLyricsSection => '任务栏歌词';

  @override
  String get settingsTaskbarLyrics => '在任务栏显示歌词';

  @override
  String get settingsTaskbarLyricsSubtitle =>
      '任务栏图标居中时显示在左侧，居左时显示在系统托盘左边；任务栏竖向时自动停用。悬停显示播放控制，点按打开 Flutify，右键重新获取歌词';

  @override
  String get settingsTaskbarLyricsColor => '文字颜色';

  @override
  String get settingsTaskbarLyricsCustomColor => '自定义颜色';

  @override
  String get settingsTaskbarLyricsChangeColor => '更改';

  @override
  String get settingsTaskbarLyricsOpacity => '不透明度';

  @override
  String get settingsTaskbarLyricsFontSize => '字号';

  @override
  String get settingsTaskbarLyricsOffset => '左右位置';

  @override
  String get settingsTaskbarLyricsOffsetSubtitle =>
      '往左右挪。歌词会自动避开图标，地方不够时收窄，再不够就缩成小图标';

  @override
  String get settingsHomeWidgetsSection => '桌面小组件';

  @override
  String get settingsHomeWidgetsSubtitle =>
      '在澎湃 OS 小组件列表底部的「安卓小组件」分区找到 Flutify，也可点「添加」直接放到桌面，长按可调整大小';

  @override
  String get homeWidgetNowPlaying => '当前播放栏';

  @override
  String get homeWidgetNowPlayingDesc => '细长横条，封面、歌名与上一首 / 播放 / 下一首；默认 4×1';

  @override
  String get homeWidgetAlbumCard => '专辑卡片';

  @override
  String get homeWidgetAlbumCardDesc => '大封面，背景随封面取色；默认 4×2';

  @override
  String get homeWidgetCover => '方形封面';

  @override
  String get homeWidgetCoverDesc => '封面满幅铺底，带播放键；默认 2×2';

  @override
  String get homeWidgetUpNext => '待播清单';

  @override
  String get homeWidgetUpNextDesc => '当前曲目与接下来播放，点一行直接播放；默认 4×3';

  @override
  String get homeWidgetAdd => '添加';

  @override
  String get settingsHomeCardsSection => '桌面卡片';

  @override
  String get settingsHomeCardsSubtitle =>
      '点「添加」打开系统的卡片页面放到桌面，也可以长按桌面在服务卡片里找到 Flutify。HarmonyOS 6.0 起，长按卡片可调整大小';

  @override
  String get homeCardNowPlayingDesc => '细长横条，封面与播放 / 下一首；放大后有歌名和上一首；默认 1×2';

  @override
  String get homeCardAlbumCardDesc => '大封面，背景随封面取色；默认 2×4';

  @override
  String get homeCardUpNextDesc => '当前曲目与接下来播放，点一行直接播放；默认 4×4';

  @override
  String get homeWidgetPinUnsupported => '当前桌面不支持从应用内添加，请长按桌面在小组件列表里添加';

  @override
  String get settingsCopyLog => '复制诊断日志';

  @override
  String get settingsCopyLogSubtitle => '反馈问题时粘贴给开发者；日志只含运行记录，不含密码';

  @override
  String get settingsCopyLogDone => '日志已复制到剪贴板';

  @override
  String get settingsCopyLogEmpty => '暂无日志';

  @override
  String get settingsExportLog => '导出诊断日志';

  @override
  String get settingsExportLogSubtitle => '保存完整运行日志为 .log 或 .txt 文件';

  @override
  String get settingsExportLogFormat => '选择导出格式';

  @override
  String settingsExportLogDone(String path) {
    return '日志已导出：$path';
  }

  @override
  String get settingsExportLogFailed => '导出日志失败';

  @override
  String get taskbarLyricsColorAuto => '自动';

  @override
  String get taskbarLyricsColorWhite => '白色';

  @override
  String get taskbarLyricsColorBlack => '黑色';

  @override
  String get taskbarLyricsColorAccent => '强调色';

  @override
  String get taskbarLyricsColorCustom => '自定义';

  @override
  String get taskbarLyricsMenuOpen => '打开 Flutify';

  @override
  String get taskbarLyricsMenuRefetch => '重新获取歌词';

  @override
  String get taskbarLyricsMenuDisable => '关闭任务栏歌词';

  @override
  String get taskbarLyricsPreviewLine1 => '歌词会在这里随歌声滚动';

  @override
  String get taskbarLyricsPreviewLine2 => '悬停即可切歌、暂停';

  @override
  String get taskbarLyricsPreviewLine3 => '颜色与不透明度即时生效';

  @override
  String get settingsOff => '关';

  @override
  String get settingsNormalize => '音量均衡';

  @override
  String get settingsNormalizeSubtitle => '按 Spotify 提供的响度数据，把偏响的歌调低到一致的音量';

  @override
  String get settingsVolumeGain => '音量增益';

  @override
  String get settingsVolumeGainSubtitle => '戴耳机觉得整体太响时打开，可以把输出音量整体调低';

  @override
  String get settingsVolumeGainAmount => '增益大小';

  @override
  String settingsDecibels(String value) {
    return '$value dB';
  }

  @override
  String get settingsFade => '歌曲间淡入淡出';

  @override
  String get settingsFadeSubtitle => '结尾逐渐淡出，下一首淡入';

  @override
  String settingsSeconds(int count) {
    return '$count 秒';
  }

  @override
  String get settingsStartupSection => '启动';

  @override
  String get settingsStartPage => '启动时打开';

  @override
  String get settingsStartPageHome => '主页';

  @override
  String get settingsStartPageLibrary => '音乐库';

  @override
  String get settingsStartPageLast => '上次位置';

  @override
  String get settingsDefaultRepeat => '默认循环方式';

  @override
  String get settingsDefaultRepeatSubtitle => '切换歌单、专辑等播放列表时默认生效的循环方式';

  @override
  String get settingsRepeatOff => '不循环';

  @override
  String get settingsRepeatList => '列表循环';

  @override
  String get settingsRepeatTrack => '单曲循环';

  @override
  String get settingsRememberWindow => '记住窗口大小和位置';

  @override
  String get settingsRememberWindowSubtitle => '下次启动时还原；显示器变化导致窗口不可见时回到屏幕中央';

  @override
  String get settingsSpotifyLinks => '用 Flutify 打开 Spotify 链接';

  @override
  String get settingsSpotifyLinksSubtitle =>
      '浏览器或其他程序里点开 spotify: 链接时直接在 Flutify 中播放';

  @override
  String settingsSpotifyLinksOther(String app) {
    return '当前由 $app 打开';
  }

  @override
  String get settingsSpotifyLinksSystem =>
      'Windows「默认应用」里已为 spotify: 链接选择了其他程序，请在系统设置中改为 Flutify';

  @override
  String get settingsConnectSection => 'Spotify 畅联功能';

  @override
  String get settingsConnectEnabled => '启用 Spotify Connect';

  @override
  String get settingsConnectEnabledSubtitle => '显示并遥控同一帐号在其他设备上的播放';

  @override
  String get settingsConnectDeviceName => '设备名称';

  @override
  String get settingsConnectDeviceNameSubtitle => '其他设备的设备列表里显示的名字，留空使用默认名';

  @override
  String get settingsConnectUseDeviceName => '使用设备名称';

  @override
  String get settingsConnectReportOnLaunch => '启动时同步播放状态';

  @override
  String get settingsConnectReportOnLaunchSubtitle =>
      '打开 Flutify 后即使未播放，也让其他设备看到当前歌曲（会接管空闲的播放会话）';

  @override
  String get settingsRemoteLyricsLead => '远程歌词提前';

  @override
  String get settingsRemoteLyricsLeadSubtitle => '其他设备上播放时，歌词比演唱慢就调大，快就调小';

  @override
  String get settingsNetworkSection => '网络';

  @override
  String get settingsProxy => '代理';

  @override
  String get settingsProxySystem => '系统代理';

  @override
  String get settingsProxyNone => '不使用';

  @override
  String get settingsProxyManual => '手动';

  @override
  String settingsProxySystemDetected(String endpoint) {
    return '当前系统代理：$endpoint';
  }

  @override
  String get settingsProxySystemEmpty => '系统未设置代理，直接连接';

  @override
  String get settingsProxySystemAuto => '系统使用自动代理配置（PAC / 自动检测）';

  @override
  String get settingsProxyNoneSubtitle => '所有请求直接连接，不经过代理';

  @override
  String get settingsProxyManualSubtitle => '填写 HTTP 代理的地址与端口';

  @override
  String get settingsProxyServer => '代理服务器';

  @override
  String get settingsProxyHostHint => '127.0.0.1';

  @override
  String get settingsProxyPortHint => '端口';

  @override
  String get settingsProxyInvalid => '请填写有效的地址和 1–65535 之间的端口';

  @override
  String get settingsProxyAuth => '代理认证（可选）';

  @override
  String get settingsProxyUsernameHint => '用户名';

  @override
  String get settingsProxyPasswordHint => '密码';

  @override
  String get settingsProxyUsernameInvalid =>
      '用户名不能包含冒号（:），冒号是用户名与密码的分隔符，代理会认证失败';

  @override
  String get settingsProxyAuthIncomplete =>
      '用户名和密码只填一项时，HTTPS 可用；HTTP 代理认证需要两项都填写';

  @override
  String get settingsProxyTest => '测试连接';

  @override
  String get settingsProxyTesting => '正在连接 Spotify…';

  @override
  String settingsProxyTestOk(int ms) {
    return '连接正常，用时 $ms 毫秒';
  }

  @override
  String settingsProxyTestFailed(String error) {
    return '连接失败：$error';
  }

  @override
  String get settingsProxyFootnote =>
      '仅支持 HTTP 代理（Clash、v2rayN 的混合端口即可）。手动代理可填用户名 / 密码，适合带认证的自建反代；登录页始终跟随系统代理。';

  @override
  String get settingsPrivacySection => '隐私';

  @override
  String get settingsClearSearchHistory => '清除搜索记录';

  @override
  String settingsSearchHistoryCount(int count) {
    return '$count 条记录';
  }

  @override
  String get settingsSearchHistoryEmpty => '没有搜索记录';

  @override
  String get settingsClearLyricsCache => '清除歌词缓存';

  @override
  String get settingsClearLyricsCacheSubtitle => '清除后重新从 Spotify 获取歌词';

  @override
  String get settingsCleared => '已清除';

  @override
  String get settingsAboutSection => '关于';

  @override
  String get settingsVersion => '版本';

  @override
  String get shortcutEditHint => '点击键帽修改，按下新的组合键保存；Esc 取消，Backspace 清除。';

  @override
  String get shortcutPressKeys => '请按下组合键…';

  @override
  String get shortcutNone => '未设置';

  @override
  String get shortcutNeedsModifier => '需要包含 Ctrl、Alt 或 Win，功能键（F1~F24）除外。';

  @override
  String get shortcutUnsupportedKey => '系统不支持把这个按键注册为全局快捷键，请换一个。';

  @override
  String shortcutConflict(String action) {
    return '已被「$action」占用。';
  }

  @override
  String get shortcutGlobalSection => '全局快捷键';

  @override
  String get shortcutGlobalHint => '窗口不在前台时也能控制播放。';

  @override
  String shortcutGlobalFailed(String actions) {
    return '以下全局快捷键注册失败，可能被其他软件占用：$actions';
  }

  @override
  String get shortcutResetAll => '恢复默认';

  @override
  String get settingsCloseToTray => '关闭时最小化到托盘';

  @override
  String get settingsCloseToTraySubtitle => '关闭窗口后继续在系统托盘运行，音乐不中断。';

  @override
  String get settingsPlatformSection => '系统集成';

  @override
  String get settingsMediaControls => '系统媒体控制';

  @override
  String get settingsMediaControlsSubtitle => '在桌面的媒体卡片上显示歌曲，也能用键盘媒体键和耳机按键控制。';

  @override
  String get settingsJumpList => '任务栏右键菜单';

  @override
  String get settingsJumpListSubtitle =>
      '右键任务栏上的 Flutify 图标，可以控制播放，或打开最近播放的歌单、专辑和艺人。';

  @override
  String get settingsIconShortcuts => '长按图标的快捷方式';

  @override
  String get settingsIconShortcutsSubtitle =>
      '长按桌面上的 Flutify 图标，可以继续播放、搜索，或打开已点赞的歌曲和最近播放的内容。';

  @override
  String get settingsAppleWidgets => '小组件和快捷指令';

  @override
  String get settingsAppleWidgetsSubtitle =>
      '长按主屏幕空白处可以添加 Flutify 小组件（iOS 17 起）。播放、暂停和切歌在「快捷指令」App 里（iOS 16 起），也可以对 Siri 说。';

  @override
  String get settingsQuickTile => '快捷设置磁贴';

  @override
  String get settingsQuickTileSubtitle => '下拉通知栏能看到正在播放的歌曲，点一下就播放或暂停。';

  @override
  String get settingsQuickTileManual =>
      '下拉通知栏能看到正在播放的歌曲，点一下就播放或暂停。在快捷设置的编辑页里把 Flutify 拖进去就能用。';

  @override
  String get settingsQuickTileAdd => '添加';

  @override
  String get settingsQuickTilePresent => '快捷设置里已经有 Flutify 了';

  @override
  String get settingsQuickTileFailed => '系统没有添加，请在快捷设置的编辑页里手动添加';

  @override
  String get settingsBackPreview => '返回手势预览';

  @override
  String get settingsBackPreviewSubtitle => '从屏幕边缘滑动时先露出上一页，松手才返回，滑回去就取消。';

  @override
  String get shortcutResume => '继续播放';

  @override
  String get settingsDockMenu => '程序坞菜单';

  @override
  String get settingsDockMenuSubtitle =>
      '右键程序坞里的 Flutify 图标，可以控制播放，或打开最近播放的歌单、专辑和艺人。';

  @override
  String get settingsMenuBarPlayer => '菜单栏播放器';

  @override
  String get settingsMenuBarPlayerSubtitle => '在屏幕顶部的菜单栏放一个图标，点开可以看封面、进度和控制播放。';

  @override
  String get menuBarPlayerIdle => '还没有播放歌曲';

  @override
  String get iconMenuRecent => '最近播放';

  @override
  String get mediaPlay => '播放';

  @override
  String get mediaPause => '暂停';

  @override
  String get trayShow => '显示 Flutify';

  @override
  String get trayQuit => '退出';

  @override
  String get settingsShortcuts => '键盘快捷键';

  @override
  String get settingsLicenses => '开源许可';

  @override
  String get shortcutPlayPause => '播放/暂停';

  @override
  String get shortcutNext => '下一首';

  @override
  String get shortcutPrevious => '上一首';

  @override
  String get shortcutVolumeUp => '调高音量';

  @override
  String get shortcutVolumeDown => '调低音量';

  @override
  String get shortcutShuffle => '随机播放';

  @override
  String get shortcutRepeat => '切换循环模式';

  @override
  String get shortcutSearch => '搜索';

  @override
  String get shortcutBack => '返回';

  @override
  String get shortcutForward => '前进';

  @override
  String get shortcutImmersive => '全屏歌词';

  @override
  String get shortcutImmersiveMode => '全屏歌词中：切换铺满屏幕 / 窗口';

  @override
  String get shortcutExitImmersive => '退出全屏歌词';

  @override
  String get accountTitle => 'Spotify 帐号';

  @override
  String get accountSignedOutMessage => '登录后同步你的音乐库';

  @override
  String get accountSignIn => '登录';

  @override
  String get accountSignOut => '退出登录';

  @override
  String get accountSignOutTitle => '退出登录？';

  @override
  String get accountSignOutMessage => '将清除本机的登录信息和音乐库缓存，退出后需重新登录。';

  @override
  String get accountSignOutConfirm => '退出';

  @override
  String get sleepTimer => '睡眠定时器';

  @override
  String sleepTimerMinutes(int count) {
    return '$count 分钟';
  }

  @override
  String get sleepTimerHour => '1 小时';

  @override
  String get sleepTimerEndOfTrack => '曲目结束时';

  @override
  String get sleepTimerOff => '关闭定时器';

  @override
  String sleepTimerRemaining(String time) {
    return '睡眠定时器：剩余 $time';
  }

  @override
  String get sleepTimerEndOfTrackActive => '睡眠定时器：本首结束时暂停';

  @override
  String toastSleepTimerSet(String label) {
    return '睡眠定时器已设为「$label」';
  }

  @override
  String get toastSleepTimerOff => '睡眠定时器已关闭';

  @override
  String shortcutOnHoveredTrack(String action) {
    return '悬停曲目时：$action';
  }

  @override
  String get trackColumnTitle => '标题';

  @override
  String get trackColumnArtist => '艺人';

  @override
  String get trackColumnAlbum => '专辑';

  @override
  String get trackColumnAddedAt => '添加日期';

  @override
  String get trackColumnDuration => '时长';

  @override
  String get trackSortBy => '排序方式';

  @override
  String get trackSortCustom => '自定义顺序';

  @override
  String get trackViewAs => '查看方式';

  @override
  String get trackViewList => '列表';

  @override
  String get trackViewCompact => '紧凑';

  @override
  String get trackSearchHint => '在歌单内搜索';

  @override
  String get trackSearchClose => '关闭搜索';

  @override
  String trackSearchNoResults(String query) {
    return '找不到「$query」';
  }

  @override
  String get addedToday => '今日';

  @override
  String addedDaysAgo(int count) {
    return '$count 天前';
  }

  @override
  String addedWeeksAgo(int count) {
    return '$count 周前';
  }

  @override
  String get settingsGateway => 'Spotify 反代';

  @override
  String get settingsGatewayDescription =>
      '通过自建服务器连接 Spotify API、媒体和 Connect。浏览器登录仍使用 Spotify 原站；保存后新连接生效。';

  @override
  String get settingsGatewayUrl => '反代地址（包含路径）';

  @override
  String get settingsGatewayUser => '反代用户名';

  @override
  String get settingsGatewayPassword => '反代密码';

  @override
  String get settingsGatewayInvalid => '请填写有效的 HTTPS 地址、单段路径及用户名和密码。';

  @override
  String get settingsApply => '保存';

  @override
  String get settingsCacheLocation => '缓存位置';

  @override
  String get settingsAudioCacheLocation => '音频缓存位置';

  @override
  String get settingsArtworkCacheLocation => '封面缓存位置';

  @override
  String get settingsLyricsCacheLocation => '歌词缓存位置';

  @override
  String get settingsCacheAppData => '应用数据目录（AppData）';

  @override
  String get settingsCacheApplication => '安装 / 便携程序目录';

  @override
  String get settingsCacheCustom => '自定义目录';

  @override
  String get settingsClearAllCache => '清理所有缓存';

  @override
  String get settingsClearAllCacheHelp =>
      '清理音频、封面、歌词和浏览器临时缓存，保留登录、设置、收藏和播放记录；正在播放或下载的音频不受影响。';

  @override
  String get settingsCacheLocationHelp =>
      '已有缓存会迁移到新位置，校验成功后删除旧文件。正在播放或下载的音频将在释放后继续迁移。自定义位置使用所选目录下的 FlutifyCache 文件夹。';

  @override
  String settingsCacheMigrated(int files, int deferred, int failed) {
    return '已迁移 $files 个文件，$deferred 个使用中，$failed 个未成功';
  }

  @override
  String settingsCacheCleared(String size, int deferred, int failed) {
    return '已释放 $size，$deferred 个使用中，$failed 个未成功';
  }

  @override
  String get settingsCacheLocationInvalid => '目录不可写或路径无效，请选择应用有权访问的本地目录。';

  @override
  String get settingsCacheLocationSaved => '缓存位置已更新';

  @override
  String get settingsCacheLocationHint => '目录绝对路径';

  @override
  String get settingsCacheChooseDirectory => '选择文件夹';

  @override
  String get settingsCachePickerFailed => '无法打开系统文件夹选择器，请重试或手动输入路径。';

  @override
  String get settingsGatewayAutomatic => '自动开关反代';

  @override
  String get settingsGatewayAutomaticHelp =>
      '启动、网络变化、回到应用及每 2 分钟通过 Cloudflare 查询出口国家 / 地区，遵循当前代理设置；查询失败则保持现状。';

  @override
  String get settingsGatewayDirectCountries => '允许直连的国家/地区代码';

  @override
  String get settingsGatewayDirectCountriesHelp =>
      '可选，填两位国家 / 地区代码，用逗号或空格分隔。留空：仅 CN 开启反代，其余直连；填写后：仅列表内直连，其余开启反代。';

  @override
  String get settingsGatewayCountriesInvalid => '请输入两位国家/地区代码，例如 US、JP、HK。';

  @override
  String get settingsGatewayLookupFailed => '国家/地区查询失败，已保留当前连接方式。';

  @override
  String get settingsGatewayCountryPending => '等待查询网络所在国家/地区，暂时保留当前连接方式。';

  @override
  String settingsGatewayCountryStatus(String country, String route) {
    return '网络所在国家/地区：$country · $route';
  }

  @override
  String get settingsGatewayRouteProxy => '反代已开启';

  @override
  String get settingsGatewayRouteDirect => '直连';

  @override
  String get settingsGatewayRecheck => '重新查询国家/地区';

  @override
  String get lyricsTranslate => '显示译词';

  @override
  String get lyricsCancelTranslation => '取消译词';

  @override
  String get lyricsTranslationFailed => '译词查找失败，点击重试';

  @override
  String get lyricsTranslating => '正在查找译词 · 点击取消';

  @override
  String get settingsLyricsAutoTranslate => '自动翻译歌词';

  @override
  String get settingsLyricsAutoTranslateSubtitle =>
      '自动查找现有译文：按曲名、歌手依次查 QQ 音乐、网易云，启用补全时最后查 LRCLIB；只采用不丢失已译行的更完整版本，简繁体跟随界面。';

  @override
  String get settingsLyricsExcludeInterface => '不自动翻译界面语言';

  @override
  String get settingsLyricsExcluded => '其他不自动翻译的语言';

  @override
  String get settingsLyricsExcludedHint =>
      '用逗号分隔：en, ja, zh-Hans（简体）, zh-Hant（繁体）；zh 排除全部中文，留空清除';

  @override
  String get settingsLyricsExcludedInvalid =>
      '请输入语言代码，例如 en、ja、zh-Hans、zh-Hant';

  @override
  String get settingsCanvas => 'Spotify Canvas 动态封面';

  @override
  String get settingsCanvasSubtitle => '播放时显示官方短片；无 Canvas 或减少动态效果时显示静态封面。';

  @override
  String get settingsAppleMusicArtist => 'Apple Music 艺人视频';

  @override
  String get settingsAppleMusicArtistSubtitle =>
      '优先播放可用的 Apple Music 艺人视频；否则保留 Spotify 原有照片。会向 Apple 发送艺人名。';

  @override
  String get settingsLanguageZhHant => '繁體中文';

  @override
  String get lyricsTranslationUnavailable => '暂无对应语言的译词';

  @override
  String get settingsLanguageJa => '日本語';

  @override
  String get homeRefresh => '刷新首页';

  @override
  String get homeRefreshFailed => '刷新失败，请检查网络后重试。';

  @override
  String get loginTitle => '登录 Spotify';

  @override
  String get loginSubtitle => '在 Spotify 官方登录页登录一次，\n其余授权全部自动完成';

  @override
  String get loginTermsNotice => '以官方客户端身份登录不符合 Spotify 服务条款，建议使用小号。';

  @override
  String get loginPasswordPrivate => 'Flutify 不接触你的密码';

  @override
  String loginSignedInAs(String name) {
    return '已登录为 $name';
  }

  @override
  String get loginChooseSubtitle => '选一种登录方式就好，\n想换的话，退出登录再选另一种';

  @override
  String get loginWebTitle => 'Web API';

  @override
  String get loginWebDescription => '登录 Spotify 网页版。能在这台设备上播放全曲。';

  @override
  String get loginWebDescriptionNoDrm =>
      '登录 Spotify 网页版。可浏览曲库与遥控其他设备；当前系统无 Widevine，无法通过网页模式播放加密歌曲。';

  @override
  String get loginDesktopTitle => 'Desktop API';

  @override
  String get loginDesktopDescription =>
      '不用登录网页版。支持曲库、歌单、播放队列、遥控其他设备，并可通过 PlayPlay 在本机直接播放全曲。';

  @override
  String get loginDesktopBrowser => '浏览器登录';

  @override
  String get loginDesktopQr => '扫码登录';

  @override
  String get loginDesktopWaitingTitle => '在浏览器里完成登录';

  @override
  String get loginDesktopWaitingMessage => '登录好以后，这里会自动继续。';

  @override
  String get loginDesktopOpenAgain => '重新打开浏览器';

  @override
  String get loginDesktopNotFinished => '登录没有完成，可以再试一次';

  @override
  String get tvBackAgain => '再按一次返回键退出';

  @override
  String get tvOpen => '打开';

  @override
  String get tvMore => '更多';

  @override
  String get tvRefresh => '刷新';

  @override
  String get tvSaved => '已在音乐库';

  @override
  String get tvUnfollow => '取消关注';

  @override
  String get tvShufflePlay => '随机播放';

  @override
  String get tvRemoveFromPlaylist => '移出这个歌单';

  @override
  String get tvHoldForMore => '按住确定键，可以收藏、加入队列等';

  @override
  String get tvShareHint => '用手机相机扫一下，就能在手机上打开或转发';

  @override
  String get tvDownloadSong => '下载这首歌';

  @override
  String get tvDownloadLyrics => '下载歌词';

  @override
  String get tvMoveFirst => '移到最前';

  @override
  String get tvMoveUp => '上移';

  @override
  String get tvMoveDown => '下移';

  @override
  String get tvPlayWhole => '播放整首';

  @override
  String get tvLoginWebHere => '在电视上登录网页版';

  @override
  String get tvLoginDesktopHere => '在电视上登录 Desktop';

  @override
  String get tvLoginNewCode => '换一个码';

  @override
  String get tvPairStepScan => '用手机相机扫这个码，或在浏览器里打开 spotify.com/pair';

  @override
  String get tvPairStepConfirm => '登录 Spotify，确认配对码和这里一样';

  @override
  String get tvPairNote => '手机上不用装 Flutify。确认之后电视会自己登录。';

  @override
  String get tvLyricsSourceOrderSubtitle =>
      '按确定键调整顺序，越靠前越优先。原文与中文译词都按此顺序在各来源之间查找。';

  @override
  String tvUpdateAvailable(String version) {
    return '$version 可以更新了，在「设置 → 应用信息」里';
  }

  @override
  String get tvLowPerformance => '低性能模式';

  @override
  String get tvLowPerformanceSubtitle => '关掉动画、动态封面和逐字歌词，图片也小一点，遥控器按起来更跟手';

  @override
  String get tvLowPerformanceAutoOn => '自动（现在开着）';

  @override
  String get tvLowPerformanceAutoOff => '自动（现在关着）';

  @override
  String get tvLowPerformanceOn => '打开';

  @override
  String get tvLoginTitle => '用手机登录';

  @override
  String get tvLoginDescription => '扫一下码，把手机上 Flutify 的登录带到电视上，不用拿遥控器打字。';

  @override
  String get tvLoginAction => '扫码登录';

  @override
  String get tvLoginDesktopPair => '手机配对登录';

  @override
  String get tvLoginStepScan => '手机和电视连同一个 Wi-Fi，用相机扫这个码';

  @override
  String get tvLoginStepOpen => '在打开的网页里点“打开 Flutify”';

  @override
  String get tvLoginStepConfirm => '手机上的数字和这里一样时，点“登录电视”';

  @override
  String get tvLoginNeeds => '手机上要装有安卓版 Flutify，并且是用 Web API 登录的。';

  @override
  String get tvLoginNoNetwork => '电视还没有连上家里的网络，连好后再试。';

  @override
  String get tvLoginPageTitle => '登录电视上的 Flutify';

  @override
  String get tvLoginPageBody => '点下面的按钮，用这台手机上的 Flutify 给电视登录。';

  @override
  String get tvLoginPageOpen => '打开 Flutify';

  @override
  String get tvLoginPageOtherBrowser => '如果点了没反应，点右上角的菜单，选“在浏览器中打开”。';

  @override
  String get tvLoginConfirmTitle => '登录电视？';

  @override
  String tvLoginConfirmMessage(String code, String address) {
    return '电视上的数字应该是 $code。确认后，这台手机的 Spotify 登录会发给电视（$address），电视就能使用你的帐号。';
  }

  @override
  String get tvLoginConfirmAction => '登录电视';

  @override
  String get tvLoginSent => '已经发给电视';

  @override
  String get tvLoginNotSent => '没能连上电视。请确认手机和电视在同一个 Wi-Fi，并且电视上还显示着二维码。';

  @override
  String get tvLoginNeedsWeb =>
      '这台手机是用 Desktop API 登录的，不能给电视登录。换成 Web API 登录后再扫一次。';

  @override
  String get accountModeWeb => 'Web API 登录';

  @override
  String get accountModeDesktop => 'Desktop API 登录';

  @override
  String get accountModeDesktopPlayback => '播放和曲库都用这次登录，不用再授权。';

  @override
  String get playbackErrorDesktopSession =>
      '现在是 Desktop API 登录，这台设备放不了加密的歌曲。换成 Web 登录就能放';

  @override
  String get loginSwitchToWebMessage => '换成 Web 登录要先退出现在的 Desktop API 登录。';

  @override
  String get loginPlaybackReady => '全曲播放已就绪';

  @override
  String get loginBack => '返回';

  @override
  String get loginFailed => '登录失败';

  @override
  String get webLoginTitle => '全曲播放：Web 登录';

  @override
  String get webLoginCardTitle => '全曲播放（Web 登录）';

  @override
  String get webLoginReady => '已就绪，可以播放完整曲目';

  @override
  String get webLoginRequired => '登录一次以解锁完整曲目播放';

  @override
  String get webLoginConsentHint => '如果页面在等你确认，请点「同意」完成授权；其余步骤已自动完成';

  @override
  String get webLoginPreparing => '正在获取播放凭据…';

  @override
  String get webLoginAuthorizing => '正在完成帐号授权…';

  @override
  String get webLoginFinishing => '正在完成登录…';

  @override
  String get webLoginBackgroundHint => '登录已完成，剩下的步骤在后台自动进行';

  @override
  String get webLoginSocialHint =>
      '用 Google 或 Apple 注册的帐号请用「邮箱 + 密码」登录；没有密码可先在 Spotify 官网通过「忘记密码」设置。';

  @override
  String webLoginOldWebViewHint(String version) {
    return '系统 WebView 版本较旧（Chrome $version），Apple 等第三方登录页可能打不开。可以先用浏览器给 Spotify 帐号设置密码（用 Apple 隐藏了邮箱的，填 Apple 生成的那个邮箱），再回到这里用邮箱 + 密码登录；也可以在应用商店更新「Android System WebView」后再试。';
  }

  @override
  String get webLoginSignUp => '注册 Spotify';

  @override
  String get webLoginBrowserFailed => '无法打开 Spotify 页面，请检查网络后重试。';

  @override
  String get webLoginSetPassword => '去设置密码';

  @override
  String get manualLoginEntry => '手动登录';

  @override
  String get manualLoginTitle => '手动登录';

  @override
  String get manualLoginIntro =>
      '登录页打不开或卡住时（比如车机自带的 WebView 太旧），可以在能正常登录的浏览器里登录 open.spotify.com，再把名为 sp_dc 的 Cookie 复制到这里。电脑或手机上的浏览器都可以。';

  @override
  String get manualLoginSteps =>
      '电脑上的 Chrome / Edge：登录 open.spotify.com 后按 F12，打开「应用」（Application）→「Cookie」→ https://open.spotify.com，找到 sp_dc，复制它的值。也可以直接粘贴整段 Cookie，会自动取出 sp_dc。';

  @override
  String get manualLoginWarning =>
      'sp_dc 相当于你的帐号登录状态，只粘贴到这里，不要发给任何人。在那个浏览器里退出登录可能会让它失效。';

  @override
  String get manualLoginSpDcLabel => 'sp_dc';

  @override
  String get manualLoginSpDcHint => '粘贴 sp_dc 的值或整段 Cookie';

  @override
  String get manualLoginUaLabel => 'User-Agent（可选）';

  @override
  String get manualLoginUaHint =>
      '在那个浏览器的控制台输入 navigator.userAgent 复制结果；留空就用内置的';

  @override
  String get manualLoginSubmit => '登录';

  @override
  String get manualLoginInvalidSpDc => '没找到有效的 sp_dc，请检查粘贴的内容';

  @override
  String get manualLoginInvalidUa => 'User-Agent 只能是一行英文字符';

  @override
  String get manualLoginRejected =>
      'Spotify 不接受这个 sp_dc，可能已经过期或退出登录了，请在浏览器里重新复制一次';

  @override
  String manualLoginFailed(String detail) {
    return '登录没有完成：$detail';
  }

  @override
  String get webLoginPopupTitle => '登录';

  @override
  String get loginBrowserFallback => '无法自动打开浏览器，登录链接已复制，请粘贴到浏览器中打开';

  @override
  String get loginBrowserTitle => '在浏览器中完成登录';

  @override
  String get loginBrowserSubtitle => '登录并同意授权后，这里会自动继续';

  @override
  String get loginReopen => '重新打开';

  @override
  String get loginLinkCopied => '登录链接已复制';

  @override
  String get loginCopyLink => '复制链接';

  @override
  String get updatesTitle => '软件更新';

  @override
  String get updatesChannel => '更新通道';

  @override
  String get updatesChannelHint => '只会更新到实质版本号更高的版本，切换通道不会降级。';

  @override
  String get updatesChannelRelease => '正式版（稳定）';

  @override
  String get updatesChannelBeta => '测试版';

  @override
  String get updatesChannelSelfTest => '自测版（开发者自测）';

  @override
  String get updatesSelfTestWarningTitle => '切换到自测版？';

  @override
  String get updatesSelfTestWarning =>
      '自测版由每次提交自动生成，未经任何验证，可能无法启动、丢失数据或损坏设置，请勿日常使用。版本只能升不能降：装上自测版后，需等正式版版本号超过它才能回到正式版。';

  @override
  String get updatesSelfTestConfirm => '我是开发者，仍然切换';

  @override
  String updatesBuild(int build) {
    return '实质版本号 $build';
  }

  @override
  String get updatesMode => '更新方式';

  @override
  String get updatesManual => '手动更新';

  @override
  String get updatesAutomatic => '自动下载更新';

  @override
  String get updatesDisabled => '不检查更新';

  @override
  String get updatesHint => '自动检查新版本。自动模式在后台下载，完成后由你确认安装，不会中断播放。';

  @override
  String get updatesCheck => '检查更新';

  @override
  String get updatesChecking => '正在检查更新…';

  @override
  String get updatesCurrent => '当前版本';

  @override
  String get updatesUpToDate => '已是最新版本';

  @override
  String get updatesAvailable => '发现新版本';

  @override
  String get updatesNotes => '更新内容';

  @override
  String get updatesNoNotes => '此版本未提供更新说明。';

  @override
  String get updatesDownload => '下载更新';

  @override
  String get updatesDownloading => '正在下载并校验…';

  @override
  String get updatesReady => '更新已就绪';

  @override
  String get updatesReadyHint => '更新包已下载并校验通过。安装会关闭应用，也可稍后在设置中继续。';

  @override
  String get updatesAndroidHint => 'APK 已下载并通过校验。确认后打开系统安装程序。';

  @override
  String get updatesInstall => '重启并安装';

  @override
  String get updatesInstallApk => '安装 APK';

  @override
  String get updatesInstalling => '正在准备安装…';

  @override
  String get updatesSkip => '跳过本次更新';

  @override
  String get updatesLater => '稍后';

  @override
  String get updatesPage => '手动更新 · 发布页面';

  @override
  String get updatesFailed => '更新失败，请重试或前往发布页面。';

  @override
  String get updatesPermission => '请允许 Flutify 安装未知来源应用，返回后再次点击「安装 APK」。';

  @override
  String get updatesUnsupported => '此平台暂不提供应用内安装，请通过发布页面手动更新。';

  @override
  String get updatesDetails => '查看更新';

  @override
  String get webLoginRegionChecking => '正在检测网络地区…';

  @override
  String get webLoginRegionCheckingHint => '登录页加载前先确认当前网络出口，避免在不可用的地区登录失败';

  @override
  String get webLoginRegionBlockedTitle => '当前网络出口位于中国大陆';

  @override
  String get webLoginRegionBlockedBody =>
      'Spotify 在中国大陆不可用，登录大概率会失败或被限制。请开启代理并切换到海外节点，然后重新检测。';

  @override
  String get webLoginRegionRecheck => '重新检测';

  @override
  String get webLoginRegionForceSkip => '强制跳过';

  @override
  String get webLoginRegionSkipThisRun => '本次打开跳过检测';

  @override
  String get settingsAnimDebugSection => '动画调试（临时）';

  @override
  String get settingsAnimDebugFooter => '仅本次运行有效，重启后恢复。用于定位卡顿：逐项关闭，看哪一项关掉后变流畅。';

  @override
  String get settingsAnimDebugResetAll => '全部恢复';

  @override
  String get settingsAnimDebugAllMotion => '关闭所有过渡动画';

  @override
  String get settingsAnimDebugAllMotionSubtitle => '等同系统“移除动画”：界面过渡与流动背景都会停止';

  @override
  String get settingsAnimDebugLyricsLine => '关闭歌词行对焦动画';

  @override
  String get settingsAnimDebugLyricsLineSubtitle => '行的放大、模糊、透明度渐变改为直接切换';

  @override
  String get settingsAnimDebugLyricsScroll => '关闭歌词切行滚动动画';

  @override
  String get settingsAnimDebugLyricsScrollSubtitle => '切换歌词行时列表直接跳到位置，没有位移过渡';

  @override
  String get settingsAnimDebugLyricsMask => '关闭歌词边缘渐隐遮罩';

  @override
  String get settingsAnimDebugLyricsMaskSubtitle => '去掉歌词区上下边缘的整块离屏遮罩层';

  @override
  String get settingsAnimDebugGlass => '关闭玻璃背景模糊';

  @override
  String get settingsAnimDebugGlassSubtitle => '玻璃卡片与按钮不再每帧模糊下方画面';

  @override
  String get settingsAnimDebugBackground => '关闭流动背景动画';

  @override
  String get settingsAnimDebugBackgroundSubtitle => '歌词背景停在静态画面';

  @override
  String get settingsExternalLyricsSection => '车机与状态栏歌词';

  @override
  String get settingsEqualizer => '均衡器';

  @override
  String get settingsEqualizerSubtitle => '调整各频段的音量，只对这台设备播放的声音起作用。';

  @override
  String get settingsEqualizerPreset => '预设';

  @override
  String get settingsEqualizerReset => '全部归零';

  @override
  String equalizerBand(int frequency) {
    return '$frequency 赫兹';
  }

  @override
  String get equalizerFlat => '平直';

  @override
  String get equalizerBassBoost => '低音增强';

  @override
  String get equalizerBassReducer => '低音减弱';

  @override
  String get equalizerTrebleBoost => '高音增强';

  @override
  String get equalizerTrebleReducer => '高音减弱';

  @override
  String get equalizerVocal => '人声';

  @override
  String get equalizerPop => '流行';

  @override
  String get equalizerRock => '摇滚';

  @override
  String get equalizerHipHop => '嘻哈';

  @override
  String get equalizerElectronic => '电子';

  @override
  String get equalizerJazz => '爵士';

  @override
  String get equalizerClassical => '古典';

  @override
  String get equalizerAcoustic => '不插电';

  @override
  String get equalizerCustom => '自定义';

  @override
  String get settingsBluetoothLyrics => '蓝牙歌词';

  @override
  String get settingsBluetoothLyricsSubtitle =>
      '连接蓝牙音频设备时，标题显示当前歌词行，艺人与专辑显示「歌名 - 艺人」，车机屏幕可逐句显示歌词';

  @override
  String get bluetoothLyricsOff => '关闭';

  @override
  String get bluetoothLyricsCar => '车载设备';

  @override
  String get bluetoothLyricsAll => '所有设备';

  @override
  String get settingsBluetoothLyricsTranslation => '附带译文';

  @override
  String get settingsBluetoothLyricsTranslationSubtitle => '有译文时标题显示为「原文 / 译文」';

  @override
  String get settingsBluetoothPermission => '允许识别蓝牙设备';

  @override
  String get settingsBluetoothPermissionSubtitle => '识别车载设备需要「附近的设备」权限';

  @override
  String get settingsBluetoothPermissionGrant => '授权';

  @override
  String get settingsBluetoothDevices => '已连接的蓝牙设备';

  @override
  String get settingsBluetoothDevicesEmpty => '当前没有连接蓝牙音频设备';

  @override
  String get bluetoothDeviceUnnamed => '未命名设备';

  @override
  String get bluetoothDeviceCar => '已识别为车载设备，自动显示歌词';

  @override
  String get bluetoothDeviceAll => '所有设备模式下自动显示歌词';

  @override
  String get bluetoothDeviceManual => '在此设备上也显示歌词';

  @override
  String get settingsFlymeLyrics => 'Flyme 状态栏歌词';

  @override
  String get settingsFlymeLyricsSubtitle => '播放时在魅族 Flyme 的状态栏显示当前歌词行';

  @override
  String get settingsLiveLyrics => '实时歌词通知';

  @override
  String get settingsLiveLyricsSubtitle => '播放时把正在唱的歌词显示在状态栏和锁屏上，会多出一条通知。';

  @override
  String get settingsLiveLyricsBlocked => '系统还没有允许';

  @override
  String get settingsLiveLyricsBlockedSubtitle =>
      '需要在系统设置里允许 Flutify 发送通知和实时通知。';

  @override
  String get settingsLockScreenLyricsSection => '锁屏歌词';

  @override
  String get settingsIslandLyrics => '锁屏和灵动岛歌词';

  @override
  String get settingsIslandLyricsSubtitle =>
      '播放时把正在唱的歌词显示在锁屏和灵动岛上，要在 App 打开时开始播放。App 在后台太久、系统不再接收更新时，只显示歌名。';

  @override
  String get settingsIslandLyricsBlockedSubtitle =>
      '需要在系统设置里允许 Flutify 使用实时活动。';

  @override
  String get settingsIslandLyricsTransparent => '锁屏卡片透明背景';

  @override
  String get settingsIslandLyricsTransparentSubtitle => '透出壁纸。壁纸太亮或太花时，字可能看不清。';

  @override
  String get settingsIslandLyricsProgress => '锁屏卡片进度条';

  @override
  String get settingsIslandLyricsProgressSubtitle => '关掉后，灵动岛展开时也不显示';

  @override
  String get liveLyricsChannel => '实时歌词';

  @override
  String get audioOutputTitle => '本机音频设备';

  @override
  String get audioOutputSystemDefault => '系统默认设备';

  @override
  String get audioOutputSelected => '正在输出';

  @override
  String get audioOutputSystemSwitcher => '选择输出设备';

  @override
  String get audioOutputSystemSwitcherSubtitle => '打开系统输出面板：手机扬声器、蓝牙、有线耳机';

  @override
  String get audioOutputSystemUnavailable => '此系统没有可用的输出切换面板';

  @override
  String get audioOutputWebViewNote => '当前由浏览器内核播放，暂不支持切换，使用系统默认设备';

  @override
  String playbackEngineCurrent(String engine) {
    return '当前播放引擎：$engine';
  }

  @override
  String get playbackEngineLocal => '本机播放器';

  @override
  String get playbackEngineWebView => 'WebView（浏览器内核）';

  @override
  String get playbackEngineAndroid => 'Android 原生播放';

  @override
  String get backupTitle => '歌单备份';

  @override
  String get backupFooter => '查看各帐号的已点赞歌曲和歌单，可勾选其中一部分一键导入当前帐号。';

  @override
  String get backupUnsyncedTitle => '同步本机歌单到 Spotify';

  @override
  String backupUnsyncedSubtitle(int count) {
    return '有 $count 个歌单只保存在本机，尚未写入帐号音乐库';
  }

  @override
  String get backupEnable => '启用歌单备份';

  @override
  String get backupEnableSubtitle => '自动备份本机帐号，也可通过独立 WebView 备份其他帐号的收藏歌单';

  @override
  String get backupAutoCurrent => '自动备份本机帐号';

  @override
  String get backupAutoCurrentSubtitle => '收藏变动后立即保存，不等定时备份';

  @override
  String get backupInterval => '备份频率';

  @override
  String get backupIntervalSubtitle => '最短 20 分钟，避免触发服务端限流';

  @override
  String backupIntervalMinutes(int minutes) {
    return '$minutes 分钟';
  }

  @override
  String backupIntervalHours(int hours) {
    return '$hours 小时';
  }

  @override
  String backupIntervalDays(int days) {
    return '$days 天';
  }

  @override
  String get backupAddAccount => '添加要同步歌单的帐号';

  @override
  String get backupAddAccountSubtitle =>
      '在独立 WebView 中登录 open.spotify.com，读取其收藏的歌单';

  @override
  String get backupSyncToAccount => '一键同步已备份的歌单到本帐号';

  @override
  String get backupSyncToAccountSubtitle => '把已勾选帐号的已点赞歌曲并入本帐号，歌单同步到本帐号';

  @override
  String get backupNow => '立即备份全部帐号';

  @override
  String get backupNowSubtitle => '拉取各帐号最新收藏并保存到本地';

  @override
  String backupAccountAdded(String title, String liked, String playlists) {
    return '已备份帐号「$title」（$liked，$playlists）';
  }

  @override
  String backupAccountAddFailed(String error) {
    return '添加备份帐号失败：$error';
  }

  @override
  String backupSynced(String playlists, String liked) {
    return '已同步 $playlists，并入 $liked';
  }

  @override
  String backupImporting(String playlists) {
    return '正在后台导入 $playlists…';
  }

  @override
  String backupImported(String playlists, String liked) {
    return '已导入 $playlists，并入 $liked';
  }

  @override
  String get backupSavedAll => '已保存全部帐号的收藏歌单';

  @override
  String backupSelectedHeader(int selected, int total) {
    return '已保存的歌单（已选 $selected / $total）';
  }

  @override
  String backupImportSelected(int count) {
    return '导入所选歌单（$count）';
  }

  @override
  String get backupBadgePrevious => '以前登录的帐号';

  @override
  String get backupBadgeExternal => '外部备份帐号';

  @override
  String get backupBadgeCurrent => '本帐号';

  @override
  String get backupFromThisAccount => '来自本帐号';

  @override
  String get backupPublic => '公开';

  @override
  String get backupNotPublic => '非公开';

  @override
  String get backupPublicHint => '不登录也能查看';

  @override
  String get backupNotPublicHint => '不登录查看不到';

  @override
  String backupTracksNotSaved(String songs) {
    return '$songs（未保存）';
  }

  @override
  String backupAccountTitle(String title, String badge) {
    return '$title（$badge）';
  }

  @override
  String backupAccountSubtitle(String liked, String playlists) {
    return '已保存 $liked · $playlists';
  }

  @override
  String get backupIncludeInSync => '参与一键同步';

  @override
  String get backupRemoveAccount => '移除该备份帐号';

  @override
  String get backupExitMultiSelect => '退出多选';

  @override
  String get backupPickTracksImport => '选择部分歌曲导入';

  @override
  String get backupPickTracks => '多选收藏歌曲';

  @override
  String backupDialogImportTitle(String name) {
    return '选择要导入的歌曲 · $name';
  }

  @override
  String backupDialogPickTitle(String name) {
    return '选择要收藏的歌曲 · $name';
  }

  @override
  String get backupDeselectAll => '取消全选';

  @override
  String backupSelectedCount(int selected, int total) {
    return '已选 $selected / $total 首';
  }

  @override
  String backupImportedAsPlaylist(String songs, String name) {
    return '已将所选 $songs 导入为歌单「$name」';
  }

  @override
  String backupImportAsPlaylist(int count) {
    return '导入为歌单（$count）';
  }

  @override
  String get backupImportAsPlaylistShort => '导入为本帐号歌单';

  @override
  String backupLikedMerged(String songs, int added) {
    return '已将 $songs 并入「已点赞的歌曲」（新增 $added 首）';
  }

  @override
  String backupLikedSaved(String songs, int added) {
    return '已收藏 $songs（新增 $added 首）';
  }

  @override
  String backupMergeLiked(int count) {
    return '并入已点赞歌曲（$count）';
  }

  @override
  String get backupMergeLikedShort => '并入已点赞歌曲';

  @override
  String backupSaveSelected(int count) {
    return '收藏所选歌曲（$count）';
  }

  @override
  String get backupLoginTitle => '登录要备份的 Spotify 帐号';

  @override
  String get playlistSyncTitle => '同步歌单到 Spotify';

  @override
  String get playlistSyncIntro =>
      '旧版本中收藏、新建或从备份导入的歌单只保存在本机，官方客户端和网页版看不到。勾选后写入当前帐号：他人的歌单加入音乐库，本机歌单在帐号中新建同名歌单。';

  @override
  String playlistSyncDone(int count) {
    return '同步完成：$count 个歌单已写入帐号。';
  }

  @override
  String playlistSyncPartial(int done, int failed) {
    return '同步完成：成功 $done 个，失败 $failed 个，可重试。';
  }

  @override
  String get playlistSyncAllDone => '所有歌单都已同步到 Spotify。';

  @override
  String get playlistSyncRunning => '正在同步，请勿关闭此页面…';

  @override
  String playlistSyncSelected(int count) {
    return '已选 $count 个';
  }

  @override
  String get playlistSyncStart => '开始同步';

  @override
  String playlistSyncCreate(String songs) {
    return '在帐号中新建歌单（$songs）';
  }

  @override
  String get playlistSyncAdd => '添加到音乐库';

  @override
  String get playlistSyncStateRunning => '正在同步…';

  @override
  String get playlistSyncStateDone => '已同步';

  @override
  String playlistSyncStateFailed(String error) {
    return '失败：$error';
  }

  @override
  String playlistSyncPromptTitle(int count) {
    return '有 $count 个歌单未同步到 Spotify';
  }

  @override
  String get playlistSyncPromptBody =>
      '旧版本中收藏、新建或从备份导入的歌单只保存在本机，官方客户端和网页版看不到。现在收藏 / 取消收藏会同步到帐号，之前遗留的歌单可补同步。\n\n之后也可在「设置 → 存储与备份 → 歌单备份」找到入口。';

  @override
  String get playlistSyncPromptLater => '以后再说';

  @override
  String get playlistSyncPromptGo => '去同步';

  @override
  String get playerCanvasPlay => '播放 Canvas';

  @override
  String get playerCanvasStop => '停止 Canvas';

  @override
  String playlistCount(int count) {
    return '$count 个歌单';
  }

  @override
  String likedSongCount(int count) {
    return '$count 首已点赞歌曲';
  }

  @override
  String get authErrorSessionInvalidated => '登录已失效，请重新登录';

  @override
  String get authErrorSessionExpired => '登录已过期，请重新登录';

  @override
  String get authErrorNetwork => '无法连接到 Spotify，请检查网络或代理';

  @override
  String authErrorFailed(String detail) {
    return '登录失败：$detail';
  }

  @override
  String webLoginSaveSessionFailed(String detail) {
    return '保存 Web 会话失败：$detail';
  }

  @override
  String get webLoginSessionRejected =>
      'Spotify 拒绝了这次登录（HTTP 401），请重试；反复出现多半是代理或 VPN 出口被拦截。';

  @override
  String webLoginTlsIntercepted(String detail) {
    return 'TLS 证书验证失败，无法连接 Spotify（$detail）。若有代理或安全软件在拦截 HTTPS，请为其配置公共证书，或先关闭。';
  }

  @override
  String webLoginTokenPending(String detail) {
    return 'Web token 暂未取到（$detail），稍后会自动重试';
  }

  @override
  String get webLoginPageBlank => '登录页没有显示出来。点重试再加载一次，还是不行就用右上角的「手动登录」';

  @override
  String get webLoginPreparationFailed => 'WebView Cookie 清理失败，请重试';

  @override
  String get radioFailed => '无法开始歌曲电台，请稍后重试';

  @override
  String startupFailed(String stage) {
    return '启动失败：$stage';
  }

  @override
  String startupTimeout(String stage) {
    return '$stage 这一步等得太久了。应用还在继续尝试，好了会自动进入。';
  }

  @override
  String get startupCopyHint => '请复制诊断信息反馈，然后关闭并重新打开应用。';

  @override
  String get startupCopyDiagnostics => '复制诊断信息';

  @override
  String get startupRestart => '重新启动';

  @override
  String get startupRestartHint => '可以先点「重新启动」再试一次；还不行的话，请复制诊断信息反馈。';

  @override
  String get hyperGlassPresetLarge => '通用大卡';

  @override
  String get hyperGlassPresetPurple => '着色紫';

  @override
  String get hyperGlassPresetBlue => '着色蓝';

  @override
  String get hyperGlassPresetBionic => '仿生玻璃';

  @override
  String hyperGlassPreviewHint(String name) {
    return '$name · 按住体验折射高光';
  }

  @override
  String get libraryErrorNotSignedIn => '未登录，无法同步到 Spotify 帐号';

  @override
  String libraryErrorRead(String detail) {
    return '读取失败：$detail';
  }

  @override
  String libraryErrorWrite(String detail) {
    return '同步失败：$detail';
  }

  @override
  String libraryErrorBadResponse(String detail) {
    return 'Spotify 返回的数据格式异常：$detail';
  }

  @override
  String libraryErrorPartial(String detail) {
    return '歌单已建好，但写入曲目失败：$detail';
  }

  @override
  String libraryErrorSaveToLibrary(String detail) {
    return '加入音乐库失败：$detail';
  }

  @override
  String libraryErrorCreatePlaylist(String detail) {
    return '新建歌单失败：$detail';
  }

  @override
  String libraryErrorAddNewToLibrary(String detail) {
    return '歌单已建好，但加入音乐库失败：$detail';
  }

  @override
  String backupFailed(String detail) {
    return '备份帐号失败：$detail';
  }

  @override
  String backupAccountFailed(String title, String detail) {
    return '帐号「$title」备份失败：$detail';
  }

  @override
  String get creditsFailed => '无法加载制作人员信息，请重试';

  @override
  String get lyricsShowTranslation => '译文';

  @override
  String get lyricsShowPronunciation => '发音';

  @override
  String get lyricsOptions => '歌词选项';

  @override
  String get lyricsSource => '歌词来源';

  @override
  String get lyricsSourceAuto => '自动';

  @override
  String get lyricsSourceAutoSubtitle => '按设置中的来源优先级';

  @override
  String get lyricsSourceSyllable => '逐字';

  @override
  String get lyricsSourceLine => '逐行';

  @override
  String get lyricsSourceUnsynced => '不随播放滚动';

  @override
  String get lyricsSourceNone => '没有这首歌的歌词';

  @override
  String get lyricsSourceFailed => '查找失败';

  @override
  String get lyricsSourceInUse => '正在使用';

  @override
  String get lyricsRichFeatureTitle => 'Apple Music 逐句 / 逐字歌词';

  @override
  String get lyricsRichFeatureSubtitle =>
      '按需开启逐句推进扫光、弹簧上浮、对唱排布、伴唱与多源富歌词；关闭时使用经典歌词';

  @override
  String get lyricsKaraokeTitle => '逐字卡拉 OK 与富动效';

  @override
  String get lyricsKaraokeSubtitle => '开启逐字羽化扫光、弹簧上浮、对唱左右声部与伴唱展开动效；关闭后按逐行模式显示';

  @override
  String get lyricsParticlesTitle => '逐字粒子';

  @override
  String get lyricsParticlesSubtitle => '唱到的位置由粒子聚成字，只对逐字歌词生效';

  @override
  String get lyricsParticlesOff => '关闭';

  @override
  String get lyricsParticlesKind => '粒子种类';

  @override
  String get lyricsParticlesSpecks => '光点';

  @override
  String get lyricsParticlesSnow => '雪花';

  @override
  String get lyricsParticlesStars => '星光';

  @override
  String get lyricsParticlesPetals => '花瓣';

  @override
  String get lyricsParticlesBubbles => '气泡';

  @override
  String get lyricsParticlesEmbers => '火花';

  @override
  String get lyricsParticlesSample => '唱到哪里';

  @override
  String get lyricsPreferRichTitle => '优先获取逐字富歌词';

  @override
  String get lyricsPreferRichSubtitle =>
      '当首个来源仅返回普通逐行歌词时，自动继续向 AMLL、QQ 音乐、网易云与 LRCLIB 查询逐字歌词并平滑升级';

  @override
  String get lyricsAutoPronunciationTitle => '自动显示发音与罗马音';

  @override
  String get lyricsAutoPronunciationSubtitle =>
      '当歌词包含罗马音、拼音等发音轨时默认显示，并在缺少发音时尝试从 QQ 音乐或网易云补齐';

  @override
  String get lyricsAmllMirrorTitle => 'AMLL TTML 镜像地址';

  @override
  String get lyricsAmllMirrorHint =>
      '默认：第三方镜像 amll-ttml-db.stevexmh.net，失败时改用 GitHub';

  @override
  String get lyricsAmllMirrorSubtitle =>
      '留空时曲目 ID 发往第三方镜像 amll-ttml-db.stevexmh.net（AMLL 作者在仓库说明中提供，国内更易访问），失败时改用 GitHub 原始仓库；也可填写其他镜像前缀或带 trackId 占位符的模板地址';

  @override
  String get lyricsAmllMirrorInvalid => '请输入有效的 http:// 或 https:// 地址，留空可恢复默认源';

  @override
  String get lyricsAmllMirrorReset => '恢复默认';

  @override
  String get settingsLyricsCacheTtl => '歌词智能缓存期限';

  @override
  String get settingsLyricsCacheTtlSubtitle => '默认缓存每首歌的歌词，超过设定时间未播放将自动删除';

  @override
  String settingsLyricsCacheTtlSubtitleWithCount(int count) {
    return '默认缓存每首歌的歌词，超时未播放自动删除 · 已缓存 $count 首';
  }

  @override
  String settingsLyricsCacheTtlDays(int days) {
    return '$days 天';
  }

  @override
  String get settingsLyricsCacheTtlNever => '永不';

  @override
  String settingsClearLyricsCacheCount(int count) {
    return '已缓存 $count 首歌词，清除后将重新获取';
  }

  @override
  String get onboardingSkip => '跳过';

  @override
  String get onboardingNext => '下一步';

  @override
  String get onboardingBack => '上一步';

  @override
  String get onboardingStart => '开始使用';

  @override
  String onboardingStepLabel(int current, int total) {
    return '第 $current 步，共 $total 步';
  }

  @override
  String get onboardingAppearanceTitle => '选个顺眼的外观';

  @override
  String get onboardingAppearanceBody =>
      '主题、材质和强调色随时能在设置里换。柔光玻璃是仿 HyperOS 的磨砂玻璃效果，还在测试中。';

  @override
  String get onboardingConnectTitle => 'Spotify 畅联功能';

  @override
  String get onboardingConnectBody =>
      '打开后，同一帐号的手机、电脑和音箱都能看到 Flutify，可以互相接力播放、遥控。';

  @override
  String get onboardingConnectStatus => '本机状态';

  @override
  String get onboardingConnectOnline => '已出现在其他设备的设备列表里';

  @override
  String get onboardingConnectPending => '正在加入设备列表，稍等一下';

  @override
  String get onboardingConnectOffline => '暂时连不上 Spotify，联网后会自动重试';

  @override
  String get onboardingConnectSignedOut => '登录后，本机就会出现在其他设备的设备列表里';

  @override
  String get onboardingConnectOff => '已关闭，其他设备看不到本机';

  @override
  String get onboardingPlaybackTitle => '播放';

  @override
  String get onboardingPlaybackBody => '每次打开用什么循环方式，列表放完要不要接着放相似的歌，都在这里定。';

  @override
  String get onboardingLyricsTitle => '歌词';

  @override
  String get onboardingLyricsBody =>
      'Apple Music 富歌词带逐字扫光和对唱排布，默认关着，想要可以在这里打开。歌词的对齐、字号和来源顺序也能先挑好。';

  @override
  String get onboardingDeviceTitle => '这台设备上的功能';

  @override
  String get onboardingDeviceBody => '下面这些只在这台设备上有，用不到就直接下一步。';

  @override
  String get onboardingDoneTitle => '都设好了';

  @override
  String get onboardingDoneBody => '这些随时都能在设置里改。想再走一遍引导，可以在设置的「启动」里点「入门引导」。';

  @override
  String get settingsOnboarding => '入门引导';

  @override
  String get settingsOnboardingSubtitle => '重新走一遍首次使用时的设置引导';

  @override
  String get superScreenTitle => '超级歌词';

  @override
  String get superScreenIntro => '整块屏幕只放歌词。电脑上直接全屏，手机上横过来看。';

  @override
  String get superScreenOpen => '打开超级歌词';

  @override
  String get superScreenExit => '退出超级歌词';

  @override
  String get superScreenKeepOthers => '这里收起，其他屏幕继续显示';

  @override
  String get superScreenAdjust => '调节';

  @override
  String get superScreenRotate => '把手机横过来';

  @override
  String get superScreenHelpExitRemote => '连按两下返回键退出';

  @override
  String get superScreenHelpPauseRemote => '确定键暂停';

  @override
  String get superScreenHelpSkipRemote => '左右键切歌';

  @override
  String get superScreenHelpAdjustRemote => '上下键打开调整';

  @override
  String get superScreenHelpExit => '长按，或连按两下返回键退出';

  @override
  String get superScreenHelpExitRear => '长按退出';

  @override
  String get superScreenHelpExitDesktop => '按 Esc、单击右键或长按退出';

  @override
  String get superScreenHelpPause => '双击暂停';

  @override
  String superScreenHelpPauseKeys(String keys) {
    return '双击或 $keys 暂停';
  }

  @override
  String get superScreenHelpSkip => '左划下一首，右划上一首';

  @override
  String superScreenHelpSkipKeys(String keys) {
    return '左划下一首，右划上一首，也可以按 $keys';
  }

  @override
  String get superScreenHelpAgain => '单击一下，角落会再次显示这些提示';

  @override
  String get superScreenBackAgain => '再按一次返回键退出';

  @override
  String get superScreenEnter => '进入';

  @override
  String get superScreenGuideSkip => '下次不再显示';

  @override
  String get superScreenReveal => '唱到才出现';

  @override
  String get superScreenRevealSubtitle => '还没唱到的词先不显示，下一句也一起隐藏。只对逐字歌词生效';

  @override
  String get superScreenShowGuide => '进入前显示操作说明';

  @override
  String get superScreenOpenApp => '在 Flutify 里放歌，歌词会显示在这里';

  @override
  String get superScreenMinimal => '极简';

  @override
  String get superScreenMinimalSubtitle => '只显示当前这一句，下面的内容全部隐藏';

  @override
  String get superScreenShowPrevious => '上一句';

  @override
  String get superScreenShowNext => '下一句';

  @override
  String get superScreenShowTranslation => '译文';

  @override
  String get superScreenShowTranslationSubtitle => '需要在歌词设置里打开「社区歌词翻译」';

  @override
  String get superScreenShowCover => '封面';

  @override
  String get superScreenShowTitle => '歌名和歌手';

  @override
  String get superScreenShowProgress => '进度条';

  @override
  String get superScreenShowClock => '时钟';

  @override
  String get superScreenFontScale => '字号';

  @override
  String get superScreenWeight => '字重';

  @override
  String get superScreenWeightRegular => '常规';

  @override
  String get superScreenWeightBold => '粗体';

  @override
  String get superScreenAlign => '对齐';

  @override
  String get superScreenAlignLeft => '左';

  @override
  String get superScreenAlignCenter => '居中';

  @override
  String get superScreenAlignRight => '右';

  @override
  String get superScreenTextColor => '文字颜色';

  @override
  String get superScreenTextColorWhite => '白色';

  @override
  String get superScreenTextColorCover => '封面色';

  @override
  String get superScreenTextColorAccent => '主题色';

  @override
  String get superScreenBackground => '背景';

  @override
  String get superScreenBackgroundFlow => '流动封面';

  @override
  String get superScreenBackgroundColor => '封面色';

  @override
  String get superScreenBackgroundBlack => '纯黑';

  @override
  String get superScreenDim => '背景压暗';

  @override
  String get superScreenMargin => '边距';

  @override
  String get superScreenAnimation => '换句动画';

  @override
  String get superScreenAnimationSlide => '滑动';

  @override
  String get superScreenAnimationScale => '缩放';

  @override
  String get superScreenAnimationFade => '淡入';

  @override
  String get superScreenAnimationNone => '无';

  @override
  String get superScreenLead => '歌词提前';

  @override
  String get superScreenLeadSubtitle => '正数提前，负数延后';

  @override
  String get superScreenDisplays => '其他屏幕';

  @override
  String get superScreenDisplaysSubtitle => '打开后歌词会同时显示在那块屏幕上';

  @override
  String get superScreenNoDisplays => '没有检测到其他屏幕';

  @override
  String superScreenDisplayNumber(int number) {
    return '屏幕 $number';
  }

  @override
  String get superScreenDisplayRear => '手机背屏';

  @override
  String get superScreenDisplayRefused => '系统没有允许在这块屏幕上显示';

  @override
  String get superScreenRearInset => '背屏左侧留空';

  @override
  String get superScreenRearInsetSubtitle => '避开摄像头';

  @override
  String get superScreenRearNote => '背屏要在锁屏前打开。系统把背屏切回时钟后，回到 Flutify 会自动重新显示。';

  @override
  String get superScreenReset => '恢复默认';

  @override
  String get superScreenStop => '关闭超级歌词';

  @override
  String superScreenOnDisplay(String name) {
    return '超级歌词正在「$name」上显示';
  }

  @override
  String get superScreenNewDisplayTitle => '在新屏幕上启动超级歌词？';

  @override
  String superScreenNewDisplayBody(String name) {
    return '刚接上「$name」。歌词会铺满那块屏幕，现在这块屏幕照常用。';
  }

  @override
  String get superScreenNewDisplayStart => '启动';

  @override
  String get superScreenNewDisplayNever => '以后不再询问';

  @override
  String get superScreenAskNewDisplay => '接上新屏幕时询问';

  @override
  String get superScreenAskNewDisplaySubtitle => '问要不要在那块屏幕上启动超级歌词';

  @override
  String get superScreenDisplaysDesktop =>
      '歌词只在打开的屏幕上显示，现在这块屏幕照常用，下次也直接在那边打开。退出时在那边按 Esc、单击右键或长按，或在这边再点一次电视图标。关掉开关就改回在这里全屏。';

  @override
  String get settingsOhosSection => '鸿蒙独占';

  @override
  String get settingsOhosFooter => '只显示这台设备支持的功能。';

  @override
  String get ohosHoldingHand => '智感握姿';

  @override
  String get ohosHoldingHandSubtitle => '左手拿手机时，播放按钮移到左边';

  @override
  String get ohosDesktopLyrics => '系统桌面歌词';

  @override
  String get ohosDesktopLyricsSubtitle => '歌词悬浮在其他应用上面。关掉悬浮窗后，重新打开这个开关就会再出现';

  @override
  String get ohosControlCenterLyrics => '播控中心歌词';

  @override
  String get ohosControlCenterLyricsSubtitle => '在系统的播控中心里看歌词';

  @override
  String get ohosStandLyrics => '立起来看歌词';

  @override
  String get ohosStandLyricsSubtitle => '播放时把手机立在桌上，自动打开超级歌词，拿起来就关闭';

  @override
  String get ohosContinuation => '换设备接着听';

  @override
  String get ohosContinuationSubtitle => '在同一华为帐号的平板、电脑或手机上，从当前位置接着放';

  @override
  String ohosContinued(String track) {
    return '接着播放「$track」';
  }
}

/// The translations for Chinese, using the Han script (`zh_Hant`).
class AppLocalizationsZhHant extends AppLocalizationsZh {
  AppLocalizationsZhHant() : super('zh_Hant');

  @override
  String playbackRetryWaiting(int attempt, int total, int seconds) {
    return '網路連接失敗，$seconds 秒後第 $attempt/$total 次重試';
  }

  @override
  String playbackRetryRunning(int attempt, int total) {
    return '正在重新連接，第 $attempt/$total 次重試';
  }

  @override
  String playbackRetryThrottled(int attempt, int total, int seconds) {
    return 'Spotify 暫時限流，$seconds 秒後第 $attempt/$total 次自動重試';
  }

  @override
  String get appTitle => 'Flutify';

  @override
  String get shellBack => '上一頁';

  @override
  String get shellForward => '下一頁';

  @override
  String get shellHome => '首頁';

  @override
  String get shellSearchShortcut => 'Ctrl K';

  @override
  String get shellAccountMenu => '帳戶';

  @override
  String get shellCollapseLibrary => '收合「你的音樂庫」';

  @override
  String get shellExpandLibrary => '展開「你的音樂庫」';

  @override
  String get shellPlaybackStatus => '播放狀態';

  @override
  String get shellHidePanel => '隱藏';

  @override
  String get shellAboutArtist => '關於藝人';

  @override
  String shellMonthlyFollowers(String count) {
    return '$count 位粉絲';
  }

  @override
  String get shellSignInTitle => '登入後查看你的音樂庫';

  @override
  String get shellSignInMessage => '收藏的播放清單、專輯和藝人會顯示在這裡。';

  @override
  String get shellSignIn => '登入';

  @override
  String get windowMinimize => '最小化';

  @override
  String get windowMaximize => '最大化';

  @override
  String get windowRestore => '向下還原';

  @override
  String get windowClose => '關閉';

  @override
  String get menuPlayback => '播放';

  @override
  String get menuNavigate => '瀏覽';

  @override
  String get menuEdit => '編輯';

  @override
  String get menuUndo => '復原';

  @override
  String get menuRedo => '重做';

  @override
  String get menuCut => '剪下';

  @override
  String get menuCopy => '複製';

  @override
  String get menuPaste => '貼上';

  @override
  String get menuSelectAll => '選擇全部';

  @override
  String get menuWindow => '視窗';

  @override
  String get menuSettings => '設定…';

  @override
  String get commonCancel => '取消';

  @override
  String get commonCreate => '建立';

  @override
  String get commonDone => '完成';

  @override
  String get commonClose => '關閉';

  @override
  String get commonClear => '清除';

  @override
  String get commonRemove => '移除';

  @override
  String get commonRetry => '重試';

  @override
  String get commonLoadMore => '載入更多';

  @override
  String get commonMoreOptions => '更多選項';

  @override
  String get commonShowAll => '顯示所有內容';

  @override
  String get commonSeeMore => '檢視更多';

  @override
  String get commonShowLess => '顯示較少內容';

  @override
  String get commonSettings => '設定';

  @override
  String get commonShare => '分享';

  @override
  String subtitleJoin(String first, String second) {
    return '$first · $second';
  }

  @override
  String get navHome => '首頁';

  @override
  String get navSearch => '搜尋';

  @override
  String get navLibrary => '你的音樂庫';

  @override
  String get typeTrack => '歌曲';

  @override
  String get typeArtist => '藝人';

  @override
  String get typePlaylist => '播放清單';

  @override
  String get typePodcast => 'Podcast';

  @override
  String podcastEpisodeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 集',
    );
    return '$_temp0';
  }

  @override
  String get podcastPlayed => '已播放';

  @override
  String podcastResumeFrom(String position) {
    return '播至 $position';
  }

  @override
  String get podcastEmpty => '這個節目暫時沒有單集';

  @override
  String get podcastLoadFailed => '節目載入失敗，請檢查網路後重試';

  @override
  String get typeAlbum => '專輯';

  @override
  String get typeSingle => '單曲';

  @override
  String get typeCompilation => '合輯';

  @override
  String get filterAll => '所有';

  @override
  String get filterMusic => '音樂';

  @override
  String get filterPodcasts => 'Podcast';

  @override
  String get filterSongs => '歌曲';

  @override
  String get filterArtists => '藝人';

  @override
  String get filterPlaylists => '播放清單';

  @override
  String get filterAlbums => '專輯';

  @override
  String songCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 首歌曲',
    );
    return '$_temp0';
  }

  @override
  String songCountLoaded(int count) {
    return '已載入 $count 首';
  }

  @override
  String followerCount(String count) {
    return '$count 位粉絲';
  }

  @override
  String durationHoursMinutes(int hours, int minutes) {
    return '$hours 小時 $minutes 分鐘';
  }

  @override
  String durationMinutesSeconds(int minutes, int seconds) {
    return '$minutes 分 $seconds 秒';
  }

  @override
  String countAndDuration(String count, String duration) {
    return '$count，$duration';
  }

  @override
  String get greetingMorning => '早安';

  @override
  String get greetingAfternoon => '午安';

  @override
  String get greetingEvening => '晚安';

  @override
  String get likedSongs => '已按讚的歌曲';

  @override
  String get likedSongsDescription => '你喜歡的所有歌曲都在這裡。';

  @override
  String get playlistPlayingCachedCopy => '播放清單無法重新整理，先依本機快取播放';

  @override
  String get likeAdd => '新增到已按讚的歌曲';

  @override
  String get likeRemove => '從「已按讚的歌曲」中移除';

  @override
  String get libraryAdd => '儲存至你的音樂庫';

  @override
  String get libraryRemove => '從你的音樂庫中移除';

  @override
  String get homeLoadFailedTitle => '無法載入推薦內容';

  @override
  String get homeLoadFailedMessage => '請稍後再試。';

  @override
  String get homeUpdateRequired => '推薦介面已更新，請更新 Flutify 後再試。';

  @override
  String get desktopGrantFallback => 'Desktop 授權已失效，已切換至 Web API。可在播放設定中重新授權。';

  @override
  String get desktopPlaybackActive => 'Desktop API 已啟用';

  @override
  String get desktopPlaybackDisabled => 'Desktop API 播放已關閉';

  @override
  String get desktopPlaybackSignedOut => '請先登入 Spotify';

  @override
  String get desktopPlaybackFallback => '授權已失效，目前使用 Web API';

  @override
  String get desktopPlaybackWeb => '尚未授權，目前使用 Web API';

  @override
  String get desktopPlaybackNeedsGrant => '播放尚未授權，請掃碼授權';

  @override
  String get desktopPlaybackAuthorizing => '正在授權 Desktop API…';

  @override
  String get desktopPlaybackReauthorizing => '正在重新授權 Desktop API…';

  @override
  String get desktopPlaybackRefreshing => '正在重新整理 Desktop API 權杖…';

  @override
  String get authSessionExpiredTitle => '登入已過期';

  @override
  String get authSessionExpiredMessage => '目前的登入已失效，請重新登入 Spotify。';

  @override
  String get authSignInAgain => '重新登入';

  @override
  String get homeEmptyTitle => '這裡暫時沒有內容';

  @override
  String get homeEmptyMessage => '換個篩選標籤看看，或稍後再來。';

  @override
  String get homeClearFilter => '清除篩選條件';

  @override
  String get homePodcastUnsupported => '暫不支援 Podcast，敬請期待';

  @override
  String get homeTypePodcast => 'Podcast';

  @override
  String get homeTypeEpisode => '單集';

  @override
  String get searchHint => '你想聽什麼？';

  @override
  String get searchRecent => '最近的搜尋';

  @override
  String get searchClearAll => '全部清除';

  @override
  String get searchBrowseAll => '瀏覽全部';

  @override
  String get watchFeedDiscoverTitle => '探索新內容';

  @override
  String get watchFeedBadge => '探索動態';

  @override
  String get watchFeedPaused => '已暫停，輕點繼續播放';

  @override
  String get watchFeedMute => '靜音';

  @override
  String get watchFeedUnmute => '取消靜音';

  @override
  String watchFeedMonthlyListeners(String count) {
    return '$count 位每月聽眾';
  }

  @override
  String watchFeedEntityTooltip(String name) {
    return '用短影片探索「$name」';
  }

  @override
  String get searchCategoriesFailedTitle => '無法載入分類';

  @override
  String get searchCategoriesFailedMessage => '請檢查網路連接後重試。';

  @override
  String get searchFailedTitle => '無法載入搜尋結果';

  @override
  String get searchFailedMessage => '請檢查網路連線後重試，已載入的結果會保留。';

  @override
  String searchNoResultsTitle(String query) {
    return '未找到與“$query”相關的結果';
  }

  @override
  String get searchNoResultsMessage => '請檢查拼寫，或換個關鍵詞試試。';

  @override
  String get searchFilterEmptyTitle => '該分類下暫無結果';

  @override
  String get searchFilterEmptyMessage => '換個篩選條件，查看更多結果。';

  @override
  String searchCategoryMix(String name) {
    return '$name 精選';
  }

  @override
  String searchCategoryMixDescription(String name) {
    return '精選 $name 好歌，新鮮好聽。';
  }

  @override
  String get librarySearchHint => '在「你的音樂庫」中搜尋';

  @override
  String get libraryCloseSearch => '關閉搜尋';

  @override
  String get libraryCreatePlaylist => '建立播放清單';

  @override
  String get libraryClearFilter => '清除篩選條件';

  @override
  String get librarySortRecent => '最近新增';

  @override
  String get librarySortAlphabetical => '按字母順序';

  @override
  String get libraryListView => '列表視圖';

  @override
  String get libraryGridView => '網格視圖';

  @override
  String get downloadedSongs => '已下載的歌曲';

  @override
  String get downloadsEmpty => '從歌曲的更多選單選擇「下載歌曲和歌詞」，儲存的音訊會顯示在這裡。';

  @override
  String get downloadsOnlyNote => '僅限在 Flutify 中下載的歌曲，不能加入或播放其他音訊檔案。';

  @override
  String get downloadsOnlyShort => '僅限 Flutify 下載';

  @override
  String get downloadSearch => '搜尋歌曲或藝人';

  @override
  String get songDownloading => '下載中';

  @override
  String get songDownloaded => '已下載';

  @override
  String get downloadOrderFailed => '無法儲存歌曲順序，請再試一次。';

  @override
  String get downloadRemove => '移除下載';

  @override
  String get downloadRemoveMessage => '將從裝置刪除以下音訊檔案。歌詞檔案和音樂庫收藏會保留。';

  @override
  String get downloadRemoveFailed => '無法移除下載，請檢查檔案是否正在使用。';

  @override
  String get libraryEmptyTitle => '這裡還沒有內容';

  @override
  String get libraryEmptyMessage => '收藏的播放清單、藝人和專輯會顯示在這裡。';

  @override
  String libraryNewPlaylistName(int number) {
    return '我的播放清單 #$number';
  }

  @override
  String get playlistDelete => '刪除播放清單';

  @override
  String get playlistLikedEmpty => '你按讚的歌曲會顯示在這裡。\n點按愛心圖標即可收藏歌曲。';

  @override
  String get playlistOwnEmpty => '來為你的播放清單找些歌曲吧。\n在任意歌曲的選單中選擇“新增到播放清單”。';

  @override
  String get playlistEmpty => '這個播放清單還沒有歌曲。';

  @override
  String get albumNoTracks => '這張專輯暫無可播放的曲目。';

  @override
  String albumMoreBy(String name) {
    return '$name 的更多作品';
  }

  @override
  String get artistPopular => '熱門歌曲';

  @override
  String get artistNoPopular => '暫無熱門歌曲。';

  @override
  String get artistNoAlbums => '暫無可顯示的專輯。';

  @override
  String get artistNoSongs => '暫無可顯示的歌曲。';

  @override
  String get artistDiscography => '音樂作品';

  @override
  String get artistFollow => '追蹤';

  @override
  String get artistFollowing => '追蹤中';

  @override
  String get artistLatestRelease => '最新發行';

  @override
  String get artistAlbums => '專輯';

  @override
  String get artistSingles => '單曲和 EP';

  @override
  String get artistRelated => '粉絲也喜歡';

  @override
  String get artistAbout => '簡介';

  @override
  String get artistGoToRadio => '前往藝人電台';

  @override
  String artistFeaturing(String name) {
    return '演出者 $name';
  }

  @override
  String get artistDiscoveredOn => '發掘於以下播放清單';

  @override
  String get artistRadioUnavailable => '這位藝人暫時沒有藝人電台';

  @override
  String get artistRadioFailed => '無法開始藝人電台，請稍後再試';

  @override
  String artistMonthlyListeners(String count) {
    return '$count 位每月聽眾';
  }

  @override
  String get playingFromPlaylist => '正在播放播放清單';

  @override
  String get playingFromAlbum => '正在播放專輯';

  @override
  String get playingFromArtist => '正在播放藝人';

  @override
  String get playingFromSearch => '正在播放搜尋結果';

  @override
  String get playingFromLibrary => '正在播放音樂庫';

  @override
  String get playingSong => '正在播放歌曲';

  @override
  String get playingFromPodcast => '正在播放 Podcast';

  @override
  String get playingFromRadio => '正在播放電台';

  @override
  String get playingFromQueue => '正在播放佇列';

  @override
  String get playingFromFeed => '正在播放探索動態';

  @override
  String get playingAutoplay => '為你推薦';

  @override
  String get nowPlaying => '現正播放';

  @override
  String get openNowPlaying => '打開正在播放';

  @override
  String get playerNothingPlayingTitle => '當前沒有播放內容';

  @override
  String get playerNothingPlayingMessage => '選擇一首歌曲、專輯或播放清單，開始收聽吧。';

  @override
  String get playerIdleHint => '暫無播放 — 挑點音樂來聽吧';

  @override
  String get playerThisDevice => '正在本裝置上收聽';

  @override
  String get playerShuffleOn => '啟用隨機播放';

  @override
  String get playerShuffleOff => '停用隨機播放';

  @override
  String get playerRepeatOn => '啟用重複播放';

  @override
  String get playerRepeatOneOn => '啟用單首重複播放';

  @override
  String get playerRepeatOff => '停用重複播放';

  @override
  String get playerNext => '下一首';

  @override
  String get playerPrevious => '上一首';

  @override
  String get playerMute => '靜音';

  @override
  String get playerUnmute => '取消靜音';

  @override
  String get playerLyricsFullscreen => '全螢幕歌詞';

  @override
  String get playerSwipeHint => '左右滑動封面切換歌曲';

  @override
  String get playbackErrorSignIn => '登入後才能播放';

  @override
  String get playbackErrorWebSignIn => '全曲播放需要先完成 Web 登入';

  @override
  String get webLoginAction => 'Web 登入';

  @override
  String get webLoginSuccess => 'Web 登入成功，全曲播放已就緒';

  @override
  String playbackErrorUnavailable(String track) {
    return '「$track」暫時無法播放';
  }

  @override
  String playbackErrorSkipped(String track) {
    return '「$track」暫時無法播放，已跳過';
  }

  @override
  String playbackErrorNetwork(String track) {
    return '「$track」載入失敗，請檢查網路';
  }

  @override
  String playbackErrorThrottled(String track) {
    return 'Spotify 暫時限流，「$track」沒能播放，請過幾分鐘再試';
  }

  @override
  String playbackErrorLicenseRefused(String track) {
    return 'Spotify 拒絕了「$track」的播放授權，請更換網路或重新登入後再試';
  }

  @override
  String playbackErrorWebViewOutdated(String version) {
    return '歌曲無法播放，很可能是 WebView2 太舊（$version）。更新後重新啟動 Flutify 再試';
  }

  @override
  String get playbackErrorWebViewUpdate => '更新 WebView2';

  @override
  String get playbackErrorRegionBlocked => '目前網路出口位於中國大陸，Spotify 無法播放。請切換節點後重試';

  @override
  String get regionCheckSectionTitle => '網路地區偵測';

  @override
  String get regionCheckSectionSubtitle => '登入與播放前先確認網路出口，偵測到中國大陸就停止列表';

  @override
  String get regionCheckEnabled => '啟用區域偵測';

  @override
  String get regionCheckEnabledHint => '關閉後不再發起任何偵測，也不攔截登入與播放';

  @override
  String get regionCheckOnNetworkChange => '網路變動時自動複查';

  @override
  String get regionCheckOnNetworkChangeHint =>
      '切換 Wi-Fi / 代理後重新偵測；關閉則只在起播時沿用上次結果';

  @override
  String get regionCheckSkipThisRun => '本次開啟跳過偵測';

  @override
  String get regionCheckSkipThisRunHint => '只在本次執行生效，下次啟動恢復偵測';

  @override
  String get playbackErrorRegionSkipAction => '跳過本次';

  @override
  String playbackErrorWidevine(String track) {
    return '「$track」無法解密播放：此裝置缺少 Widevine 組件';
  }

  @override
  String playbackErrorFairPlay(String track) {
    return '無法解密「$track」：此裝置無法建立 FairPlay 工作階段';
  }

  @override
  String playbackErrorAutoPaused(int count) {
    return '連續 $count 首無法播放，已暫停';
  }

  @override
  String get detailSignInRequired => '登入後即可查看這裡的內容';

  @override
  String get detailLoadFailed => '暫時無法載入，請檢查網路後重試';

  @override
  String get queueTitle => '佇列';

  @override
  String get queueNextInQueue => '佇列中下一首';

  @override
  String get queueClear => '清除佇列';

  @override
  String get queueNextUp => '接下來播放';

  @override
  String queueNextFrom(String name) {
    return '接下來播放：$name';
  }

  @override
  String get queueEmpty => '佇列中暫無待播歌曲';

  @override
  String get lyricsTitle => '歌詞';

  @override
  String get lyricsNotPlaying => '未在播放';

  @override
  String get lyricsNothingPlayingMessage => '播放一首歌曲，即可在這裡查看歌詞。';

  @override
  String get lyricsUnavailableTitle => '暫無歌詞';

  @override
  String get lyricsUnavailableMessage => '這首歌還沒有歌詞。\n盡情享受音樂吧！';

  @override
  String get lyricsUnsynced => '這些歌詞尚未與歌曲同步。';

  @override
  String get lyricsFromLrclib => '歌詞來自 LRCLIB';

  @override
  String get lyricsFromQqMusic => '歌詞來自 QQ 音樂';

  @override
  String get lyricsFromNetease => '歌詞來自網易雲音樂';

  @override
  String get lyricsFromAmllTtml => '歌詞來自 AMLL TTML';

  @override
  String get lyricsFromSpotify => '歌詞來自 Spotify';

  @override
  String get lyricsImmersive => '沉浸式歌詞';

  @override
  String get lyricsExpand => '放大歌詞';

  @override
  String get lyricsCollapse => '收起歌詞';

  @override
  String get lyricsExitImmersive => '退出全螢幕歌詞（Esc）';

  @override
  String get lyricsFillScreen => '鋪滿整個螢幕（F11）';

  @override
  String get lyricsFillWindow => '只鋪滿視窗（F11）';

  @override
  String get lyricsPinControls => '固定控制區（不自動收起）';

  @override
  String get lyricsUnpinControls => '取消固定控制區';

  @override
  String get deviceConnectTitle => '連接至裝置';

  @override
  String get deviceConnectShort => '暢聯';

  @override
  String get deviceConnectDescription =>
      '透過 Spotify Connect，可在電腦、手機或智慧型喇叭上無縫播放。';

  @override
  String get deviceCurrent => '當前收聽裝置';

  @override
  String get deviceSpotifyConnect => 'Spotify Connect';

  @override
  String get connectThisDevice => '此裝置';

  @override
  String get connectTakeOver => '在此裝置繼續播放';

  @override
  String connectPlayingOn(String device) {
    return '正在 $device 上播放';
  }

  @override
  String get connectOtherDevices => '選擇其他裝置';

  @override
  String get connectNoDevices => '找不到其他裝置';

  @override
  String get connectNoDevicesHint => '在手機、電腦或音箱上打開 Spotify，并登入同一帳戶';

  @override
  String get connectUnavailable => '使用桌面版方式登入後，即可遙控其他裝置上的 Spotify';

  @override
  String get connectConnecting => '正在連接 Spotify Connect…';

  @override
  String get connectOffline => '連接已斷開，正在重試…';

  @override
  String get connectSameNetwork => '同一網路';

  @override
  String get connectCommandFailed => '操作未成功：免費帳戶可能不支援遠程執行此操作';

  @override
  String connectVolumeUnsupported(String device) {
    return '$device 不支援遠程調節音量';
  }

  @override
  String get connectVolume => '裝置音量';

  @override
  String get trackAddToPlaylist => '新增至播放清單';

  @override
  String get trackAddToQueue => '新增至佇列';

  @override
  String get trackGoToAlbum => '前往專輯';

  @override
  String get trackGoToRadio => '前往歌曲電台';

  @override
  String get trackViewCredits => '查看製作人員名單';

  @override
  String get creditsTitle => '制作人員';

  @override
  String get creditsSources => '來源';

  @override
  String get creditsEmpty => '這首歌暫時沒有制作人員資訊';

  @override
  String get radioUnavailable => '這首歌暫時沒有歌曲電臺';

  @override
  String trackGoToArtist(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '前往藝人頁面',
    );
    return '$_temp0';
  }

  @override
  String get trackNewPlaylist => '建立新清單';

  @override
  String get trackQuickAdd => '新增';

  @override
  String get trackQuickLike => '讚';

  @override
  String get trackQuickLiked => '已按讚';

  @override
  String get toastLikeAdded => '已新增到已按讚的歌曲';

  @override
  String get toastLikeRemoved => '已從已按讚的歌曲中移除';

  @override
  String get toastAddedToQueue => '新增至佇列';

  @override
  String get shareCopyLink => '複製連結';

  @override
  String get shareCopyUri => '復制 URI';

  @override
  String get shareOpenWeb => '網頁打開';

  @override
  String get shareCopied => '已復制';

  @override
  String get shareEmbedTitle => '嵌入';

  @override
  String get shareEmbedSubtitle => '粘貼到網頁 HTML 中，即可展示 Spotify 播放器';

  @override
  String get shareEmbedStandard => '標準';

  @override
  String get shareEmbedCompact => '緊密';

  @override
  String get shareEmbedDark => '深色';

  @override
  String get shareEmbedCopy => '復制代碼';

  @override
  String get shareEmbedUnavailable => '此裝置的系統 WebView 暫不可用，仍可復制下方嵌入代碼。';

  @override
  String get shareEmbedFailed => 'Spotify 嵌入播放器載入失敗，請檢查網路後重試。';

  @override
  String toastAddedTo(String name) {
    return '已新增到「$name」';
  }

  @override
  String toastAddToPlaylistFailed(String name) {
    return '新增到「$name」失敗，請稍後再試';
  }

  @override
  String toastAlreadyIn(String name) {
    return '「$name」中已有這首歌';
  }

  @override
  String get createPlaylistTitle => '為播放清單命名';

  @override
  String get createPlaylistHint => '播放清單名稱';

  @override
  String get createPlaylistDefaultName => '我的播放清單';

  @override
  String get settingsAppearanceSection => '外觀';

  @override
  String get settingsThemeMode => '主題';

  @override
  String get settingsThemeSystem => '跟隨系統';

  @override
  String get settingsThemeLight => '淺色';

  @override
  String get settingsThemeDark => '深色';

  @override
  String get settingsPureBlack => '純黑背景';

  @override
  String get settingsPureBlackSubtitle => '深色模式下使用純黑底色，OLED 螢幕更省電';

  @override
  String get settingsAccentSection => '強調色';

  @override
  String get settingsAccentCustom => '自訂顏色';

  @override
  String get settingsDynamicAccent => '跟隨封面取色';

  @override
  String get settingsDynamicAccentSubtitle => '強調色隨正在播放的專輯封面變化';

  @override
  String get settingsGlassSection => '材質';

  @override
  String get settingsGlassPreview => '玻璃預覽';

  @override
  String get settingsGlassBlur => '模糊強度';

  @override
  String get settingsGlassOpacity => '不透明度';

  @override
  String get settingsGlassMaterial => '材質';

  @override
  String get settingsGlassMaterialLiquid => 'MD3E';

  @override
  String get settingsGlassMaterialNative => '原生液態玻璃';

  @override
  String get settingsNativeGlassNote =>
      'iOS 26 及以上使用系統液態玻璃，舊版本使用系統毛玻璃效果。省電模式下會停用原生玻璃。';

  @override
  String get settingsImmersiveGlassNote =>
      '底欄、選單、確認對話框和提示由鴻蒙系統繪製，帶有沉浸光感材質，其餘介面使用上面選的材質。';

  @override
  String get settingsImmersiveGlassPowerSaving =>
      '省電模式已開啟，沉浸光感暫停，底欄、選單、確認對話框和提示也使用上面選的材質。';

  @override
  String get settingsImmersiveGlassUnsupported =>
      '目前的系統或裝置沒有沉浸光感材質（需要 HarmonyOS 7.0 及以上），底欄、選單、確認對話框和提示也使用上面選的材質。';

  @override
  String get settingsGlassMaterialHyper => '柔光玻璃（Beta）';

  @override
  String get settingsHyperGlassPreview => '柔光玻璃';

  @override
  String get settingsHyperBlurPreview => '模糊';

  @override
  String get settingsHyperGlassNote =>
      '柔光玻璃（Beta）：選單、彈窗、底部彈層、提示、底欄和播放頁都換成 HyperOS 材質。啟動後會在背景編譯著色器。';

  @override
  String get settingsTextShapeSection => '文字與形狀';

  @override
  String get settingsUiScale => '介面大小';

  @override
  String get settingsUiScaleAuto => '自動調整介面大小';

  @override
  String get settingsUiScaleAutoSubtitle => '依螢幕大小和系統縮放決定，拖曳上方的滑桿會改為手動';

  @override
  String get settingsFontScale => '字號';

  @override
  String get settingsFontPreview => '夜空中最亮的星';

  @override
  String get settingsCornerStyle => '圓角';

  @override
  String get settingsCornerRounded => '圓潤';

  @override
  String get settingsCornerStandard => '標準';

  @override
  String get settingsCornerSquare => '方正';

  @override
  String get settingsPlaybackSection => '播放';

  @override
  String get settingsAutoplay => '自動播放';

  @override
  String get settingsAutoplaySubtitle => '清單播完後自動播放相似的歌曲';

  @override
  String get settingsGestureSection => '滑動手勢';

  @override
  String get settingsCategoryAccount => '帳戶與連線';

  @override
  String get settingsCategoryPlayback => '播放與歌詞';

  @override
  String get settingsCategoryAppearance => '外觀與語言';

  @override
  String get settingsCategoryStorage => '儲存與備份';

  @override
  String get settingsCategoryStartup => '啟動與快捷鍵';

  @override
  String get settingsCategoryAbout => '應用程式資訊';

  @override
  String get settingsSmartPrevious => '智慧上一首';

  @override
  String get settingsSmartPreviousSubtitle =>
      '播放不到 3.5 秒時點「上一首」切到上一首，否則從頭播放這首歌';

  @override
  String get settingsSwipePlayNext => '右滑下一首播放';

  @override
  String get settingsSwipePlayNextSubtitle => '在播放清單和專輯中向右滑動歌曲，排到下一首播放';

  @override
  String get settingsSwipeLibrary => '左滑加入資料庫';

  @override
  String get settingsSwipeLibrarySubtitle =>
      '在播放清單和專輯中向左滑動歌曲，新增到或移出 Spotify 已按讚的歌曲';

  @override
  String get settingsLyricsKeepAwake => '歌詞介面恆亮';

  @override
  String get settingsLyricsKeepAwakeSubtitle =>
      '打開歌詞時螢幕不會自動關閉。OLED 螢幕長時間顯示同一畫面可能烙印';

  @override
  String get settingsLyricsKeepAwakeWarningTitle => '要開啟歌詞介面恆亮嗎？';

  @override
  String get settingsLyricsKeepAwakeWarningMessage =>
      '打開歌詞期間螢幕會一直亮著、不會自動關閉，耗電也會增加。\n\nOLED / AMOLED 螢幕長時間顯示同一畫面（例如歌詞背景、按鈕）可能留下殘影，也就是烙印。不用時請關閉歌詞介面或鎖定螢幕。';

  @override
  String get settingsLyricsKeepAwakeEnable => '仍要開啟';

  @override
  String get settingsLyricsRhythm => '歌詞背景隨節奏律動';

  @override
  String get settingsLyricsRhythmSubtitle =>
      '播放時每一拍都會在歌詞背景的不同位置亮起封面顏色的光，並帶著畫面轉動，暫停時回到原本的自由流動';

  @override
  String get toastPlayNext => '下一首播放';

  @override
  String get settingsPauseAfterFailures => '連續無法播放時暫停';

  @override
  String settingsPauseAfterFailuresSubtitle(int count) {
    return '連續 $count 首無法播放就停下，不再繼續自動跳過';
  }

  @override
  String get settingsMotionSection => '動效';

  @override
  String get settingsCollapseMiniPlayer => '上滑時縮小音樂列';

  @override
  String get settingsCollapseMiniPlayerSubtitle =>
      '上滑瀏覽頁面時收合底列。回到頂端或輕點左側按鈕即可展開。';

  @override
  String get settingsReduceMotion => '減弱動效';

  @override
  String get settingsReduceMotionSubtitle => '關閉流動背景、過渡與懸停等裝飾性動畫';

  @override
  String get settingsIncreaseContrast => '增加對比度';

  @override
  String get settingsIncreaseContrastSubtitle => '提高前景和背景的顏色對比。打開後專輯頁不再使用封面顏色。';

  @override
  String get settingsPowerSaving => '省電模式';

  @override
  String get settingsPowerSavingSubtitle => '玻璃改用磨砂底、歌詞頁背景不再流動；歌詞捲動與動效全部保留';

  @override
  String get settingsFrameRate => '幀率上限';

  @override
  String get settingsFrameRateSubtitle => '降低可明顯減少 GPU 佔用，動畫速度不變';

  @override
  String get settingsFrameRateFollow => '跟隨螢幕';

  @override
  String get settingsFrameRateCustom => '自訂';

  @override
  String settingsFrameRateValue(int fps) {
    return '$fps fps';
  }

  @override
  String get settingsResetAppearance => '恢復預設外觀';

  @override
  String get settingsCustomColorTitle => '自訂強調色';

  @override
  String get settingsHue => '色相';

  @override
  String get settingsSaturation => '飽和度';

  @override
  String get settingsBrightness => '亮度';

  @override
  String get settingsLanguageSection => '語言';

  @override
  String get settingsLanguage => '界面語言';

  @override
  String get settingsLanguageSubtitle => '同時影響首頁推薦等由 Spotify 提供的文案';

  @override
  String get settingsLanguageSystem => '跟隨系統';

  @override
  String get settingsLanguageZh => '简体中文';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsStorageSection => '儲存空間';

  @override
  String get settingsAudioCache => '音訊快取';

  @override
  String settingsAudioCacheUsage(String used, String limit) {
    return '已用 $used，上限 $limit';
  }

  @override
  String get settingsAudioCacheCalculating => '正在計算…';

  @override
  String get settingsAudioCacheLimit => '快取上限';

  @override
  String get settingsAudioCacheLimitSubtitle => '超出後自動刪除最久沒播放的歌曲';

  @override
  String get settingsClearAudioCache => '清除音訊快取';

  @override
  String get settingsClearAudioCacheTitle => '清除音訊快取？';

  @override
  String get settingsClearAudioCacheMessage =>
      '將清除播放快取，之後播放時會重新載入。正在播放的歌曲和「已下載的歌曲」中的音訊會保留。';

  @override
  String settingsAudioCacheCleared(String size) {
    return '已釋放 $size';
  }

  @override
  String get settingsLyricsSection => '歌詞';

  @override
  String get settingsLyricsFocusPosition => '目前歌詞行位置';

  @override
  String get settingsLyricsFocusPositionSubtitle =>
      '調整目前歌詞在可見歌詞區域中的高度，數值越大越靠下。';

  @override
  String get lyricsTranslationFromNetease => '譯詞來自網易雲音樂社群';

  @override
  String get lyricsTranslationFromQqMusic => '譯詞來自 QQ 音樂';

  @override
  String get lyricsTranslationFromAmllTtml => '譯詞來自 AMLL TTML';

  @override
  String get settingsLyricsSize => '歌詞字號';

  @override
  String get settingsLyricsAlign => '對齊方式';

  @override
  String get settingsLyricsAlignLeft => '左對齊';

  @override
  String get settingsLyricsAlignCenter => '居中';

  @override
  String get settingsLyricsImmersiveScreen => '全螢幕歌詞鋪滿整個螢幕';

  @override
  String get settingsLyricsImmersiveScreenSubtitle =>
      '關閉時只鋪滿視窗；在全螢幕歌詞裡按 F11 也能切換';

  @override
  String get settingsLyricsFallback => '補全歌詞';

  @override
  String get settingsLyricsFallbackSubtitle =>
      'Spotify 沒有逐行同步歌詞時，從 LRCLIB 開放歌詞庫補全，并按原唱語言挑選';

  @override
  String get settingsLyricsSourceOrder => '歌詞來源優先順序';

  @override
  String get settingsLyricsSourceOrderSubtitle =>
      '拖曳右側把手調整順序，越靠前越優先。原文與中文譯詞都依此順序在各來源之間查找。';

  @override
  String get settingsLyricsSourceAmllTtml => 'AMLL TTML';

  @override
  String get settingsLyricsSourceSpotify => 'Spotify';

  @override
  String get settingsLyricsSourceQqMusic => 'QQ 音樂';

  @override
  String get settingsLyricsSourceNetease => '網易雲音樂';

  @override
  String get settingsLyricsSourceLrclib => 'LRCLIB';

  @override
  String get settingsLyricsSourceRoleAmllTtml => '逐字歌詞、譯文與發音';

  @override
  String get settingsLyricsSourceRoleSpotify => '原文，內建譯文';

  @override
  String get settingsLyricsSourceRoleLrclib => '原文與譯文';

  @override
  String get settingsLyricsSourceRoleCommunity => '逐字歌詞、中文譯詞與發音';

  @override
  String get settingsLyricsSourceDisabled => '已在「補全歌詞」中關閉';

  @override
  String get settingsLyricsSourceDrag => '拖曳即可重新排序';

  @override
  String get settingsLyricsBilingual => '社群歌詞翻譯';

  @override
  String get settingsLyricsBilingualSubtitle =>
      '載入歌詞時預先取得中文譯詞，依序查 QQ 音樂、網易雲，啟用補全時最後查 LRCLIB，工作列歌詞同樣使用。關閉後仍可手動或自動查詢；會向查詢來源傳送曲名與歌手。';

  @override
  String get settingsTaskbarLyricsSection => '工作列歌詞';

  @override
  String get settingsTaskbarLyrics => '在工作列顯示歌詞';

  @override
  String get settingsTaskbarLyricsSubtitle =>
      '工作列圖標居中時顯示在左側，居左時顯示在系統托盤左邊；工作列豎向時自動停用。懸停顯示播放控制，點按打開 Flutify，右鍵重新獲取歌詞';

  @override
  String get settingsTaskbarLyricsColor => '文字顏色';

  @override
  String get settingsTaskbarLyricsCustomColor => '自訂顏色';

  @override
  String get settingsTaskbarLyricsChangeColor => '變更';

  @override
  String get settingsTaskbarLyricsOpacity => '不透明度';

  @override
  String get settingsTaskbarLyricsFontSize => '字號';

  @override
  String get settingsTaskbarLyricsOffset => '左右位置';

  @override
  String get settingsTaskbarLyricsOffsetSubtitle =>
      '往左右移動。歌詞會自動避開圖示，空間不足時變窄，再不足就縮成小圖示';

  @override
  String get settingsHomeWidgetsSection => '桌面小工具';

  @override
  String get settingsHomeWidgetsSubtitle =>
      '在澎湃 OS 小工具列表底部的「安卓小工具」分區找到 Flutify，也可點「新增」直接放到桌面，長按可調整大小';

  @override
  String get homeWidgetNowPlaying => '「現正播放」列';

  @override
  String get homeWidgetNowPlayingDesc => '細長橫條，封面、歌名與上一首 / 播放 / 下一首；預設 4×1';

  @override
  String get homeWidgetAlbumCard => '專輯卡片';

  @override
  String get homeWidgetAlbumCardDesc => '大封面，背景隨封面取色；預設 4×2';

  @override
  String get homeWidgetCover => '方形封面';

  @override
  String get homeWidgetCoverDesc => '封面滿版鋪底，附播放鍵；預設 2×2';

  @override
  String get homeWidgetUpNext => '待播清單';

  @override
  String get homeWidgetUpNextDesc => '目前曲目與接下來播放，點一列直接播放；預設 4×3';

  @override
  String get homeWidgetAdd => '新增';

  @override
  String get settingsHomeCardsSection => '桌面卡片';

  @override
  String get settingsHomeCardsSubtitle =>
      '點「新增」開啟系統的卡片頁面放到桌面，也可以長按桌面在服務卡片裡找到 Flutify。HarmonyOS 6.0 起，長按卡片可調整大小';

  @override
  String get homeCardNowPlayingDesc => '細長橫條，封面與播放 / 下一首；放大後有歌名和上一首；預設 1×2';

  @override
  String get homeCardAlbumCardDesc => '大封面，背景隨封面取色；預設 2×4';

  @override
  String get homeCardUpNextDesc => '目前曲目與接下來播放，點一列直接播放；預設 4×4';

  @override
  String get homeWidgetPinUnsupported => '目前的桌面不支援從應用程式內新增，請長按桌面在小工具列表裡新增';

  @override
  String get settingsCopyLog => '復制診斷日志';

  @override
  String get settingsCopyLogSubtitle => '反饋問題時粘貼給開發者；日志只含運行記錄，不含密碼';

  @override
  String get settingsCopyLogDone => '日志已復制到剪貼簿';

  @override
  String get settingsCopyLogEmpty => '暫無日志';

  @override
  String get settingsExportLog => '匯出診斷日誌';

  @override
  String get settingsExportLogSubtitle => '將完整執行日誌儲存為 .log 或 .txt 檔案';

  @override
  String get settingsExportLogFormat => '選擇匯出格式';

  @override
  String settingsExportLogDone(String path) {
    return '日誌已匯出：$path';
  }

  @override
  String get settingsExportLogFailed => '匯出日誌失敗';

  @override
  String get taskbarLyricsColorAuto => '自動';

  @override
  String get taskbarLyricsColorWhite => '白色';

  @override
  String get taskbarLyricsColorBlack => '黑色';

  @override
  String get taskbarLyricsColorAccent => '強調色';

  @override
  String get taskbarLyricsColorCustom => '自訂';

  @override
  String get taskbarLyricsMenuOpen => '打開 Flutify';

  @override
  String get taskbarLyricsMenuRefetch => '重新獲取歌詞';

  @override
  String get taskbarLyricsMenuDisable => '關閉工作列歌詞';

  @override
  String get taskbarLyricsPreviewLine1 => '歌詞會在這裡隨歌聲滾動';

  @override
  String get taskbarLyricsPreviewLine2 => '懸停即可切歌、暫停';

  @override
  String get taskbarLyricsPreviewLine3 => '顏色與不透明度即時生效';

  @override
  String get settingsOff => '關';

  @override
  String get settingsNormalize => '音量均衡';

  @override
  String get settingsNormalizeSubtitle => '按 Spotify 提供的響度資料，把偏響的歌調低到一致的音量';

  @override
  String get settingsVolumeGain => '音量增益';

  @override
  String get settingsVolumeGainSubtitle => '戴耳機覺得整體太響時打開，可以把輸出音量整體調低';

  @override
  String get settingsVolumeGainAmount => '增益大小';

  @override
  String settingsDecibels(String value) {
    return '$value dB';
  }

  @override
  String get settingsFade => '歌曲間淡入淡出';

  @override
  String get settingsFadeSubtitle => '結尾逐漸淡出，下一首淡入';

  @override
  String settingsSeconds(int count) {
    return '$count 秒';
  }

  @override
  String get settingsStartupSection => '啟動';

  @override
  String get settingsStartPage => '啟動時打開';

  @override
  String get settingsStartPageHome => '首頁';

  @override
  String get settingsStartPageLibrary => '音樂庫';

  @override
  String get settingsStartPageLast => '上次位置';

  @override
  String get settingsDefaultRepeat => '預設循環方式';

  @override
  String get settingsDefaultRepeatSubtitle => '切換播放清單、專輯等播放列表時預設生效的循環方式';

  @override
  String get settingsRepeatOff => '不循環';

  @override
  String get settingsRepeatList => '列表循環';

  @override
  String get settingsRepeatTrack => '單曲循環';

  @override
  String get settingsRememberWindow => '記住視窗大小和位置';

  @override
  String get settingsRememberWindowSubtitle => '下次啟動時還原；顯示器變化導致視窗不可見時回到螢幕中央';

  @override
  String get settingsSpotifyLinks => '用 Flutify 開啟 Spotify 連結';

  @override
  String get settingsSpotifyLinksSubtitle =>
      '在瀏覽器或其他程式中點開 spotify: 連結時直接在 Flutify 中播放';

  @override
  String settingsSpotifyLinksOther(String app) {
    return '目前由 $app 開啟';
  }

  @override
  String get settingsSpotifyLinksSystem =>
      'Windows「預設應用程式」已為 spotify: 連結選擇其他程式，請在系統設定中改為 Flutify';

  @override
  String get settingsConnectSection => 'Spotify Connect';

  @override
  String get settingsConnectEnabled => '啟用 Spotify Connect';

  @override
  String get settingsConnectEnabledSubtitle => '顯示并遙控同一帳戶在其他裝置上的播放';

  @override
  String get settingsConnectDeviceName => '裝置名稱';

  @override
  String get settingsConnectDeviceNameSubtitle => '其他裝置的裝置列表裡顯示的名字，留空使用預設名';

  @override
  String get settingsConnectUseDeviceName => '使用裝置名稱';

  @override
  String get settingsConnectReportOnLaunch => '啟動時同步播放狀態';

  @override
  String get settingsConnectReportOnLaunchSubtitle =>
      '打開 Flutify 後即使未播放，也讓其他裝置看到目前歌曲（會接管閒置的播放工作階段）';

  @override
  String get settingsRemoteLyricsLead => '遠程歌詞提前';

  @override
  String get settingsRemoteLyricsLeadSubtitle => '其他裝置上播放時，歌詞比演唱慢就調大，快就調小';

  @override
  String get settingsNetworkSection => '網路';

  @override
  String get settingsProxy => '代理';

  @override
  String get settingsProxySystem => '系統代理';

  @override
  String get settingsProxyNone => '不使用';

  @override
  String get settingsProxyManual => '手動';

  @override
  String settingsProxySystemDetected(String endpoint) {
    return '當前系統代理：$endpoint';
  }

  @override
  String get settingsProxySystemEmpty => '系統未設定代理，直接連接';

  @override
  String get settingsProxySystemAuto => '系統使用自動代理設定（PAC / 自動偵測）';

  @override
  String get settingsProxyNoneSubtitle => '所有請求直接連接，不經過代理';

  @override
  String get settingsProxyManualSubtitle => '填寫 HTTP 代理的地址與端口';

  @override
  String get settingsProxyServer => '代理伺服器';

  @override
  String get settingsProxyHostHint => '127.0.0.1';

  @override
  String get settingsProxyPortHint => '端口';

  @override
  String get settingsProxyInvalid => '請填寫有效的地址和 1–65535 之間的端口';

  @override
  String get settingsProxyAuth => '代理驗證（選填）';

  @override
  String get settingsProxyUsernameHint => '使用者名稱';

  @override
  String get settingsProxyPasswordHint => '密碼';

  @override
  String get settingsProxyUsernameInvalid =>
      '使用者名稱不能包含冒號（:），否則會被當作使用者名稱與密碼的分隔符，導致驗證失敗';

  @override
  String get settingsProxyAuthIncomplete => 'HTTPS 可只填寫其中一項；HTTP 代理驗證需要同時填寫兩項';

  @override
  String get settingsProxyTest => '測試連接';

  @override
  String get settingsProxyTesting => '正在連接 Spotify…';

  @override
  String settingsProxyTestOk(int ms) {
    return '連接正常，用時 $ms 毫秒';
  }

  @override
  String settingsProxyTestFailed(String error) {
    return '連接失敗：$error';
  }

  @override
  String get settingsProxyFootnote =>
      '僅支援 HTTP 代理（Clash、v2rayN 的混合埠即可）。手動代理可填使用者名稱 / 密碼，適合帶驗證的自建反代；登入頁始終跟隨系統代理。';

  @override
  String get settingsPrivacySection => '隱私';

  @override
  String get settingsClearSearchHistory => '清除搜尋記錄';

  @override
  String settingsSearchHistoryCount(int count) {
    return '$count 條記錄';
  }

  @override
  String get settingsSearchHistoryEmpty => '沒有搜尋記錄';

  @override
  String get settingsClearLyricsCache => '清除歌詞快取';

  @override
  String get settingsClearLyricsCacheSubtitle => '清除後重新從 Spotify 獲取歌詞';

  @override
  String get settingsCleared => '已清除';

  @override
  String get settingsAboutSection => '關於';

  @override
  String get settingsVersion => '版本';

  @override
  String get shortcutEditHint => '點擊鍵帽修改，按下新的組合鍵儲存；Esc 取消，Backspace 清除。';

  @override
  String get shortcutPressKeys => '請按下組合鍵…';

  @override
  String get shortcutNone => '未設定';

  @override
  String get shortcutNeedsModifier => '需要包含 Ctrl、Alt 或 Win，功能鍵（F1~F24）除外。';

  @override
  String get shortcutUnsupportedKey => '系統不支援將這個按鍵註冊為全域快速鍵，請換一個。';

  @override
  String shortcutConflict(String action) {
    return '已被「$action」占用。';
  }

  @override
  String get shortcutGlobalSection => '全域快速鍵';

  @override
  String get shortcutGlobalHint => '視窗不在前景時也能控制播放。';

  @override
  String shortcutGlobalFailed(String actions) {
    return '以下全域快速鍵註冊失敗，可能被其他軟體占用：$actions';
  }

  @override
  String get shortcutResetAll => '恢復預設';

  @override
  String get settingsCloseToTray => '關閉時最小化到系統匣';

  @override
  String get settingsCloseToTraySubtitle => '關閉視窗後繼續在系統匣執行，音樂不中斷。';

  @override
  String get settingsPlatformSection => '系統整合';

  @override
  String get settingsMediaControls => '系統媒體控制';

  @override
  String get settingsMediaControlsSubtitle => '在桌面的媒體卡片上顯示歌曲，也能用鍵盤媒體鍵和耳機按鍵控制。';

  @override
  String get settingsJumpList => '工作列右鍵選單';

  @override
  String get settingsJumpListSubtitle =>
      '在工作列的 Flutify 圖示上按右鍵，可以控制播放，或開啟最近播放的播放清單、專輯和藝人。';

  @override
  String get settingsIconShortcuts => '長按圖示的捷徑';

  @override
  String get settingsIconShortcutsSubtitle =>
      '長按主畫面上的 Flutify 圖示，可以繼續播放、搜尋，或開啟已按讚的歌曲和最近播放的內容。';

  @override
  String get settingsAppleWidgets => '小工具和捷徑';

  @override
  String get settingsAppleWidgetsSubtitle =>
      '長按主畫面空白處可以加入 Flutify 小工具（iOS 17 起）。播放、暫停和切歌在「捷徑」App 裡（iOS 16 起），也可以對 Siri 說。';

  @override
  String get settingsQuickTile => '快速設定方塊';

  @override
  String get settingsQuickTileSubtitle => '下拉通知欄能看到正在播放的歌曲，點一下就播放或暫停。';

  @override
  String get settingsQuickTileManual =>
      '下拉通知欄能看到正在播放的歌曲，點一下就播放或暫停。在快速設定的編輯頁把 Flutify 拖進去就能用。';

  @override
  String get settingsQuickTileAdd => '新增';

  @override
  String get settingsQuickTilePresent => '快速設定裡已經有 Flutify 了';

  @override
  String get settingsQuickTileFailed => '系統沒有新增，請在快速設定的編輯頁手動新增';

  @override
  String get settingsBackPreview => '返回手勢預覽';

  @override
  String get settingsBackPreviewSubtitle => '從螢幕邊緣滑動時先露出上一頁，放開才返回，滑回去就取消。';

  @override
  String get shortcutResume => '繼續播放';

  @override
  String get settingsDockMenu => 'Dock 選單';

  @override
  String get settingsDockMenuSubtitle =>
      '在 Dock 的 Flutify 圖像上按右鍵，可以控制播放，或開啟最近播放的播放清單、專輯和藝人。';

  @override
  String get settingsMenuBarPlayer => '選單列播放器';

  @override
  String get settingsMenuBarPlayerSubtitle => '在螢幕頂端的選單列放一個圖像，點開可以看封面、進度和控制播放。';

  @override
  String get menuBarPlayerIdle => '還沒有播放歌曲';

  @override
  String get iconMenuRecent => '最近播放';

  @override
  String get mediaPlay => '播放';

  @override
  String get mediaPause => '暫停';

  @override
  String get trayShow => '顯示 Flutify';

  @override
  String get trayQuit => '結束';

  @override
  String get settingsShortcuts => '鍵盤快捷鍵';

  @override
  String get settingsLicenses => '開源許可';

  @override
  String get shortcutPlayPause => '播放/暫停';

  @override
  String get shortcutNext => '下一首';

  @override
  String get shortcutPrevious => '上一首';

  @override
  String get shortcutVolumeUp => '調高音量';

  @override
  String get shortcutVolumeDown => '調低音量';

  @override
  String get shortcutShuffle => '隨機播放';

  @override
  String get shortcutRepeat => '切換循環模式';

  @override
  String get shortcutSearch => '搜尋';

  @override
  String get shortcutBack => '返回';

  @override
  String get shortcutForward => '前進';

  @override
  String get shortcutImmersive => '全螢幕歌詞';

  @override
  String get shortcutImmersiveMode => '全螢幕歌詞中：切換鋪滿螢幕 / 視窗';

  @override
  String get shortcutExitImmersive => '退出全螢幕歌詞';

  @override
  String get accountTitle => 'Spotify 帳戶';

  @override
  String get accountSignedOutMessage => '登入後同步你的音樂庫';

  @override
  String get accountSignIn => '登入';

  @override
  String get accountSignOut => '登出';

  @override
  String get accountSignOutTitle => '登出？';

  @override
  String get accountSignOutMessage => '將清除本機的登入資訊和音樂庫快取，登出後需重新登入。';

  @override
  String get accountSignOutConfirm => '退出';

  @override
  String get sleepTimer => '睡眠定時器';

  @override
  String sleepTimerMinutes(int count) {
    return '$count 分鐘';
  }

  @override
  String get sleepTimerHour => '1 小時';

  @override
  String get sleepTimerEndOfTrack => '歌曲播完時';

  @override
  String get sleepTimerOff => '關閉定時器';

  @override
  String sleepTimerRemaining(String time) {
    return '睡眠定時器：剩餘 $time';
  }

  @override
  String get sleepTimerEndOfTrackActive => '睡眠定時器：本首結束時暫停';

  @override
  String toastSleepTimerSet(String label) {
    return '睡眠定時器已設為「$label」';
  }

  @override
  String get toastSleepTimerOff => '睡眠定時器已關閉';

  @override
  String shortcutOnHoveredTrack(String action) {
    return '懸停曲目時：$action';
  }

  @override
  String get trackColumnTitle => '標題';

  @override
  String get trackColumnArtist => '藝人';

  @override
  String get trackColumnAlbum => '專輯';

  @override
  String get trackColumnAddedAt => '新增日期';

  @override
  String get trackColumnDuration => '長度';

  @override
  String get trackSortBy => '排序方式';

  @override
  String get trackSortCustom => '自訂順序';

  @override
  String get trackViewAs => '查看方式';

  @override
  String get trackViewList => '清單';

  @override
  String get trackViewCompact => '緊密';

  @override
  String get trackSearchHint => '在播放清單中搜尋';

  @override
  String get trackSearchClose => '關閉搜尋';

  @override
  String trackSearchNoResults(String query) {
    return '找不到「$query」';
  }

  @override
  String get addedToday => '今天';

  @override
  String addedDaysAgo(int count) {
    return '$count 天前';
  }

  @override
  String addedWeeksAgo(int count) {
    return '$count 周前';
  }

  @override
  String get settingsGateway => 'Spotify 反代';

  @override
  String get settingsGatewayDescription =>
      '透過自建伺服器連接 Spotify API、媒體和 Connect。瀏覽器登入仍使用 Spotify 原站；儲存後新連接生效。';

  @override
  String get settingsGatewayUrl => '反代地址（包含路徑）';

  @override
  String get settingsGatewayUser => '反代使用者名';

  @override
  String get settingsGatewayPassword => '反代密碼';

  @override
  String get settingsGatewayInvalid => '請填寫有效的 HTTPS 地址、單段路徑及使用者名和密碼。';

  @override
  String get settingsApply => '儲存';

  @override
  String get settingsCacheLocation => '快取位置';

  @override
  String get settingsAudioCacheLocation => '音訊快取位置';

  @override
  String get settingsArtworkCacheLocation => '封面快取位置';

  @override
  String get settingsLyricsCacheLocation => '歌詞快取位置';

  @override
  String get settingsCacheAppData => '應用資料目錄（AppData）';

  @override
  String get settingsCacheApplication => '安裝 / 可攜式程式目錄';

  @override
  String get settingsCacheCustom => '自訂目錄';

  @override
  String get settingsClearAllCache => '清理所有快取';

  @override
  String get settingsClearAllCacheHelp =>
      '清理音訊、封面、歌詞和瀏覽器暫存快取，保留登入、設定、收藏和播放記錄；正在播放或下載的音訊不受影響。';

  @override
  String get settingsCacheLocationHelp =>
      '已有快取會遷移到新位置，驗證成功後刪除舊檔案。正在播放或下載的音訊將在釋放後繼續遷移。自訂位置使用所選目錄下的 FlutifyCache 資料夾。';

  @override
  String settingsCacheMigrated(int files, int deferred, int failed) {
    return '已遷移 $files 個檔案，$deferred 個使用中，$failed 個未成功';
  }

  @override
  String settingsCacheCleared(String size, int deferred, int failed) {
    return '已釋放 $size，$deferred 個使用中，$failed 個未成功';
  }

  @override
  String get settingsCacheLocationInvalid => '目錄不可寫或路徑無效，請選擇應用有權訪問的本地目錄。';

  @override
  String get settingsCacheLocationSaved => '快取位置已更新';

  @override
  String get settingsCacheLocationHint => '目錄絕對路徑';

  @override
  String get settingsCacheChooseDirectory => '選擇資料夾';

  @override
  String get settingsCachePickerFailed => '無法打開系統資料夾選擇器，請重試或手動輸入路徑。';

  @override
  String get settingsGatewayAutomatic => '自動開關反代';

  @override
  String get settingsGatewayAutomaticHelp =>
      '啟動、網路變化、回到應用及每 2 分鐘透過 Cloudflare 查詢出口國家 / 地區，遵循目前代理設定；查詢失敗則維持現狀。';

  @override
  String get settingsGatewayDirectCountries => '允許直連的國家/地區代碼';

  @override
  String get settingsGatewayDirectCountriesHelp =>
      '可選，填兩位國家 / 地區代碼，用逗號或空格分隔。留空：僅 CN 開啟反代，其餘直連；填寫後：僅列表內直連，其餘開啟反代。';

  @override
  String get settingsGatewayCountriesInvalid => '請輸入兩位國家/地區代碼，例如 US、JP、HK。';

  @override
  String get settingsGatewayLookupFailed => '國家/地區查詢失敗，已保留當前連接方式。';

  @override
  String get settingsGatewayCountryPending => '等待查詢網路所在國家/地區，暫時保留當前連接方式。';

  @override
  String settingsGatewayCountryStatus(String country, String route) {
    return '網路所在國家/地區：$country · $route';
  }

  @override
  String get settingsGatewayRouteProxy => '反代已開啟';

  @override
  String get settingsGatewayRouteDirect => '直連';

  @override
  String get settingsGatewayRecheck => '重新查詢國家/地區';

  @override
  String get lyricsTranslate => '顯示譯詞';

  @override
  String get lyricsCancelTranslation => '取消譯詞';

  @override
  String get lyricsTranslationFailed => '譯詞查找失敗，點擊重試';

  @override
  String get lyricsTranslating => '正在查找譯詞 · 點擊取消';

  @override
  String get settingsLyricsAutoTranslate => '自動翻譯歌詞';

  @override
  String get settingsLyricsAutoTranslateSubtitle =>
      '自動尋找現有譯文：依曲名、歌手依序查 QQ 音樂、網易雲，啟用補全時最後查 LRCLIB；只採用不遺失已譯行的更完整版本，簡繁體跟隨介面。';

  @override
  String get settingsLyricsExcludeInterface => '不自動翻譯界面語言';

  @override
  String get settingsLyricsExcluded => '其他不自動翻譯的語言';

  @override
  String get settingsLyricsExcludedHint =>
      '用逗號分隔：en, ja, zh-Hans（簡體）, zh-Hant（繁體）；zh 排除全部中文，留空清除';

  @override
  String get settingsLyricsExcludedInvalid =>
      '請輸入語言代碼，例如 en、ja、zh-Hans、zh-Hant';

  @override
  String get settingsCanvas => 'Spotify Canvas 動態封面';

  @override
  String get settingsCanvasSubtitle => '播放時顯示官方短片；無 Canvas 或減少動態效果時顯示靜態封面。';

  @override
  String get settingsAppleMusicArtist => 'Apple Music 藝人影片';

  @override
  String get settingsAppleMusicArtistSubtitle =>
      '優先播放可用的 Apple Music 藝人影片；否則保留 Spotify 原有照片。會向 Apple 傳送藝人名稱。';

  @override
  String get settingsLanguageZhHant => '繁體中文';

  @override
  String get lyricsTranslationUnavailable => '暫無對應語言的譯詞';

  @override
  String get settingsLanguageJa => '日本語';

  @override
  String get homeRefresh => '重新整理首頁';

  @override
  String get homeRefreshFailed => '重新整理失敗，請檢查網路後再試。';

  @override
  String get loginTitle => '登入 Spotify';

  @override
  String get loginSubtitle => '在 Spotify 官方登入頁面登入一次，\n其餘授權皆會自動完成';

  @override
  String get loginTermsNotice => '以官方用戶端身分登入不符合 Spotify 服務條款，建議使用其他帳戶。';

  @override
  String get loginPasswordPrivate => 'Flutify 不會接觸你的密碼';

  @override
  String loginSignedInAs(String name) {
    return '已登入為 $name';
  }

  @override
  String get loginChooseSubtitle => '選一種登入方式就好，\n想換的話，登出後再選另一種';

  @override
  String get loginWebTitle => 'Web API';

  @override
  String get loginWebDescription => '登入 Spotify 網頁版。能在這台裝置上播放全曲。';

  @override
  String get loginWebDescriptionNoDrm =>
      '登入 Spotify 網頁版。可瀏覽音樂庫與遙控其他裝置；目前系統無 Widevine，無法透過網頁模式播放加密歌曲。';

  @override
  String get loginDesktopTitle => 'Desktop API';

  @override
  String get loginDesktopDescription =>
      '不用登入網頁版。支援音樂庫、播放清單、播放佇列、遙控其他裝置，並可透過 PlayPlay 在本機直接播放全曲。';

  @override
  String get loginDesktopBrowser => '瀏覽器登入';

  @override
  String get loginDesktopQr => '掃碼登入';

  @override
  String get loginDesktopWaitingTitle => '在瀏覽器中完成登入';

  @override
  String get loginDesktopWaitingMessage => '登入完成後，這裡會自動繼續。';

  @override
  String get loginDesktopOpenAgain => '重新開啟瀏覽器';

  @override
  String get loginDesktopNotFinished => '登入沒有完成，可以再試一次';

  @override
  String get tvBackAgain => '再按一次返回鍵退出';

  @override
  String get tvOpen => '開啟';

  @override
  String get tvMore => '更多';

  @override
  String get tvRefresh => '重新整理';

  @override
  String get tvSaved => '已在音樂庫';

  @override
  String get tvUnfollow => '取消追蹤';

  @override
  String get tvShufflePlay => '隨機播放';

  @override
  String get tvRemoveFromPlaylist => '從這個播放清單移除';

  @override
  String get tvHoldForMore => '按住確定鍵，可以收藏、加入佇列等';

  @override
  String get tvShareHint => '用手機相機掃一下，就能在手機上開啟或轉傳';

  @override
  String get tvDownloadSong => '下載這首歌';

  @override
  String get tvDownloadLyrics => '下載歌詞';

  @override
  String get tvMoveFirst => '移到最前';

  @override
  String get tvMoveUp => '上移';

  @override
  String get tvMoveDown => '下移';

  @override
  String get tvPlayWhole => '播放整首';

  @override
  String get tvLoginWebHere => '在電視上登入網頁版';

  @override
  String get tvLoginDesktopHere => '在電視上登入 Desktop';

  @override
  String get tvLoginNewCode => '換一個碼';

  @override
  String get tvPairStepScan => '用手機相機掃這個碼，或在瀏覽器裡開啟 spotify.com/pair';

  @override
  String get tvPairStepConfirm => '登入 Spotify，確認配對碼和這裡一樣';

  @override
  String get tvPairNote => '手機上不用裝 Flutify。確認之後電視會自己登入。';

  @override
  String get tvLyricsSourceOrderSubtitle =>
      '按確定鍵調整順序，越靠前越優先。原文與中文譯詞都依此順序在各來源之間查找。';

  @override
  String tvUpdateAvailable(String version) {
    return '$version 可以更新了，在「設定 → 應用程式資訊」裡';
  }

  @override
  String get tvLowPerformance => '低效能模式';

  @override
  String get tvLowPerformanceSubtitle => '關掉動畫、動態封面和逐字歌詞，圖片也小一點，遙控器按起來更順';

  @override
  String get tvLowPerformanceAutoOn => '自動（現在開啟）';

  @override
  String get tvLowPerformanceAutoOff => '自動（現在關閉）';

  @override
  String get tvLowPerformanceOn => '開啟';

  @override
  String get tvLoginTitle => '用手機登入';

  @override
  String get tvLoginDescription => '掃一下碼，把手機上 Flutify 的登入帶到電視上，不用拿遙控器打字。';

  @override
  String get tvLoginAction => '掃碼登入';

  @override
  String get tvLoginDesktopPair => '手機配對登入';

  @override
  String get tvLoginStepScan => '手機和電視連同一個 Wi-Fi，用相機掃這個碼';

  @override
  String get tvLoginStepOpen => '在開啟的網頁裡點「開啟 Flutify」';

  @override
  String get tvLoginStepConfirm => '手機上的數字和這裡一樣時，點「登入電視」';

  @override
  String get tvLoginNeeds => '手機上要裝有 Android 版 Flutify，並且是用 Web API 登入的。';

  @override
  String get tvLoginNoNetwork => '電視還沒有連上家裡的網路，連好後再試。';

  @override
  String get tvLoginPageTitle => '登入電視上的 Flutify';

  @override
  String get tvLoginPageBody => '點下面的按鈕，用這台手機上的 Flutify 為電視登入。';

  @override
  String get tvLoginPageOpen => '開啟 Flutify';

  @override
  String get tvLoginPageOtherBrowser => '如果點了沒反應，點右上角的選單，選「在瀏覽器中開啟」。';

  @override
  String get tvLoginConfirmTitle => '登入電視？';

  @override
  String tvLoginConfirmMessage(String code, String address) {
    return '電視上的數字應該是 $code。確認後，這台手機的 Spotify 登入會傳給電視（$address），電視就能使用你的帳戶。';
  }

  @override
  String get tvLoginConfirmAction => '登入電視';

  @override
  String get tvLoginSent => '已經傳給電視';

  @override
  String get tvLoginNotSent => '沒能連上電視。請確認手機和電視在同一個 Wi-Fi，並且電視上還顯示著 QR 碼。';

  @override
  String get tvLoginNeedsWeb =>
      '這台手機是用 Desktop API 登入的，不能為電視登入。換成 Web API 登入後再掃一次。';

  @override
  String get accountModeWeb => 'Web API 登入';

  @override
  String get accountModeDesktop => 'Desktop API 登入';

  @override
  String get accountModeDesktopPlayback => '播放和曲庫都用這次登入，不用再授權。';

  @override
  String get playbackErrorDesktopSession =>
      '目前是 Desktop API 登入，這台裝置無法播放加密的歌曲。改用 Web 登入就能播放';

  @override
  String get loginSwitchToWebMessage => '改用 Web 登入要先登出目前的 Desktop API 登入。';

  @override
  String get loginPlaybackReady => '全曲播放已就緒';

  @override
  String get loginBack => '返回';

  @override
  String get loginFailed => '登入失敗';

  @override
  String get webLoginTitle => '全曲播放：網頁登入';

  @override
  String get webLoginCardTitle => '全曲播放（網頁登入）';

  @override
  String get webLoginReady => '已就緒，可以播放完整曲目';

  @override
  String get webLoginRequired => '登入一次以啟用完整曲目播放';

  @override
  String get webLoginConsentHint => '如果頁面正在等待確認，請按「同意」完成授權；其餘步驟已自動完成';

  @override
  String get webLoginPreparing => '正在取得播放憑證…';

  @override
  String get webLoginAuthorizing => '正在完成帳戶授權…';

  @override
  String get webLoginFinishing => '正在完成登入…';

  @override
  String get webLoginBackgroundHint => '登入已完成，剩餘步驟會在背景自動進行';

  @override
  String get webLoginSocialHint =>
      '使用 Google 或 Apple 註冊的帳戶請用「電子郵件 + 密碼」登入；沒有密碼可先到 Spotify 官網透過「忘記密碼」設定。';

  @override
  String webLoginOldWebViewHint(String version) {
    return '系統 WebView 版本較舊（Chrome $version），Apple 等第三方登入頁可能無法開啟。可以先用瀏覽器為 Spotify 帳戶設定密碼（用 Apple 隱藏了電子郵件的，填 Apple 產生的那個地址），再回到這裡用電子郵件 + 密碼登入；也可以在應用程式商店更新「Android System WebView」後再試。';
  }

  @override
  String get webLoginSignUp => '註冊 Spotify';

  @override
  String get webLoginBrowserFailed => '無法開啟 Spotify 頁面，請檢查網路後再試。';

  @override
  String get webLoginSetPassword => '設定密碼';

  @override
  String get manualLoginEntry => '手動登入';

  @override
  String get manualLoginTitle => '手動登入';

  @override
  String get manualLoginIntro =>
      '登入頁打不開或卡住時（例如車機內建的 WebView 太舊），可以在能正常登入的瀏覽器裡登入 open.spotify.com，再把名為 sp_dc 的 Cookie 複製到這裡。電腦或手機上的瀏覽器都可以。';

  @override
  String get manualLoginSteps =>
      '電腦上的 Chrome / Edge：登入 open.spotify.com 後按 F12，開啟「應用程式」（Application）→「Cookie」→ https://open.spotify.com，找到 sp_dc，複製它的值。也可以直接貼上整段 Cookie，會自動取出 sp_dc。';

  @override
  String get manualLoginWarning =>
      'sp_dc 相當於你的帳戶登入狀態，只貼到這裡，不要傳給任何人。在那個瀏覽器裡登出可能會讓它失效。';

  @override
  String get manualLoginSpDcLabel => 'sp_dc';

  @override
  String get manualLoginSpDcHint => '貼上 sp_dc 的值或整段 Cookie';

  @override
  String get manualLoginUaLabel => 'User-Agent（選填）';

  @override
  String get manualLoginUaHint =>
      '在那個瀏覽器的主控台輸入 navigator.userAgent 複製結果；留空就用內建的';

  @override
  String get manualLoginSubmit => '登入';

  @override
  String get manualLoginInvalidSpDc => '沒找到有效的 sp_dc，請檢查貼上的內容';

  @override
  String get manualLoginInvalidUa => 'User-Agent 只能是一行英文字元';

  @override
  String get manualLoginRejected =>
      'Spotify 不接受這個 sp_dc，可能已經過期或已登出，請在瀏覽器裡重新複製一次';

  @override
  String manualLoginFailed(String detail) {
    return '登入沒有完成：$detail';
  }

  @override
  String get webLoginPopupTitle => '登入';

  @override
  String get loginBrowserFallback => '無法自動開啟瀏覽器，登入連結已複製，請貼到瀏覽器中開啟';

  @override
  String get loginBrowserTitle => '在瀏覽器中完成登入';

  @override
  String get loginBrowserSubtitle => '登入並同意授權後，此處會自動繼續';

  @override
  String get loginReopen => '重新開啟';

  @override
  String get loginLinkCopied => '登入連結已複製';

  @override
  String get loginCopyLink => '複製連結';

  @override
  String get updatesTitle => '軟體更新';

  @override
  String get updatesChannel => '更新通道';

  @override
  String get updatesChannelHint => '只會更新到實質版本號更高的版本，切換通道不會降級。';

  @override
  String get updatesChannelRelease => '正式版（穩定）';

  @override
  String get updatesChannelBeta => '測試版';

  @override
  String get updatesChannelSelfTest => '自測版（開發者自測）';

  @override
  String get updatesSelfTestWarningTitle => '切換到自測版？';

  @override
  String get updatesSelfTestWarning =>
      '自測版由每次提交自動產生，未經任何驗證，可能無法啟動、遺失資料或損壞設定，請勿日常使用。版本只能升不能降：裝上自測版後，需等正式版版本號超過它才能回到正式版。';

  @override
  String get updatesSelfTestConfirm => '我是開發者，仍然切換';

  @override
  String updatesBuild(int build) {
    return '實質版本號 $build';
  }

  @override
  String get updatesMode => '更新方式';

  @override
  String get updatesManual => '手動更新';

  @override
  String get updatesAutomatic => '自動下載更新';

  @override
  String get updatesDisabled => '不檢查更新';

  @override
  String get updatesHint => '自動檢查新版本。自動模式在背景下載，完成後由你確認安裝，不會中斷播放。';

  @override
  String get updatesCheck => '檢查更新';

  @override
  String get updatesChecking => '正在檢查更新…';

  @override
  String get updatesCurrent => '目前版本';

  @override
  String get updatesUpToDate => '已是最新版本';

  @override
  String get updatesAvailable => '發現新版本';

  @override
  String get updatesNotes => '更新內容';

  @override
  String get updatesNoNotes => '此版本未提供更新說明。';

  @override
  String get updatesDownload => '下載更新';

  @override
  String get updatesDownloading => '正在下載並驗證…';

  @override
  String get updatesReady => '更新已就緒';

  @override
  String get updatesReadyHint => '更新套件已下載並驗證通過。安裝會關閉應用程式，也可稍後在設定中繼續。';

  @override
  String get updatesAndroidHint => 'APK 已下載並通過驗證。確認後開啟系統安裝程式。';

  @override
  String get updatesInstall => '重新啟動並安裝';

  @override
  String get updatesInstallApk => '安裝 APK';

  @override
  String get updatesInstalling => '正在準備安裝…';

  @override
  String get updatesSkip => '略過此次更新';

  @override
  String get updatesLater => '稍後';

  @override
  String get updatesPage => '手動更新 · 發布頁面';

  @override
  String get updatesFailed => '更新失敗，請重試或前往發布頁面。';

  @override
  String get updatesPermission => '請允許 Flutify 安裝未知來源應用程式，返回後再次點選「安裝 APK」。';

  @override
  String get updatesUnsupported => '此平台暫不提供應用程式內安裝，請透過發布頁面手動更新。';

  @override
  String get updatesDetails => '查看更新';

  @override
  String get webLoginRegionChecking => '正在偵測網路地區…';

  @override
  String get webLoginRegionCheckingHint => '登入頁載入前先確認目前的網路出口，避免在無法使用的地區登入失敗';

  @override
  String get webLoginRegionBlockedTitle => '目前網路出口位於中國大陸';

  @override
  String get webLoginRegionBlockedBody =>
      'Spotify 在中國大陸無法使用，登入很可能會失敗或受限。請開啟代理並切換到海外節點，然後重新偵測。';

  @override
  String get webLoginRegionRecheck => '重新偵測';

  @override
  String get webLoginRegionForceSkip => '強制跳過';

  @override
  String get webLoginRegionSkipThisRun => '本次開啟跳過偵測';

  @override
  String get settingsAnimDebugSection => '動畫除錯（暫時）';

  @override
  String get settingsAnimDebugFooter =>
      '僅本次執行有效，重新啟動後恢復。用於定位卡頓：逐項關閉，看哪一項關掉後變流暢。';

  @override
  String get settingsAnimDebugResetAll => '全部恢復';

  @override
  String get settingsAnimDebugAllMotion => '關閉所有轉場動畫';

  @override
  String get settingsAnimDebugAllMotionSubtitle => '等同系統「移除動畫」：介面轉場與流動背景都會停止';

  @override
  String get settingsAnimDebugLyricsLine => '關閉歌詞行對焦動畫';

  @override
  String get settingsAnimDebugLyricsLineSubtitle => '行的放大、模糊、透明度漸變改為直接切換';

  @override
  String get settingsAnimDebugLyricsScroll => '關閉歌詞換行捲動動畫';

  @override
  String get settingsAnimDebugLyricsScrollSubtitle => '切換歌詞行時列表直接跳到位置，沒有位移轉場';

  @override
  String get settingsAnimDebugLyricsMask => '關閉歌詞邊緣漸隱遮罩';

  @override
  String get settingsAnimDebugLyricsMaskSubtitle => '移除歌詞區上下邊緣的整塊離屏遮罩層';

  @override
  String get settingsAnimDebugGlass => '關閉玻璃背景模糊';

  @override
  String get settingsAnimDebugGlassSubtitle => '玻璃卡片與按鈕不再每幀模糊下方畫面';

  @override
  String get settingsAnimDebugBackground => '關閉流動背景動畫';

  @override
  String get settingsAnimDebugBackgroundSubtitle => '歌詞背景停在靜態畫面';

  @override
  String get settingsExternalLyricsSection => '車機與狀態列歌詞';

  @override
  String get settingsEqualizer => '等化器';

  @override
  String get settingsEqualizerSubtitle => '調整各頻段的音量，只對這台裝置播放的聲音起作用。';

  @override
  String get settingsEqualizerPreset => '預設組合';

  @override
  String get settingsEqualizerReset => '全部歸零';

  @override
  String equalizerBand(int frequency) {
    return '$frequency 赫茲';
  }

  @override
  String get equalizerFlat => '平坦';

  @override
  String get equalizerBassBoost => '低音增強';

  @override
  String get equalizerBassReducer => '低音減弱';

  @override
  String get equalizerTrebleBoost => '高音增強';

  @override
  String get equalizerTrebleReducer => '高音減弱';

  @override
  String get equalizerVocal => '人聲';

  @override
  String get equalizerPop => '流行';

  @override
  String get equalizerRock => '搖滾';

  @override
  String get equalizerHipHop => '嘻哈';

  @override
  String get equalizerElectronic => '電子';

  @override
  String get equalizerJazz => '爵士';

  @override
  String get equalizerClassical => '古典';

  @override
  String get equalizerAcoustic => '不插電';

  @override
  String get equalizerCustom => '自訂';

  @override
  String get settingsBluetoothLyrics => '藍牙歌詞';

  @override
  String get settingsBluetoothLyricsSubtitle =>
      '連接藍牙音訊裝置時，標題顯示目前歌詞行，藝人與專輯顯示「歌名 - 藝人」，車機螢幕可逐句顯示歌詞';

  @override
  String get bluetoothLyricsOff => '關閉';

  @override
  String get bluetoothLyricsCar => '車載裝置';

  @override
  String get bluetoothLyricsAll => '所有裝置';

  @override
  String get settingsBluetoothLyricsTranslation => '附帶譯文';

  @override
  String get settingsBluetoothLyricsTranslationSubtitle => '有譯文時標題顯示為「原文 / 譯文」';

  @override
  String get settingsBluetoothPermission => '允許識別藍牙裝置';

  @override
  String get settingsBluetoothPermissionSubtitle => '識別車載裝置需要「附近的裝置」權限';

  @override
  String get settingsBluetoothPermissionGrant => '授權';

  @override
  String get settingsBluetoothDevices => '已連接的藍牙裝置';

  @override
  String get settingsBluetoothDevicesEmpty => '目前沒有連接藍牙音訊裝置';

  @override
  String get bluetoothDeviceUnnamed => '未命名裝置';

  @override
  String get bluetoothDeviceCar => '已識別為車載裝置，自動顯示歌詞';

  @override
  String get bluetoothDeviceAll => '所有裝置模式下自動顯示歌詞';

  @override
  String get bluetoothDeviceManual => '在此裝置上也顯示歌詞';

  @override
  String get settingsFlymeLyrics => 'Flyme 狀態列歌詞';

  @override
  String get settingsFlymeLyricsSubtitle => '播放時在魅族 Flyme 的狀態列顯示目前歌詞行';

  @override
  String get settingsLiveLyrics => '即時歌詞通知';

  @override
  String get settingsLiveLyricsSubtitle => '播放時把正在唱的歌詞顯示在狀態列和鎖定畫面上，會多出一則通知。';

  @override
  String get settingsLiveLyricsBlocked => '系統還沒有允許';

  @override
  String get settingsLiveLyricsBlockedSubtitle =>
      '需要在系統設定裡允許 Flutify 傳送通知和即時通知。';

  @override
  String get settingsLockScreenLyricsSection => '鎖定畫面歌詞';

  @override
  String get settingsIslandLyrics => '鎖定畫面和動態島歌詞';

  @override
  String get settingsIslandLyricsSubtitle =>
      '播放時把正在唱的歌詞顯示在鎖定畫面和動態島上，要在 App 開啟時開始播放。App 在背景太久、系統不再接收更新時，只顯示歌名。';

  @override
  String get settingsIslandLyricsBlockedSubtitle =>
      '需要在系統設定裡允許 Flutify 使用即時動態。';

  @override
  String get settingsIslandLyricsTransparent => '鎖定畫面卡片透明背景';

  @override
  String get settingsIslandLyricsTransparentSubtitle =>
      '透出背景圖片。圖片太亮或太花時，字可能看不清楚。';

  @override
  String get settingsIslandLyricsProgress => '鎖定畫面卡片進度條';

  @override
  String get settingsIslandLyricsProgressSubtitle => '關掉後，動態島展開時也不顯示';

  @override
  String get liveLyricsChannel => '即時歌詞';

  @override
  String get audioOutputTitle => '本機音訊裝置';

  @override
  String get audioOutputSystemDefault => '系統預設裝置';

  @override
  String get audioOutputSelected => '正在輸出';

  @override
  String get audioOutputSystemSwitcher => '選擇輸出裝置';

  @override
  String get audioOutputSystemSwitcherSubtitle => '開啟系統輸出面板：手機揚聲器、藍牙、有線耳機';

  @override
  String get audioOutputSystemUnavailable => '此系統沒有可用的輸出切換面板';

  @override
  String get audioOutputWebViewNote => '目前由瀏覽器核心播放，暫不支援切換，使用系統預設裝置';

  @override
  String playbackEngineCurrent(String engine) {
    return '目前播放引擎：$engine';
  }

  @override
  String get playbackEngineLocal => '本機播放器';

  @override
  String get playbackEngineWebView => 'WebView（瀏覽器核心）';

  @override
  String get playbackEngineAndroid => 'Android 原生播放';

  @override
  String get backupTitle => '播放清單備份';

  @override
  String get backupFooter => '查看各帳戶的已按讚歌曲和播放清單，可勾選其中一部分一鍵匯入目前帳戶。';

  @override
  String get backupUnsyncedTitle => '同步本機播放清單到 Spotify';

  @override
  String backupUnsyncedSubtitle(int count) {
    return '有 $count 個播放清單只儲存在本機，尚未寫入帳戶音樂庫';
  }

  @override
  String get backupEnable => '啟用播放清單備份';

  @override
  String get backupEnableSubtitle => '自動備份本機帳戶，也可透過獨立 WebView 備份其他帳戶的收藏播放清單';

  @override
  String get backupAutoCurrent => '自動備份本機帳戶';

  @override
  String get backupAutoCurrentSubtitle => '收藏變動後立即儲存，不等定時備份';

  @override
  String get backupInterval => '備份頻率';

  @override
  String get backupIntervalSubtitle => '最短 20 分鐘，避免觸發伺服器限流';

  @override
  String backupIntervalMinutes(int minutes) {
    return '$minutes 分鐘';
  }

  @override
  String backupIntervalHours(int hours) {
    return '$hours 小時';
  }

  @override
  String backupIntervalDays(int days) {
    return '$days 天';
  }

  @override
  String get backupAddAccount => '新增要同步播放清單的帳戶';

  @override
  String get backupAddAccountSubtitle =>
      '在獨立 WebView 中登入 open.spotify.com，讀取其收藏的播放清單';

  @override
  String get backupSyncToAccount => '一鍵同步已備份的播放清單到本帳戶';

  @override
  String get backupSyncToAccountSubtitle => '把已勾選帳戶的已按讚歌曲併入本帳戶，播放清單同步到本帳戶';

  @override
  String get backupNow => '立即備份全部帳戶';

  @override
  String get backupNowSubtitle => '擷取各帳戶最新收藏並儲存到本機';

  @override
  String backupAccountAdded(String title, String liked, String playlists) {
    return '已備份帳戶「$title」（$liked，$playlists）';
  }

  @override
  String backupAccountAddFailed(String error) {
    return '新增備份帳戶失敗：$error';
  }

  @override
  String backupSynced(String playlists, String liked) {
    return '已同步 $playlists，併入 $liked';
  }

  @override
  String backupImporting(String playlists) {
    return '正在背景匯入 $playlists…';
  }

  @override
  String backupImported(String playlists, String liked) {
    return '已匯入 $playlists，併入 $liked';
  }

  @override
  String get backupSavedAll => '已儲存全部帳戶的收藏播放清單';

  @override
  String backupSelectedHeader(int selected, int total) {
    return '已儲存的播放清單（已選 $selected / $total）';
  }

  @override
  String backupImportSelected(int count) {
    return '匯入所選播放清單（$count）';
  }

  @override
  String get backupBadgePrevious => '先前登入的帳戶';

  @override
  String get backupBadgeExternal => '外部備份帳戶';

  @override
  String get backupBadgeCurrent => '本帳戶';

  @override
  String get backupFromThisAccount => '來自本帳戶';

  @override
  String get backupPublic => '公開';

  @override
  String get backupNotPublic => '非公開';

  @override
  String get backupPublicHint => '不登入也能查看';

  @override
  String get backupNotPublicHint => '不登入無法查看';

  @override
  String backupTracksNotSaved(String songs) {
    return '$songs（未儲存）';
  }

  @override
  String backupAccountTitle(String title, String badge) {
    return '$title（$badge）';
  }

  @override
  String backupAccountSubtitle(String liked, String playlists) {
    return '已儲存 $liked · $playlists';
  }

  @override
  String get backupIncludeInSync => '參與一鍵同步';

  @override
  String get backupRemoveAccount => '移除該備份帳戶';

  @override
  String get backupExitMultiSelect => '結束多選';

  @override
  String get backupPickTracksImport => '選擇部分歌曲匯入';

  @override
  String get backupPickTracks => '多選收藏歌曲';

  @override
  String backupDialogImportTitle(String name) {
    return '選擇要匯入的歌曲 · $name';
  }

  @override
  String backupDialogPickTitle(String name) {
    return '選擇要收藏的歌曲 · $name';
  }

  @override
  String get backupDeselectAll => '取消全選';

  @override
  String backupSelectedCount(int selected, int total) {
    return '已選 $selected / $total 首';
  }

  @override
  String backupImportedAsPlaylist(String songs, String name) {
    return '已將所選 $songs 匯入為播放清單「$name」';
  }

  @override
  String backupImportAsPlaylist(int count) {
    return '匯入為播放清單（$count）';
  }

  @override
  String get backupImportAsPlaylistShort => '匯入為本帳戶播放清單';

  @override
  String backupLikedMerged(String songs, int added) {
    return '已將 $songs 併入「已按讚的歌曲」（新增 $added 首）';
  }

  @override
  String backupLikedSaved(String songs, int added) {
    return '已收藏 $songs（新增 $added 首）';
  }

  @override
  String backupMergeLiked(int count) {
    return '併入已按讚歌曲（$count）';
  }

  @override
  String get backupMergeLikedShort => '併入已按讚歌曲';

  @override
  String backupSaveSelected(int count) {
    return '收藏所選歌曲（$count）';
  }

  @override
  String get backupLoginTitle => '登入要備份的 Spotify 帳戶';

  @override
  String get playlistSyncTitle => '同步播放清單到 Spotify';

  @override
  String get playlistSyncIntro =>
      '舊版本中收藏、建立或從備份匯入的播放清單只儲存在本機，官方用戶端和網頁版看不到。勾選後寫入目前帳戶：他人的播放清單加入音樂庫，本機播放清單在帳戶中建立同名播放清單。';

  @override
  String playlistSyncDone(int count) {
    return '同步完成：$count 個播放清單已寫入帳戶。';
  }

  @override
  String playlistSyncPartial(int done, int failed) {
    return '同步完成：成功 $done 個，失敗 $failed 個，可重試。';
  }

  @override
  String get playlistSyncAllDone => '所有播放清單都已同步到 Spotify。';

  @override
  String get playlistSyncRunning => '正在同步，請勿關閉此頁面…';

  @override
  String playlistSyncSelected(int count) {
    return '已選 $count 個';
  }

  @override
  String get playlistSyncStart => '開始同步';

  @override
  String playlistSyncCreate(String songs) {
    return '在帳戶中建立播放清單（$songs）';
  }

  @override
  String get playlistSyncAdd => '新增至音樂庫';

  @override
  String get playlistSyncStateRunning => '正在同步…';

  @override
  String get playlistSyncStateDone => '已同步';

  @override
  String playlistSyncStateFailed(String error) {
    return '失敗：$error';
  }

  @override
  String playlistSyncPromptTitle(int count) {
    return '有 $count 個播放清單未同步到 Spotify';
  }

  @override
  String get playlistSyncPromptBody =>
      '舊版本中收藏、建立或從備份匯入的播放清單只儲存在本機，官方用戶端和網頁版看不到。現在收藏 / 取消收藏會同步到帳戶，之前遺留的播放清單可補同步。\n\n之後也可在「設定 → 儲存與備份 → 播放清單備份」找到入口。';

  @override
  String get playlistSyncPromptLater => '現在不要';

  @override
  String get playlistSyncPromptGo => '前往同步';

  @override
  String get playerCanvasPlay => '播放 Canvas';

  @override
  String get playerCanvasStop => '停止 Canvas';

  @override
  String playlistCount(int count) {
    return '$count 個播放清單';
  }

  @override
  String likedSongCount(int count) {
    return '$count 首已按讚歌曲';
  }

  @override
  String get authErrorSessionInvalidated => '登入已失效，請重新登入';

  @override
  String get authErrorSessionExpired => '登入已過期，請重新登入';

  @override
  String get authErrorNetwork => '無法連線到 Spotify，請檢查網路或代理';

  @override
  String authErrorFailed(String detail) {
    return '登入失敗：$detail';
  }

  @override
  String webLoginSaveSessionFailed(String detail) {
    return '儲存 Web 工作階段失敗：$detail';
  }

  @override
  String get webLoginSessionRejected =>
      'Spotify 拒絕了這次登入（HTTP 401），請重試；反覆出現多半是代理或 VPN 出口被攔截。';

  @override
  String webLoginTlsIntercepted(String detail) {
    return 'TLS 憑證驗證失敗，無法連線到 Spotify（$detail）。若有代理或安全軟體在攔截 HTTPS，請為其設定公用憑證，或先關閉。';
  }

  @override
  String webLoginTokenPending(String detail) {
    return 'Web token 暫時取得失敗（$detail），稍後會自動重試';
  }

  @override
  String get webLoginPageBlank => '登入頁沒有顯示出來。點重試再載入一次，還是不行就用右上角的「手動登入」';

  @override
  String get webLoginPreparationFailed => 'WebView Cookie 清理失敗，請重試';

  @override
  String get radioFailed => '無法開始歌曲電台，請稍後再試';

  @override
  String startupFailed(String stage) {
    return '啟動失敗：$stage';
  }

  @override
  String startupTimeout(String stage) {
    return '$stage 這一步等得太久了。應用程式仍在繼續嘗試，完成後會自動進入。';
  }

  @override
  String get startupCopyHint => '請複製診斷資訊回報，然後關閉並重新開啟應用程式。';

  @override
  String get startupCopyDiagnostics => '複製診斷資訊';

  @override
  String get startupRestart => '重新啟動';

  @override
  String get startupRestartHint => '可以先點「重新啟動」再試一次；仍然不行的話，請複製診斷資訊回報。';

  @override
  String get hyperGlassPresetLarge => '通用大卡';

  @override
  String get hyperGlassPresetPurple => '著色紫';

  @override
  String get hyperGlassPresetBlue => '著色藍';

  @override
  String get hyperGlassPresetBionic => '仿生玻璃';

  @override
  String hyperGlassPreviewHint(String name) {
    return '$name · 按住體驗折射高光';
  }

  @override
  String get libraryErrorNotSignedIn => '未登入，無法同步到 Spotify 帳戶';

  @override
  String libraryErrorRead(String detail) {
    return '讀取失敗：$detail';
  }

  @override
  String libraryErrorWrite(String detail) {
    return '同步失敗：$detail';
  }

  @override
  String libraryErrorBadResponse(String detail) {
    return 'Spotify 回傳的資料格式異常：$detail';
  }

  @override
  String libraryErrorPartial(String detail) {
    return '播放清單已建好，但寫入曲目失敗：$detail';
  }

  @override
  String libraryErrorSaveToLibrary(String detail) {
    return '加入音樂庫失敗：$detail';
  }

  @override
  String libraryErrorCreatePlaylist(String detail) {
    return '建立播放清單失敗：$detail';
  }

  @override
  String libraryErrorAddNewToLibrary(String detail) {
    return '播放清單已建好，但加入音樂庫失敗：$detail';
  }

  @override
  String backupFailed(String detail) {
    return '備份帳戶失敗：$detail';
  }

  @override
  String backupAccountFailed(String title, String detail) {
    return '帳戶「$title」備份失敗：$detail';
  }

  @override
  String get creditsFailed => '無法載入製作人員資訊，請重試';

  @override
  String get lyricsShowTranslation => '譯文';

  @override
  String get lyricsShowPronunciation => '發音';

  @override
  String get lyricsOptions => '歌詞選項';

  @override
  String get lyricsSource => '歌詞來源';

  @override
  String get lyricsSourceAuto => '自動';

  @override
  String get lyricsSourceAutoSubtitle => '依設定中的來源優先順序';

  @override
  String get lyricsSourceSyllable => '逐字';

  @override
  String get lyricsSourceLine => '逐行';

  @override
  String get lyricsSourceUnsynced => '不隨播放捲動';

  @override
  String get lyricsSourceNone => '沒有這首歌的歌詞';

  @override
  String get lyricsSourceFailed => '查詢失敗';

  @override
  String get lyricsSourceInUse => '正在使用';

  @override
  String get lyricsRichFeatureTitle => 'Apple Music 逐句 / 逐字歌詞';

  @override
  String get lyricsRichFeatureSubtitle =>
      '按需開啟逐句推進掃光、彈簧上浮、對唱排布、伴唱與多源富歌詞；關閉時使用經典歌詞';

  @override
  String get lyricsKaraokeTitle => '逐字卡拉 OK 與富動效';

  @override
  String get lyricsKaraokeSubtitle => '開啟逐字羽化掃光、彈簧上浮、對唱左右聲部與伴唱展開動效；關閉後以逐行模式顯示';

  @override
  String get lyricsParticlesTitle => '逐字粒子';

  @override
  String get lyricsParticlesSubtitle => '唱到的位置由粒子聚成字，只對逐字歌詞生效';

  @override
  String get lyricsParticlesOff => '關閉';

  @override
  String get lyricsParticlesKind => '粒子種類';

  @override
  String get lyricsParticlesSpecks => '光點';

  @override
  String get lyricsParticlesSnow => '雪花';

  @override
  String get lyricsParticlesStars => '星光';

  @override
  String get lyricsParticlesPetals => '花瓣';

  @override
  String get lyricsParticlesBubbles => '氣泡';

  @override
  String get lyricsParticlesEmbers => '火花';

  @override
  String get lyricsParticlesSample => '唱到哪裡';

  @override
  String get lyricsPreferRichTitle => '優先取得逐字富歌詞';

  @override
  String get lyricsPreferRichSubtitle =>
      '當首個來源僅傳回一般逐行歌詞時，自動繼續向 AMLL、QQ 音樂、網易雲與 LRCLIB 查詢逐字歌詞並平滑升級';

  @override
  String get lyricsAutoPronunciationTitle => '自動顯示發音與羅馬音';

  @override
  String get lyricsAutoPronunciationSubtitle =>
      '當歌詞包含羅馬音、拼音等發音軌時預設顯示，並在缺少發音時嘗試從 QQ 音樂或網易雲補齊';

  @override
  String get lyricsAmllMirrorTitle => 'AMLL TTML 鏡像位址';

  @override
  String get lyricsAmllMirrorHint =>
      '預設：第三方鏡像 amll-ttml-db.stevexmh.net，失敗時改用 GitHub';

  @override
  String get lyricsAmllMirrorSubtitle =>
      '留空時曲目 ID 會送往第三方鏡像 amll-ttml-db.stevexmh.net（AMLL 作者在儲存庫說明中提供，中國大陸較易連線），失敗時改用 GitHub 原始儲存庫；也可填寫其他鏡像前綴或帶 trackId 佔位符的範本網址';

  @override
  String get lyricsAmllMirrorInvalid =>
      '請輸入有效的 http:// 或 https:// 網址，留空可恢復預設來源';

  @override
  String get lyricsAmllMirrorReset => '恢復預設';

  @override
  String get settingsLyricsCacheTtl => '歌詞智慧快取期限';

  @override
  String get settingsLyricsCacheTtlSubtitle => '預設快取每首歌的歌詞，超過設定時間未播放將自動刪除';

  @override
  String settingsLyricsCacheTtlSubtitleWithCount(int count) {
    return '預設快取每首歌的歌詞，逾時未播放自動刪除 · 已快取 $count 首';
  }

  @override
  String settingsLyricsCacheTtlDays(int days) {
    return '$days 天';
  }

  @override
  String get settingsLyricsCacheTtlNever => '永不';

  @override
  String settingsClearLyricsCacheCount(int count) {
    return '已快取 $count 首歌詞，清除後將重新取得';
  }

  @override
  String get onboardingSkip => '略過';

  @override
  String get onboardingNext => '下一步';

  @override
  String get onboardingBack => '上一步';

  @override
  String get onboardingStart => '開始使用';

  @override
  String onboardingStepLabel(int current, int total) {
    return '第 $current 步，共 $total 步';
  }

  @override
  String get onboardingAppearanceTitle => '挑個順眼的外觀';

  @override
  String get onboardingAppearanceBody =>
      '主題、材質和強調色隨時能在設定裡更換。柔光玻璃是仿 HyperOS 的霧面玻璃效果，仍在測試中。';

  @override
  String get onboardingConnectTitle => 'Spotify Connect';

  @override
  String get onboardingConnectBody =>
      '開啟後，同一帳戶的手機、電腦和喇叭都能看到 Flutify，可以互相接力播放、遙控。';

  @override
  String get onboardingConnectStatus => '本機狀態';

  @override
  String get onboardingConnectOnline => '已出現在其他裝置的裝置清單裡';

  @override
  String get onboardingConnectPending => '正在加入裝置清單，請稍候';

  @override
  String get onboardingConnectOffline => '暫時連不上 Spotify，連上網路後會自動重試';

  @override
  String get onboardingConnectSignedOut => '登入後，本機就會出現在其他裝置的裝置清單裡';

  @override
  String get onboardingConnectOff => '已停用，其他裝置看不到本機';

  @override
  String get onboardingPlaybackTitle => '播放';

  @override
  String get onboardingPlaybackBody => '每次開啟時的循環方式、清單播完要不要接著播類似的歌曲，都在這裡決定。';

  @override
  String get onboardingLyricsTitle => '歌詞';

  @override
  String get onboardingLyricsBody =>
      'Apple Music 豐富歌詞有逐字掃光和對唱排版，預設停用，想要可以在這裡開啟。歌詞的對齊、字號和來源順序也能先選好。';

  @override
  String get onboardingDeviceTitle => '這台裝置上的功能';

  @override
  String get onboardingDeviceBody => '以下功能只在這台裝置上提供，用不到就直接下一步。';

  @override
  String get onboardingDoneTitle => '都設定好了';

  @override
  String get onboardingDoneBody => '這些隨時都能在設定裡更改。想再看一次引導，可以在設定的「啟動」裡點「入門引導」。';

  @override
  String get settingsOnboarding => '入門引導';

  @override
  String get settingsOnboardingSubtitle => '重新進行一次首次使用時的設定引導';

  @override
  String get superScreenTitle => '超級歌詞';

  @override
  String get superScreenIntro => '整塊螢幕只放歌詞。電腦上直接全螢幕，手機上橫過來看。';

  @override
  String get superScreenOpen => '開啟超級歌詞';

  @override
  String get superScreenExit => '退出超級歌詞';

  @override
  String get superScreenKeepOthers => '這裡收起，其他螢幕繼續顯示';

  @override
  String get superScreenAdjust => '調整';

  @override
  String get superScreenRotate => '把手機橫過來';

  @override
  String get superScreenHelpExitRemote => '連按兩下返回鍵退出';

  @override
  String get superScreenHelpPauseRemote => '確定鍵暫停';

  @override
  String get superScreenHelpSkipRemote => '左右鍵切歌';

  @override
  String get superScreenHelpAdjustRemote => '上下鍵打開調整';

  @override
  String get superScreenHelpExit => '長按，或連按兩下返回鍵退出';

  @override
  String get superScreenHelpExitRear => '長按退出';

  @override
  String get superScreenHelpExitDesktop => '按 Esc、按一下右鍵或長按退出';

  @override
  String get superScreenHelpPause => '按兩下暫停';

  @override
  String superScreenHelpPauseKeys(String keys) {
    return '按兩下或 $keys 暫停';
  }

  @override
  String get superScreenHelpSkip => '左滑下一首，右滑上一首';

  @override
  String superScreenHelpSkipKeys(String keys) {
    return '左滑下一首，右滑上一首，也可以按 $keys';
  }

  @override
  String get superScreenHelpAgain => '點一下，角落會再次顯示這些提示';

  @override
  String get superScreenBackAgain => '再按一次返回鍵退出';

  @override
  String get superScreenEnter => '進入';

  @override
  String get superScreenGuideSkip => '下次不再顯示';

  @override
  String get superScreenReveal => '唱到才出現';

  @override
  String get superScreenRevealSubtitle => '還沒唱到的詞先不顯示，下一句也一起隱藏。只對逐字歌詞生效';

  @override
  String get superScreenShowGuide => '進入前顯示操作說明';

  @override
  String get superScreenOpenApp => '在 Flutify 裡播放歌曲，歌詞會顯示在這裡';

  @override
  String get superScreenMinimal => '極簡';

  @override
  String get superScreenMinimalSubtitle => '只顯示目前這一句，下面的內容全部隱藏';

  @override
  String get superScreenShowPrevious => '上一句';

  @override
  String get superScreenShowNext => '下一句';

  @override
  String get superScreenShowTranslation => '譯文';

  @override
  String get superScreenShowTranslationSubtitle => '需要在歌詞設定裡開啟「社群歌詞翻譯」';

  @override
  String get superScreenShowCover => '封面';

  @override
  String get superScreenShowTitle => '歌名和歌手';

  @override
  String get superScreenShowProgress => '進度條';

  @override
  String get superScreenShowClock => '時鐘';

  @override
  String get superScreenFontScale => '字級';

  @override
  String get superScreenWeight => '字重';

  @override
  String get superScreenWeightRegular => '一般';

  @override
  String get superScreenWeightBold => '粗體';

  @override
  String get superScreenAlign => '對齊';

  @override
  String get superScreenAlignLeft => '左';

  @override
  String get superScreenAlignCenter => '置中';

  @override
  String get superScreenAlignRight => '右';

  @override
  String get superScreenTextColor => '文字顏色';

  @override
  String get superScreenTextColorWhite => '白色';

  @override
  String get superScreenTextColorCover => '封面色';

  @override
  String get superScreenTextColorAccent => '主題色';

  @override
  String get superScreenBackground => '背景';

  @override
  String get superScreenBackgroundFlow => '流動封面';

  @override
  String get superScreenBackgroundColor => '封面色';

  @override
  String get superScreenBackgroundBlack => '純黑';

  @override
  String get superScreenDim => '背景壓暗';

  @override
  String get superScreenMargin => '邊距';

  @override
  String get superScreenAnimation => '換句動畫';

  @override
  String get superScreenAnimationSlide => '滑動';

  @override
  String get superScreenAnimationScale => '縮放';

  @override
  String get superScreenAnimationFade => '淡入';

  @override
  String get superScreenAnimationNone => '無';

  @override
  String get superScreenLead => '歌詞提前';

  @override
  String get superScreenLeadSubtitle => '正數提前，負數延後';

  @override
  String get superScreenDisplays => '其他螢幕';

  @override
  String get superScreenDisplaysSubtitle => '開啟後歌詞會同時顯示在那塊螢幕上';

  @override
  String get superScreenNoDisplays => '沒有偵測到其他螢幕';

  @override
  String superScreenDisplayNumber(int number) {
    return '螢幕 $number';
  }

  @override
  String get superScreenDisplayRear => '手機背面螢幕';

  @override
  String get superScreenDisplayRefused => '系統沒有允許在這塊螢幕上顯示';

  @override
  String get superScreenRearInset => '背面螢幕左側留白';

  @override
  String get superScreenRearInsetSubtitle => '避開相機';

  @override
  String get superScreenRearNote =>
      '背面螢幕要在鎖定前開啟。系統把背面螢幕切回時鐘後，回到 Flutify 會自動重新顯示。';

  @override
  String get superScreenReset => '恢復預設';

  @override
  String get superScreenStop => '關閉超級歌詞';

  @override
  String superScreenOnDisplay(String name) {
    return '超級歌詞正在「$name」上顯示';
  }

  @override
  String get superScreenNewDisplayTitle => '在新螢幕上啟動超級歌詞？';

  @override
  String superScreenNewDisplayBody(String name) {
    return '剛接上「$name」。歌詞會鋪滿那塊螢幕，現在這塊螢幕照常使用。';
  }

  @override
  String get superScreenNewDisplayStart => '啟動';

  @override
  String get superScreenNewDisplayNever => '以後不再詢問';

  @override
  String get superScreenAskNewDisplay => '接上新螢幕時詢問';

  @override
  String get superScreenAskNewDisplaySubtitle => '詢問要不要在那塊螢幕上啟動超級歌詞';

  @override
  String get superScreenDisplaysDesktop =>
      '歌詞只在開啟的螢幕上顯示，現在這塊螢幕照常使用，下次也直接在那邊開啟。退出時在那邊按 Esc、按一下右鍵或長按，或在這邊再點一次電視圖示。關掉開關就改回在這裡全螢幕。';

  @override
  String get settingsOhosSection => '鴻蒙獨佔';

  @override
  String get settingsOhosFooter => '只顯示這台裝置支援的功能。';

  @override
  String get ohosHoldingHand => '智感握姿';

  @override
  String get ohosHoldingHandSubtitle => '左手拿手機時，播放按鈕移到左邊';

  @override
  String get ohosDesktopLyrics => '系統桌面歌詞';

  @override
  String get ohosDesktopLyricsSubtitle => '歌詞懸浮在其他應用程式上面。關掉懸浮視窗後，重新打開這個開關就會再出現';

  @override
  String get ohosControlCenterLyrics => '播控中心歌詞';

  @override
  String get ohosControlCenterLyricsSubtitle => '在系統的播控中心裡看歌詞';

  @override
  String get ohosStandLyrics => '立起來看歌詞';

  @override
  String get ohosStandLyricsSubtitle => '播放時把手機立在桌上，自動開啟超級歌詞，拿起來就關閉';

  @override
  String get ohosContinuation => '換裝置接著聽';

  @override
  String get ohosContinuationSubtitle => '在同一華為帳戶的平板、電腦或手機上，從目前位置接著放';

  @override
  String ohosContinued(String track) {
    return '接著播放「$track」';
  }
}
