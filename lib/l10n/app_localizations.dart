import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ja.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ja'),
    Locale('zh'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  ];

  /// No description provided for @playbackRetryWaiting.
  ///
  /// In zh, this message translates to:
  /// **'网络连接失败，{seconds} 秒后第 {attempt}/{total} 次重试'**
  String playbackRetryWaiting(int attempt, int total, int seconds);

  /// No description provided for @playbackRetryRunning.
  ///
  /// In zh, this message translates to:
  /// **'正在重新连接，第 {attempt}/{total} 次重试'**
  String playbackRetryRunning(int attempt, int total);

  /// No description provided for @playbackRetryThrottled.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 暂时限流，{seconds} 秒后第 {attempt}/{total} 次自动重试'**
  String playbackRetryThrottled(int attempt, int total, int seconds);

  /// No description provided for @appTitle.
  ///
  /// In zh, this message translates to:
  /// **'Flutify'**
  String get appTitle;

  /// No description provided for @shellBack.
  ///
  /// In zh, this message translates to:
  /// **'返回'**
  String get shellBack;

  /// No description provided for @shellForward.
  ///
  /// In zh, this message translates to:
  /// **'前进'**
  String get shellForward;

  /// No description provided for @shellHome.
  ///
  /// In zh, this message translates to:
  /// **'主页'**
  String get shellHome;

  /// No description provided for @shellSearchShortcut.
  ///
  /// In zh, this message translates to:
  /// **'Ctrl K'**
  String get shellSearchShortcut;

  /// No description provided for @shellAccountMenu.
  ///
  /// In zh, this message translates to:
  /// **'帐号'**
  String get shellAccountMenu;

  /// No description provided for @shellCollapseLibrary.
  ///
  /// In zh, this message translates to:
  /// **'折叠音乐库'**
  String get shellCollapseLibrary;

  /// No description provided for @shellExpandLibrary.
  ///
  /// In zh, this message translates to:
  /// **'展开音乐库'**
  String get shellExpandLibrary;

  /// No description provided for @shellPlaybackStatus.
  ///
  /// In zh, this message translates to:
  /// **'播放状态'**
  String get shellPlaybackStatus;

  /// No description provided for @shellHidePanel.
  ///
  /// In zh, this message translates to:
  /// **'隐藏'**
  String get shellHidePanel;

  /// No description provided for @shellAboutArtist.
  ///
  /// In zh, this message translates to:
  /// **'关于艺人'**
  String get shellAboutArtist;

  /// No description provided for @shellMonthlyFollowers.
  ///
  /// In zh, this message translates to:
  /// **'{count} 位粉丝'**
  String shellMonthlyFollowers(String count);

  /// No description provided for @shellSignInTitle.
  ///
  /// In zh, this message translates to:
  /// **'登录后查看你的音乐库'**
  String get shellSignInTitle;

  /// No description provided for @shellSignInMessage.
  ///
  /// In zh, this message translates to:
  /// **'收藏的歌单、专辑和艺人会显示在这里。'**
  String get shellSignInMessage;

  /// No description provided for @shellSignIn.
  ///
  /// In zh, this message translates to:
  /// **'登录'**
  String get shellSignIn;

  /// No description provided for @windowMinimize.
  ///
  /// In zh, this message translates to:
  /// **'最小化'**
  String get windowMinimize;

  /// No description provided for @windowMaximize.
  ///
  /// In zh, this message translates to:
  /// **'最大化'**
  String get windowMaximize;

  /// No description provided for @windowRestore.
  ///
  /// In zh, this message translates to:
  /// **'向下还原'**
  String get windowRestore;

  /// No description provided for @windowClose.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get windowClose;

  /// No description provided for @menuPlayback.
  ///
  /// In zh, this message translates to:
  /// **'播放'**
  String get menuPlayback;

  /// No description provided for @menuNavigate.
  ///
  /// In zh, this message translates to:
  /// **'浏览'**
  String get menuNavigate;

  /// No description provided for @menuEdit.
  ///
  /// In zh, this message translates to:
  /// **'编辑'**
  String get menuEdit;

  /// No description provided for @menuUndo.
  ///
  /// In zh, this message translates to:
  /// **'撤消'**
  String get menuUndo;

  /// No description provided for @menuRedo.
  ///
  /// In zh, this message translates to:
  /// **'重做'**
  String get menuRedo;

  /// No description provided for @menuCut.
  ///
  /// In zh, this message translates to:
  /// **'剪切'**
  String get menuCut;

  /// No description provided for @menuCopy.
  ///
  /// In zh, this message translates to:
  /// **'复制'**
  String get menuCopy;

  /// No description provided for @menuPaste.
  ///
  /// In zh, this message translates to:
  /// **'粘贴'**
  String get menuPaste;

  /// No description provided for @menuSelectAll.
  ///
  /// In zh, this message translates to:
  /// **'选择全部'**
  String get menuSelectAll;

  /// No description provided for @menuWindow.
  ///
  /// In zh, this message translates to:
  /// **'窗口'**
  String get menuWindow;

  /// No description provided for @menuSettings.
  ///
  /// In zh, this message translates to:
  /// **'设置…'**
  String get menuSettings;

  /// No description provided for @commonCancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get commonCancel;

  /// No description provided for @commonCreate.
  ///
  /// In zh, this message translates to:
  /// **'创建'**
  String get commonCreate;

  /// No description provided for @commonDone.
  ///
  /// In zh, this message translates to:
  /// **'完成'**
  String get commonDone;

  /// No description provided for @commonClose.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get commonClose;

  /// No description provided for @commonClear.
  ///
  /// In zh, this message translates to:
  /// **'清除'**
  String get commonClear;

  /// No description provided for @commonRemove.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get commonRemove;

  /// No description provided for @commonRetry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get commonRetry;

  /// 分页列表加载下一页的按钮
  ///
  /// In zh, this message translates to:
  /// **'加载更多'**
  String get commonLoadMore;

  /// No description provided for @commonMoreOptions.
  ///
  /// In zh, this message translates to:
  /// **'更多选项'**
  String get commonMoreOptions;

  /// No description provided for @commonShowAll.
  ///
  /// In zh, this message translates to:
  /// **'显示全部'**
  String get commonShowAll;

  /// No description provided for @commonSeeMore.
  ///
  /// In zh, this message translates to:
  /// **'查看更多'**
  String get commonSeeMore;

  /// No description provided for @commonShowLess.
  ///
  /// In zh, this message translates to:
  /// **'收起'**
  String get commonShowLess;

  /// No description provided for @commonSettings.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get commonSettings;

  /// No description provided for @commonShare.
  ///
  /// In zh, this message translates to:
  /// **'分享'**
  String get commonShare;

  /// 副标题中两段信息的连接，如「歌单 · Spotify」
  ///
  /// In zh, this message translates to:
  /// **'{first} · {second}'**
  String subtitleJoin(String first, String second);

  /// No description provided for @navHome.
  ///
  /// In zh, this message translates to:
  /// **'主页'**
  String get navHome;

  /// No description provided for @navSearch.
  ///
  /// In zh, this message translates to:
  /// **'搜索'**
  String get navSearch;

  /// No description provided for @navLibrary.
  ///
  /// In zh, this message translates to:
  /// **'音乐库'**
  String get navLibrary;

  /// No description provided for @typeTrack.
  ///
  /// In zh, this message translates to:
  /// **'歌曲'**
  String get typeTrack;

  /// No description provided for @typeArtist.
  ///
  /// In zh, this message translates to:
  /// **'艺人'**
  String get typeArtist;

  /// No description provided for @typePlaylist.
  ///
  /// In zh, this message translates to:
  /// **'歌单'**
  String get typePlaylist;

  /// No description provided for @typePodcast.
  ///
  /// In zh, this message translates to:
  /// **'播客'**
  String get typePodcast;

  /// No description provided for @podcastEpisodeCount.
  ///
  /// In zh, this message translates to:
  /// **'{count, plural, other{{count} 集}}'**
  String podcastEpisodeCount(int count);

  /// No description provided for @podcastPlayed.
  ///
  /// In zh, this message translates to:
  /// **'已播放'**
  String get podcastPlayed;

  /// No description provided for @podcastResumeFrom.
  ///
  /// In zh, this message translates to:
  /// **'播至 {position}'**
  String podcastResumeFrom(String position);

  /// No description provided for @podcastEmpty.
  ///
  /// In zh, this message translates to:
  /// **'这个节目暂时没有单集'**
  String get podcastEmpty;

  /// No description provided for @podcastLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'节目加载失败，请检查网络后重试'**
  String get podcastLoadFailed;

  /// No description provided for @typeAlbum.
  ///
  /// In zh, this message translates to:
  /// **'专辑'**
  String get typeAlbum;

  /// No description provided for @typeSingle.
  ///
  /// In zh, this message translates to:
  /// **'单曲'**
  String get typeSingle;

  /// No description provided for @typeCompilation.
  ///
  /// In zh, this message translates to:
  /// **'精选辑'**
  String get typeCompilation;

  /// No description provided for @filterAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get filterAll;

  /// No description provided for @filterMusic.
  ///
  /// In zh, this message translates to:
  /// **'音乐'**
  String get filterMusic;

  /// No description provided for @filterPodcasts.
  ///
  /// In zh, this message translates to:
  /// **'播客'**
  String get filterPodcasts;

  /// No description provided for @filterSongs.
  ///
  /// In zh, this message translates to:
  /// **'歌曲'**
  String get filterSongs;

  /// No description provided for @filterArtists.
  ///
  /// In zh, this message translates to:
  /// **'艺人'**
  String get filterArtists;

  /// No description provided for @filterPlaylists.
  ///
  /// In zh, this message translates to:
  /// **'歌单'**
  String get filterPlaylists;

  /// No description provided for @filterAlbums.
  ///
  /// In zh, this message translates to:
  /// **'专辑'**
  String get filterAlbums;

  /// No description provided for @songCount.
  ///
  /// In zh, this message translates to:
  /// **'{count, plural, other{{count} 首歌曲}}'**
  String songCount(int count);

  /// 分页加载的长歌单尚未加载完时，跟在总曲目数后面显示已加载多少首，如「1200 首歌曲 · 已加载 300 首」
  ///
  /// In zh, this message translates to:
  /// **'已加载 {count} 首'**
  String songCountLoaded(int count);

  /// 粉丝数，count 为已格式化的紧凑数字（如 1.2 万）
  ///
  /// In zh, this message translates to:
  /// **'{count} 位粉丝'**
  String followerCount(String count);

  /// No description provided for @durationHoursMinutes.
  ///
  /// In zh, this message translates to:
  /// **'{hours} 小时 {minutes} 分钟'**
  String durationHoursMinutes(int hours, int minutes);

  /// No description provided for @durationMinutesSeconds.
  ///
  /// In zh, this message translates to:
  /// **'{minutes} 分 {seconds} 秒'**
  String durationMinutesSeconds(int minutes, int seconds);

  /// 歌曲数与总时长的连接，如「12 首歌曲，45 分 12 秒」
  ///
  /// In zh, this message translates to:
  /// **'{count}，{duration}'**
  String countAndDuration(String count, String duration);

  /// No description provided for @greetingMorning.
  ///
  /// In zh, this message translates to:
  /// **'早晨'**
  String get greetingMorning;

  /// No description provided for @greetingAfternoon.
  ///
  /// In zh, this message translates to:
  /// **'下午好'**
  String get greetingAfternoon;

  /// No description provided for @greetingEvening.
  ///
  /// In zh, this message translates to:
  /// **'晚上好'**
  String get greetingEvening;

  /// No description provided for @likedSongs.
  ///
  /// In zh, this message translates to:
  /// **'已点赞的歌曲'**
  String get likedSongs;

  /// No description provided for @likedSongsDescription.
  ///
  /// In zh, this message translates to:
  /// **'你喜欢的所有歌曲都在这里。'**
  String get likedSongsDescription;

  /// No description provided for @playlistPlayingCachedCopy.
  ///
  /// In zh, this message translates to:
  /// **'歌单没能刷新，先按本机缓存播放'**
  String get playlistPlayingCachedCopy;

  /// No description provided for @likeAdd.
  ///
  /// In zh, this message translates to:
  /// **'添加到已点赞的歌曲'**
  String get likeAdd;

  /// No description provided for @likeRemove.
  ///
  /// In zh, this message translates to:
  /// **'从已点赞的歌曲中删除'**
  String get likeRemove;

  /// No description provided for @libraryAdd.
  ///
  /// In zh, this message translates to:
  /// **'收藏至音乐库'**
  String get libraryAdd;

  /// No description provided for @libraryRemove.
  ///
  /// In zh, this message translates to:
  /// **'从音乐库中删除'**
  String get libraryRemove;

  /// No description provided for @homeLoadFailedTitle.
  ///
  /// In zh, this message translates to:
  /// **'无法加载推荐内容'**
  String get homeLoadFailedTitle;

  /// No description provided for @homeLoadFailedMessage.
  ///
  /// In zh, this message translates to:
  /// **'请稍后重试。'**
  String get homeLoadFailedMessage;

  /// 首页推荐查询已失效时的升级提示
  ///
  /// In zh, this message translates to:
  /// **'推荐接口已更新，请更新 Flutify 后重试。'**
  String get homeUpdateRequired;

  /// 可选 Desktop 授权失效后切换回 Web 会话的提示
  ///
  /// In zh, this message translates to:
  /// **'Desktop 授权已失效，已切换至 Web API。可在播放设置中重新授权。'**
  String get desktopGrantFallback;

  /// 附加授权有效，播放使用 Desktop API
  ///
  /// In zh, this message translates to:
  /// **'Desktop API 已启用'**
  String get desktopPlaybackActive;

  /// 用户关闭了 Desktop API 播放开关
  ///
  /// In zh, this message translates to:
  /// **'Desktop API 播放已关闭'**
  String get desktopPlaybackDisabled;

  /// 未登录且没有可用的播放授权
  ///
  /// In zh, this message translates to:
  /// **'请先登录 Spotify'**
  String get desktopPlaybackSignedOut;

  /// 已失效的附加授权已清除，仍保留 Web 登录
  ///
  /// In zh, this message translates to:
  /// **'授权已失效，当前使用 Web API'**
  String get desktopPlaybackFallback;

  /// 已登录 Web，还没有匹配的附加授权
  ///
  /// In zh, this message translates to:
  /// **'尚未授权，当前使用 Web API'**
  String get desktopPlaybackWeb;

  /// 独立 Desktop 登录不提供可选的播放授权
  ///
  /// In zh, this message translates to:
  /// **'播放尚未授权，请扫码授权'**
  String get desktopPlaybackNeedsGrant;

  /// 浏览器或扫码授权正在进行
  ///
  /// In zh, this message translates to:
  /// **'正在授权 Desktop API…'**
  String get desktopPlaybackAuthorizing;

  /// 重新申请已失效的附加授权
  ///
  /// In zh, this message translates to:
  /// **'正在重新授权 Desktop API…'**
  String get desktopPlaybackReauthorizing;

  /// 使用已保存的授权自动刷新令牌
  ///
  /// In zh, this message translates to:
  /// **'正在刷新 Desktop API 令牌…'**
  String get desktopPlaybackRefreshing;

  /// No description provided for @authSessionExpiredTitle.
  ///
  /// In zh, this message translates to:
  /// **'登录已过期'**
  String get authSessionExpiredTitle;

  /// No description provided for @authSessionExpiredMessage.
  ///
  /// In zh, this message translates to:
  /// **'当前登录已失效，请重新登录 Spotify。'**
  String get authSessionExpiredMessage;

  /// No description provided for @authSignInAgain.
  ///
  /// In zh, this message translates to:
  /// **'重新登录'**
  String get authSignInAgain;

  /// No description provided for @homeEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'这里暂时没有内容'**
  String get homeEmptyTitle;

  /// No description provided for @homeEmptyMessage.
  ///
  /// In zh, this message translates to:
  /// **'换个筛选标签看看，或稍后再来。'**
  String get homeEmptyMessage;

  /// No description provided for @homeClearFilter.
  ///
  /// In zh, this message translates to:
  /// **'清除筛选条件'**
  String get homeClearFilter;

  /// No description provided for @homePodcastUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'暂不支持播客，敬请期待'**
  String get homePodcastUnsupported;

  /// No description provided for @homeTypePodcast.
  ///
  /// In zh, this message translates to:
  /// **'播客'**
  String get homeTypePodcast;

  /// No description provided for @homeTypeEpisode.
  ///
  /// In zh, this message translates to:
  /// **'单集'**
  String get homeTypeEpisode;

  /// No description provided for @searchHint.
  ///
  /// In zh, this message translates to:
  /// **'你想听什么？'**
  String get searchHint;

  /// No description provided for @searchRecent.
  ///
  /// In zh, this message translates to:
  /// **'最近的搜索记录'**
  String get searchRecent;

  /// No description provided for @searchClearAll.
  ///
  /// In zh, this message translates to:
  /// **'全部清除'**
  String get searchClearAll;

  /// No description provided for @searchBrowseAll.
  ///
  /// In zh, this message translates to:
  /// **'浏览全部'**
  String get searchBrowseAll;

  /// 搜索页官方发现流入口的默认标题（服务端未给标题时使用）
  ///
  /// In zh, this message translates to:
  /// **'发现新内容'**
  String get watchFeedDiscoverTitle;

  /// 发现流试听期间在系统媒体卡片和任务栏歌词上标注的来源标签
  ///
  /// In zh, this message translates to:
  /// **'发现流'**
  String get watchFeedBadge;

  /// 发现流轻点暂停后中央播放图标的无障碍标签
  ///
  /// In zh, this message translates to:
  /// **'已暂停，轻点继续播放'**
  String get watchFeedPaused;

  /// 发现流顶栏静音按钮提示
  ///
  /// In zh, this message translates to:
  /// **'静音'**
  String get watchFeedMute;

  /// 发现流顶栏取消静音按钮提示
  ///
  /// In zh, this message translates to:
  /// **'取消静音'**
  String get watchFeedUnmute;

  /// 桌面版发现流艺人行：月度听众数
  ///
  /// In zh, this message translates to:
  /// **'{count} 位月度听众'**
  String watchFeedMonthlyListeners(String count);

  /// 艺人 / 专辑 / 歌单页操作行里发现流入口按钮的提示
  ///
  /// In zh, this message translates to:
  /// **'用短视频探索「{name}」'**
  String watchFeedEntityTooltip(String name);

  /// No description provided for @searchCategoriesFailedTitle.
  ///
  /// In zh, this message translates to:
  /// **'无法加载分类'**
  String get searchCategoriesFailedTitle;

  /// No description provided for @searchCategoriesFailedMessage.
  ///
  /// In zh, this message translates to:
  /// **'请检查网络连接后重试。'**
  String get searchCategoriesFailedMessage;

  /// 搜索请求失败的标题，与没有匹配结果区分
  ///
  /// In zh, this message translates to:
  /// **'无法加载搜索结果'**
  String get searchFailedTitle;

  /// 搜索首次加载或续页失败时的提示
  ///
  /// In zh, this message translates to:
  /// **'请检查网络连接后重试，已加载的结果会保留。'**
  String get searchFailedMessage;

  /// No description provided for @searchNoResultsTitle.
  ///
  /// In zh, this message translates to:
  /// **'未找到与“{query}”相关的结果'**
  String searchNoResultsTitle(String query);

  /// No description provided for @searchNoResultsMessage.
  ///
  /// In zh, this message translates to:
  /// **'请检查拼写，或换个关键词试试。'**
  String get searchNoResultsMessage;

  /// No description provided for @searchFilterEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'该分类下暂无结果'**
  String get searchFilterEmptyTitle;

  /// No description provided for @searchFilterEmptyMessage.
  ///
  /// In zh, this message translates to:
  /// **'换个筛选条件，查看更多结果。'**
  String get searchFilterEmptyMessage;

  /// No description provided for @searchCategoryMix.
  ///
  /// In zh, this message translates to:
  /// **'{name} 精选'**
  String searchCategoryMix(String name);

  /// No description provided for @searchCategoryMixDescription.
  ///
  /// In zh, this message translates to:
  /// **'精选 {name} 好歌，新鲜好听。'**
  String searchCategoryMixDescription(String name);

  /// No description provided for @librarySearchHint.
  ///
  /// In zh, this message translates to:
  /// **'在音乐库中搜索'**
  String get librarySearchHint;

  /// No description provided for @libraryCloseSearch.
  ///
  /// In zh, this message translates to:
  /// **'关闭搜索'**
  String get libraryCloseSearch;

  /// No description provided for @libraryCreatePlaylist.
  ///
  /// In zh, this message translates to:
  /// **'创建歌单'**
  String get libraryCreatePlaylist;

  /// No description provided for @libraryClearFilter.
  ///
  /// In zh, this message translates to:
  /// **'清除筛选条件'**
  String get libraryClearFilter;

  /// No description provided for @librarySortRecent.
  ///
  /// In zh, this message translates to:
  /// **'最近添加的内容'**
  String get librarySortRecent;

  /// No description provided for @librarySortAlphabetical.
  ///
  /// In zh, this message translates to:
  /// **'按字母顺序'**
  String get librarySortAlphabetical;

  /// No description provided for @libraryListView.
  ///
  /// In zh, this message translates to:
  /// **'列表视图'**
  String get libraryListView;

  /// No description provided for @libraryGridView.
  ///
  /// In zh, this message translates to:
  /// **'网格视图'**
  String get libraryGridView;

  /// 音乐库下载列表标题
  ///
  /// In zh, this message translates to:
  /// **'已下载的歌曲'**
  String get downloadedSongs;

  /// 本机没有已下载歌曲时的说明
  ///
  /// In zh, this message translates to:
  /// **'从歌曲的更多菜单选择「下载歌曲和歌词」，保存的音频会显示在这里。'**
  String get downloadsEmpty;

  /// 下载页顶部的说明：只收 Flutify 下载的歌，不是本地音乐播放器
  ///
  /// In zh, this message translates to:
  /// **'仅限在 Flutify 中下载的歌曲，不能添加或播放其他音频文件。'**
  String get downloadsOnlyNote;

  /// 音乐库里下载列表的副标题，跟在歌曲数后面
  ///
  /// In zh, this message translates to:
  /// **'仅限 Flutify 下载'**
  String get downloadsOnlyShort;

  /// 搜索下载列表的提示
  ///
  /// In zh, this message translates to:
  /// **'搜索歌曲或艺人'**
  String get downloadSearch;

  /// 歌曲行的下载进度提示
  ///
  /// In zh, this message translates to:
  /// **'下载中'**
  String get songDownloading;

  /// 歌曲行的下载完成提示
  ///
  /// In zh, this message translates to:
  /// **'已下载'**
  String get songDownloaded;

  /// 下载列表顺序保存失败时的提示
  ///
  /// In zh, this message translates to:
  /// **'无法保存歌曲顺序，请重试。'**
  String get downloadOrderFailed;

  /// 从设备移除下载的音频
  ///
  /// In zh, this message translates to:
  /// **'移除下载'**
  String get downloadRemove;

  /// 确认移除下载的音频文件
  ///
  /// In zh, this message translates to:
  /// **'将从设备删除以下音频文件。歌词文件和音乐库收藏会保留。'**
  String get downloadRemoveMessage;

  /// 移除下载失败时的提示
  ///
  /// In zh, this message translates to:
  /// **'无法移除下载，请检查文件是否正在使用。'**
  String get downloadRemoveFailed;

  /// No description provided for @libraryEmptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'这里还没有内容'**
  String get libraryEmptyTitle;

  /// No description provided for @libraryEmptyMessage.
  ///
  /// In zh, this message translates to:
  /// **'收藏的歌单、艺人和专辑会显示在这里。'**
  String get libraryEmptyMessage;

  /// No description provided for @libraryNewPlaylistName.
  ///
  /// In zh, this message translates to:
  /// **'我的歌单 #{number}'**
  String libraryNewPlaylistName(int number);

  /// No description provided for @playlistDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除歌单'**
  String get playlistDelete;

  /// No description provided for @playlistLikedEmpty.
  ///
  /// In zh, this message translates to:
  /// **'你点赞的歌曲会显示在这里。\n点按爱心图标即可收藏歌曲。'**
  String get playlistLikedEmpty;

  /// No description provided for @playlistOwnEmpty.
  ///
  /// In zh, this message translates to:
  /// **'来为你的歌单找些歌曲吧。\n在任意歌曲的菜单中选择“添加到歌单”。'**
  String get playlistOwnEmpty;

  /// No description provided for @playlistEmpty.
  ///
  /// In zh, this message translates to:
  /// **'这个歌单还没有歌曲。'**
  String get playlistEmpty;

  /// No description provided for @albumNoTracks.
  ///
  /// In zh, this message translates to:
  /// **'这张专辑暂无可播放的曲目。'**
  String get albumNoTracks;

  /// No description provided for @albumMoreBy.
  ///
  /// In zh, this message translates to:
  /// **'{name} 的更多作品'**
  String albumMoreBy(String name);

  /// No description provided for @artistPopular.
  ///
  /// In zh, this message translates to:
  /// **'热门歌曲'**
  String get artistPopular;

  /// No description provided for @artistNoPopular.
  ///
  /// In zh, this message translates to:
  /// **'暂无热门歌曲。'**
  String get artistNoPopular;

  /// 艺人专辑二级页面的空列表提示
  ///
  /// In zh, this message translates to:
  /// **'暂无可显示的专辑。'**
  String get artistNoAlbums;

  /// 艺人歌曲二级页面的空列表提示
  ///
  /// In zh, this message translates to:
  /// **'暂无可显示的歌曲。'**
  String get artistNoSongs;

  /// No description provided for @artistDiscography.
  ///
  /// In zh, this message translates to:
  /// **'唱片目录'**
  String get artistDiscography;

  /// No description provided for @artistFollow.
  ///
  /// In zh, this message translates to:
  /// **'关注'**
  String get artistFollow;

  /// No description provided for @artistFollowing.
  ///
  /// In zh, this message translates to:
  /// **'关注中'**
  String get artistFollowing;

  /// 艺人页分区标题：最近一次发行
  ///
  /// In zh, this message translates to:
  /// **'最新发布'**
  String get artistLatestRelease;

  /// No description provided for @artistAlbums.
  ///
  /// In zh, this message translates to:
  /// **'专辑'**
  String get artistAlbums;

  /// 艺人页分区标题：单曲与 EP
  ///
  /// In zh, this message translates to:
  /// **'单曲和 EP'**
  String get artistSingles;

  /// 艺人页分区标题：类似艺人
  ///
  /// In zh, this message translates to:
  /// **'粉丝也喜欢'**
  String get artistRelated;

  /// No description provided for @artistAbout.
  ///
  /// In zh, this message translates to:
  /// **'关于'**
  String get artistAbout;

  /// 艺人页右上角「更多」菜单：打开以该艺人为种子的电台歌单（与网页版 contextmenu.go-to-artist-radio 文案一致）
  ///
  /// In zh, this message translates to:
  /// **'转至艺人电台'**
  String get artistGoToRadio;

  /// 艺人页分区标题：以该艺人为主打的歌单（网页版 artist-page.featuring），name 为艺人名
  ///
  /// In zh, this message translates to:
  /// **'演出者：{name}'**
  String artistFeaturing(String name);

  /// 艺人页分区标题：听众通过这些歌单发现该艺人（网页版 artist-page.discovered-on）
  ///
  /// In zh, this message translates to:
  /// **'含有此艺人的歌单'**
  String get artistDiscoveredOn;

  /// 提示：该艺人没有电台歌单
  ///
  /// In zh, this message translates to:
  /// **'这位艺人暂时没有艺人电台'**
  String get artistRadioUnavailable;

  /// 提示：取艺人电台失败
  ///
  /// In zh, this message translates to:
  /// **'无法开始艺人电台，请稍后重试'**
  String get artistRadioFailed;

  /// 月听众数，count 为已格式化的紧凑数字（如 1.2 万）
  ///
  /// In zh, this message translates to:
  /// **'{count} 位月听众'**
  String artistMonthlyListeners(String count);

  /// No description provided for @playingFromPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'正在播放歌单'**
  String get playingFromPlaylist;

  /// No description provided for @playingFromAlbum.
  ///
  /// In zh, this message translates to:
  /// **'正在播放专辑'**
  String get playingFromAlbum;

  /// No description provided for @playingFromArtist.
  ///
  /// In zh, this message translates to:
  /// **'正在播放艺人'**
  String get playingFromArtist;

  /// No description provided for @playingFromSearch.
  ///
  /// In zh, this message translates to:
  /// **'正在播放搜索结果'**
  String get playingFromSearch;

  /// No description provided for @playingFromLibrary.
  ///
  /// In zh, this message translates to:
  /// **'正在播放音乐库'**
  String get playingFromLibrary;

  /// 全屏播放器顶部：单曲播放（分享链接等），下一行是歌名
  ///
  /// In zh, this message translates to:
  /// **'正在播放歌曲'**
  String get playingSong;

  /// No description provided for @playingFromPodcast.
  ///
  /// In zh, this message translates to:
  /// **'正在播放播客'**
  String get playingFromPodcast;

  /// 全屏播放器顶部：歌曲电台，下一行是种子歌曲名
  ///
  /// In zh, this message translates to:
  /// **'正在播放电台'**
  String get playingFromRadio;

  /// 全屏播放器顶部：当前曲目来自「加入播放队列」
  ///
  /// In zh, this message translates to:
  /// **'正在播放队列'**
  String get playingFromQueue;

  /// No description provided for @playingFromFeed.
  ///
  /// In zh, this message translates to:
  /// **'正在播放发现流'**
  String get playingFromFeed;

  /// 全屏播放器顶部：列表播完后自动续播推荐的歌曲
  ///
  /// In zh, this message translates to:
  /// **'为你推荐'**
  String get playingAutoplay;

  /// No description provided for @nowPlaying.
  ///
  /// In zh, this message translates to:
  /// **'当前播放'**
  String get nowPlaying;

  /// No description provided for @openNowPlaying.
  ///
  /// In zh, this message translates to:
  /// **'打开正在播放'**
  String get openNowPlaying;

  /// No description provided for @playerNothingPlayingTitle.
  ///
  /// In zh, this message translates to:
  /// **'当前没有播放内容'**
  String get playerNothingPlayingTitle;

  /// No description provided for @playerNothingPlayingMessage.
  ///
  /// In zh, this message translates to:
  /// **'选择一首歌曲、专辑或歌单，开始收听吧。'**
  String get playerNothingPlayingMessage;

  /// No description provided for @playerIdleHint.
  ///
  /// In zh, this message translates to:
  /// **'暂无播放 — 挑点音乐来听吧'**
  String get playerIdleHint;

  /// No description provided for @playerThisDevice.
  ///
  /// In zh, this message translates to:
  /// **'正在本设备上收听'**
  String get playerThisDevice;

  /// No description provided for @playerShuffleOn.
  ///
  /// In zh, this message translates to:
  /// **'开启随机播放'**
  String get playerShuffleOn;

  /// No description provided for @playerShuffleOff.
  ///
  /// In zh, this message translates to:
  /// **'关闭随机播放'**
  String get playerShuffleOff;

  /// No description provided for @playerRepeatOn.
  ///
  /// In zh, this message translates to:
  /// **'开启循环播放'**
  String get playerRepeatOn;

  /// No description provided for @playerRepeatOneOn.
  ///
  /// In zh, this message translates to:
  /// **'开启单曲循环'**
  String get playerRepeatOneOn;

  /// No description provided for @playerRepeatOff.
  ///
  /// In zh, this message translates to:
  /// **'关闭循环播放'**
  String get playerRepeatOff;

  /// No description provided for @playerNext.
  ///
  /// In zh, this message translates to:
  /// **'下一首'**
  String get playerNext;

  /// No description provided for @playerPrevious.
  ///
  /// In zh, this message translates to:
  /// **'上一首'**
  String get playerPrevious;

  /// No description provided for @playerMute.
  ///
  /// In zh, this message translates to:
  /// **'静音'**
  String get playerMute;

  /// No description provided for @playerUnmute.
  ///
  /// In zh, this message translates to:
  /// **'取消静音'**
  String get playerUnmute;

  /// No description provided for @playerLyricsFullscreen.
  ///
  /// In zh, this message translates to:
  /// **'全屏歌词'**
  String get playerLyricsFullscreen;

  /// No description provided for @playerSwipeHint.
  ///
  /// In zh, this message translates to:
  /// **'左右滑动封面切换歌曲'**
  String get playerSwipeHint;

  /// No description provided for @playbackErrorSignIn.
  ///
  /// In zh, this message translates to:
  /// **'登录后才能播放'**
  String get playbackErrorSignIn;

  /// No description provided for @playbackErrorWebSignIn.
  ///
  /// In zh, this message translates to:
  /// **'全曲播放需要先完成 Web 登录'**
  String get playbackErrorWebSignIn;

  /// No description provided for @webLoginAction.
  ///
  /// In zh, this message translates to:
  /// **'Web 登录'**
  String get webLoginAction;

  /// No description provided for @webLoginSuccess.
  ///
  /// In zh, this message translates to:
  /// **'Web 登录成功，全曲播放已就绪'**
  String get webLoginSuccess;

  /// No description provided for @playbackErrorUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'「{track}」暂时无法播放'**
  String playbackErrorUnavailable(String track);

  /// No description provided for @playbackErrorSkipped.
  ///
  /// In zh, this message translates to:
  /// **'「{track}」暂时无法播放，已跳过'**
  String playbackErrorSkipped(String track);

  /// No description provided for @playbackErrorNetwork.
  ///
  /// In zh, this message translates to:
  /// **'「{track}」加载失败，请检查网络'**
  String playbackErrorNetwork(String track);

  /// No description provided for @playbackErrorThrottled.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 暂时限流，「{track}」没能播放，请过几分钟再试'**
  String playbackErrorThrottled(String track);

  /// No description provided for @playbackErrorLicenseRefused.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 拒绝了「{track}」的播放许可，换网络或重新登录后再试'**
  String playbackErrorLicenseRefused(String track);

  /// No description provided for @playbackErrorWebViewOutdated.
  ///
  /// In zh, this message translates to:
  /// **'歌曲放不出来，很可能是 WebView2 太旧（{version}）。更新后重启 Flutify 再试'**
  String playbackErrorWebViewOutdated(String version);

  /// No description provided for @playbackErrorWebViewUpdate.
  ///
  /// In zh, this message translates to:
  /// **'更新 WebView2'**
  String get playbackErrorWebViewUpdate;

  /// No description provided for @playbackErrorRegionBlocked.
  ///
  /// In zh, this message translates to:
  /// **'当前网络出口在中国大陆，Spotify 无法播放。请切换节点后重试'**
  String get playbackErrorRegionBlocked;

  /// No description provided for @regionCheckSectionTitle.
  ///
  /// In zh, this message translates to:
  /// **'网络地区检测'**
  String get regionCheckSectionTitle;

  /// No description provided for @regionCheckSectionSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'登录与播放前先确认网络出口，检测到中国大陆就停下列表'**
  String get regionCheckSectionSubtitle;

  /// No description provided for @regionCheckEnabled.
  ///
  /// In zh, this message translates to:
  /// **'启用地区检测'**
  String get regionCheckEnabled;

  /// No description provided for @regionCheckEnabledHint.
  ///
  /// In zh, this message translates to:
  /// **'关闭后不再发起任何检测，也不拦截登录与播放'**
  String get regionCheckEnabledHint;

  /// No description provided for @regionCheckOnNetworkChange.
  ///
  /// In zh, this message translates to:
  /// **'网络变动时自动复查'**
  String get regionCheckOnNetworkChange;

  /// No description provided for @regionCheckOnNetworkChangeHint.
  ///
  /// In zh, this message translates to:
  /// **'切换 Wi-Fi / 代理后重新检测；关闭则只在起播时沿用上次结果'**
  String get regionCheckOnNetworkChangeHint;

  /// No description provided for @regionCheckSkipThisRun.
  ///
  /// In zh, this message translates to:
  /// **'本次打开跳过检测'**
  String get regionCheckSkipThisRun;

  /// No description provided for @regionCheckSkipThisRunHint.
  ///
  /// In zh, this message translates to:
  /// **'只在本次运行生效，下次启动恢复检测'**
  String get regionCheckSkipThisRunHint;

  /// 地区拦截底部提示里的短按钮文案（底部靠右显示）：跳过本次运行的检测
  ///
  /// In zh, this message translates to:
  /// **'跳过本次'**
  String get playbackErrorRegionSkipAction;

  /// No description provided for @playbackErrorWidevine.
  ///
  /// In zh, this message translates to:
  /// **'「{track}」无法解密播放：此设备缺少 Widevine 组件'**
  String playbackErrorWidevine(String track);

  /// No description provided for @playbackErrorFairPlay.
  ///
  /// In zh, this message translates to:
  /// **'「{track}」无法解密播放：此设备无法创建 FairPlay 会话'**
  String playbackErrorFairPlay(String track);

  /// No description provided for @playbackErrorAutoPaused.
  ///
  /// In zh, this message translates to:
  /// **'连续 {count} 首无法播放，已暂停'**
  String playbackErrorAutoPaused(int count);

  /// No description provided for @detailSignInRequired.
  ///
  /// In zh, this message translates to:
  /// **'登录后即可查看这里的内容'**
  String get detailSignInRequired;

  /// No description provided for @detailLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'暂时无法加载，请检查网络后重试'**
  String get detailLoadFailed;

  /// No description provided for @queueTitle.
  ///
  /// In zh, this message translates to:
  /// **'队列'**
  String get queueTitle;

  /// No description provided for @queueNextInQueue.
  ///
  /// In zh, this message translates to:
  /// **'队列中的下一首歌'**
  String get queueNextInQueue;

  /// No description provided for @queueClear.
  ///
  /// In zh, this message translates to:
  /// **'清空队列'**
  String get queueClear;

  /// No description provided for @queueNextUp.
  ///
  /// In zh, this message translates to:
  /// **'接下来播放'**
  String get queueNextUp;

  /// No description provided for @queueNextFrom.
  ///
  /// In zh, this message translates to:
  /// **'接下来播放：{name}'**
  String queueNextFrom(String name);

  /// No description provided for @queueEmpty.
  ///
  /// In zh, this message translates to:
  /// **'队列中暂无待播歌曲'**
  String get queueEmpty;

  /// No description provided for @lyricsTitle.
  ///
  /// In zh, this message translates to:
  /// **'歌词'**
  String get lyricsTitle;

  /// No description provided for @lyricsNotPlaying.
  ///
  /// In zh, this message translates to:
  /// **'未在播放'**
  String get lyricsNotPlaying;

  /// No description provided for @lyricsNothingPlayingMessage.
  ///
  /// In zh, this message translates to:
  /// **'播放一首歌曲，即可在这里查看歌词。'**
  String get lyricsNothingPlayingMessage;

  /// No description provided for @lyricsUnavailableTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂无歌词'**
  String get lyricsUnavailableTitle;

  /// No description provided for @lyricsUnavailableMessage.
  ///
  /// In zh, this message translates to:
  /// **'这首歌还没有歌词。\n尽情享受音乐吧！'**
  String get lyricsUnavailableMessage;

  /// No description provided for @lyricsUnsynced.
  ///
  /// In zh, this message translates to:
  /// **'这些歌词尚未与歌曲同步。'**
  String get lyricsUnsynced;

  /// No description provided for @lyricsFromLrclib.
  ///
  /// In zh, this message translates to:
  /// **'歌词来自 LRCLIB'**
  String get lyricsFromLrclib;

  /// No description provided for @lyricsFromQqMusic.
  ///
  /// In zh, this message translates to:
  /// **'歌词来自 QQ 音乐'**
  String get lyricsFromQqMusic;

  /// No description provided for @lyricsFromNetease.
  ///
  /// In zh, this message translates to:
  /// **'歌词来自网易云音乐'**
  String get lyricsFromNetease;

  /// No description provided for @lyricsFromAmllTtml.
  ///
  /// In zh, this message translates to:
  /// **'歌词来自 AMLL TTML'**
  String get lyricsFromAmllTtml;

  /// No description provided for @lyricsFromSpotify.
  ///
  /// In zh, this message translates to:
  /// **'歌词来自 Spotify'**
  String get lyricsFromSpotify;

  /// No description provided for @lyricsImmersive.
  ///
  /// In zh, this message translates to:
  /// **'沉浸式歌词'**
  String get lyricsImmersive;

  /// No description provided for @lyricsExpand.
  ///
  /// In zh, this message translates to:
  /// **'放大歌词'**
  String get lyricsExpand;

  /// No description provided for @lyricsCollapse.
  ///
  /// In zh, this message translates to:
  /// **'收起歌词'**
  String get lyricsCollapse;

  /// No description provided for @lyricsExitImmersive.
  ///
  /// In zh, this message translates to:
  /// **'退出全屏歌词（Esc）'**
  String get lyricsExitImmersive;

  /// No description provided for @lyricsFillScreen.
  ///
  /// In zh, this message translates to:
  /// **'铺满整个屏幕（F11）'**
  String get lyricsFillScreen;

  /// No description provided for @lyricsFillWindow.
  ///
  /// In zh, this message translates to:
  /// **'只铺满窗口（F11）'**
  String get lyricsFillWindow;

  /// No description provided for @lyricsPinControls.
  ///
  /// In zh, this message translates to:
  /// **'固定控制区（不自动收起）'**
  String get lyricsPinControls;

  /// No description provided for @lyricsUnpinControls.
  ///
  /// In zh, this message translates to:
  /// **'取消固定控制区'**
  String get lyricsUnpinControls;

  /// No description provided for @deviceConnectTitle.
  ///
  /// In zh, this message translates to:
  /// **'连接到设备'**
  String get deviceConnectTitle;

  /// No description provided for @deviceConnectShort.
  ///
  /// In zh, this message translates to:
  /// **'畅联'**
  String get deviceConnectShort;

  /// No description provided for @deviceConnectDescription.
  ///
  /// In zh, this message translates to:
  /// **'通过 Spotify Connect，可在电脑、手机或智能音箱上无缝播放。'**
  String get deviceConnectDescription;

  /// No description provided for @deviceCurrent.
  ///
  /// In zh, this message translates to:
  /// **'当前收听设备'**
  String get deviceCurrent;

  /// No description provided for @deviceSpotifyConnect.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 畅联功能'**
  String get deviceSpotifyConnect;

  /// No description provided for @connectThisDevice.
  ///
  /// In zh, this message translates to:
  /// **'此设备'**
  String get connectThisDevice;

  /// No description provided for @connectTakeOver.
  ///
  /// In zh, this message translates to:
  /// **'在此设备继续播放'**
  String get connectTakeOver;

  /// No description provided for @connectPlayingOn.
  ///
  /// In zh, this message translates to:
  /// **'正在 {device} 上播放'**
  String connectPlayingOn(String device);

  /// No description provided for @connectOtherDevices.
  ///
  /// In zh, this message translates to:
  /// **'选择其他设备'**
  String get connectOtherDevices;

  /// No description provided for @connectNoDevices.
  ///
  /// In zh, this message translates to:
  /// **'未发现其他设备'**
  String get connectNoDevices;

  /// No description provided for @connectNoDevicesHint.
  ///
  /// In zh, this message translates to:
  /// **'在手机、电脑或音箱上打开 Spotify，并登录同一帐号'**
  String get connectNoDevicesHint;

  /// No description provided for @connectUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'使用桌面版方式登录后，即可遥控其他设备上的 Spotify'**
  String get connectUnavailable;

  /// No description provided for @connectConnecting.
  ///
  /// In zh, this message translates to:
  /// **'正在连接 Spotify Connect…'**
  String get connectConnecting;

  /// No description provided for @connectOffline.
  ///
  /// In zh, this message translates to:
  /// **'连接已断开，正在重试…'**
  String get connectOffline;

  /// No description provided for @connectSameNetwork.
  ///
  /// In zh, this message translates to:
  /// **'同一网络'**
  String get connectSameNetwork;

  /// No description provided for @connectCommandFailed.
  ///
  /// In zh, this message translates to:
  /// **'操作未成功：免费帐号可能不支持远程执行此操作'**
  String get connectCommandFailed;

  /// No description provided for @connectVolumeUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'{device} 不支持远程调节音量'**
  String connectVolumeUnsupported(String device);

  /// No description provided for @connectVolume.
  ///
  /// In zh, this message translates to:
  /// **'设备音量'**
  String get connectVolume;

  /// No description provided for @trackAddToPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'加入歌单'**
  String get trackAddToPlaylist;

  /// No description provided for @trackAddToQueue.
  ///
  /// In zh, this message translates to:
  /// **'加入播放队列'**
  String get trackAddToQueue;

  /// No description provided for @trackGoToAlbum.
  ///
  /// In zh, this message translates to:
  /// **'转至专辑'**
  String get trackGoToAlbum;

  /// No description provided for @trackGoToRadio.
  ///
  /// In zh, this message translates to:
  /// **'转至歌曲电台'**
  String get trackGoToRadio;

  /// No description provided for @trackViewCredits.
  ///
  /// In zh, this message translates to:
  /// **'查看制作人'**
  String get trackViewCredits;

  /// No description provided for @creditsTitle.
  ///
  /// In zh, this message translates to:
  /// **'制作人员'**
  String get creditsTitle;

  /// No description provided for @creditsSources.
  ///
  /// In zh, this message translates to:
  /// **'来源'**
  String get creditsSources;

  /// No description provided for @creditsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'这首歌暂时没有制作人员信息'**
  String get creditsEmpty;

  /// No description provided for @radioUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'这首歌暂时没有歌曲电台'**
  String get radioUnavailable;

  /// No description provided for @trackGoToArtist.
  ///
  /// In zh, this message translates to:
  /// **'{count, plural, other{转至艺人}}'**
  String trackGoToArtist(int count);

  /// No description provided for @trackNewPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'新建歌单'**
  String get trackNewPlaylist;

  /// 移动端曲目菜单顶部快捷操作：添加到歌单（短文案）
  ///
  /// In zh, this message translates to:
  /// **'添加'**
  String get trackQuickAdd;

  /// 移动端曲目菜单顶部快捷操作：点赞（短文案）
  ///
  /// In zh, this message translates to:
  /// **'点赞'**
  String get trackQuickLike;

  /// 移动端曲目菜单顶部快捷操作：已点赞，点按取消（短文案）
  ///
  /// In zh, this message translates to:
  /// **'已点赞'**
  String get trackQuickLiked;

  /// No description provided for @toastLikeAdded.
  ///
  /// In zh, this message translates to:
  /// **'已添加到已点赞的歌曲'**
  String get toastLikeAdded;

  /// No description provided for @toastLikeRemoved.
  ///
  /// In zh, this message translates to:
  /// **'已从已点赞的歌曲中移除'**
  String get toastLikeRemoved;

  /// No description provided for @toastAddedToQueue.
  ///
  /// In zh, this message translates to:
  /// **'已加入播放队列'**
  String get toastAddedToQueue;

  /// No description provided for @shareCopyLink.
  ///
  /// In zh, this message translates to:
  /// **'复制链接'**
  String get shareCopyLink;

  /// No description provided for @shareCopyUri.
  ///
  /// In zh, this message translates to:
  /// **'复制 URI'**
  String get shareCopyUri;

  /// No description provided for @shareOpenWeb.
  ///
  /// In zh, this message translates to:
  /// **'网页打开'**
  String get shareOpenWeb;

  /// No description provided for @shareCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制'**
  String get shareCopied;

  /// No description provided for @shareEmbedTitle.
  ///
  /// In zh, this message translates to:
  /// **'嵌入'**
  String get shareEmbedTitle;

  /// No description provided for @shareEmbedSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'粘贴到网页 HTML 中，即可展示 Spotify 播放器'**
  String get shareEmbedSubtitle;

  /// No description provided for @shareEmbedStandard.
  ///
  /// In zh, this message translates to:
  /// **'标准'**
  String get shareEmbedStandard;

  /// No description provided for @shareEmbedCompact.
  ///
  /// In zh, this message translates to:
  /// **'紧凑'**
  String get shareEmbedCompact;

  /// No description provided for @shareEmbedDark.
  ///
  /// In zh, this message translates to:
  /// **'深色'**
  String get shareEmbedDark;

  /// No description provided for @shareEmbedCopy.
  ///
  /// In zh, this message translates to:
  /// **'复制代码'**
  String get shareEmbedCopy;

  /// No description provided for @shareEmbedUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'此设备的系统 WebView 暂不可用，仍可复制下方嵌入代码。'**
  String get shareEmbedUnavailable;

  /// No description provided for @shareEmbedFailed.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 嵌入播放器加载失败，请检查网络后重试。'**
  String get shareEmbedFailed;

  /// No description provided for @toastAddedTo.
  ///
  /// In zh, this message translates to:
  /// **'已添加到「{name}」'**
  String toastAddedTo(String name);

  /// No description provided for @toastAddToPlaylistFailed.
  ///
  /// In zh, this message translates to:
  /// **'添加到「{name}」失败，请稍后重试'**
  String toastAddToPlaylistFailed(String name);

  /// No description provided for @toastAlreadyIn.
  ///
  /// In zh, this message translates to:
  /// **'「{name}」中已有这首歌'**
  String toastAlreadyIn(String name);

  /// No description provided for @createPlaylistTitle.
  ///
  /// In zh, this message translates to:
  /// **'为歌单命名'**
  String get createPlaylistTitle;

  /// No description provided for @createPlaylistHint.
  ///
  /// In zh, this message translates to:
  /// **'歌单名称'**
  String get createPlaylistHint;

  /// No description provided for @createPlaylistDefaultName.
  ///
  /// In zh, this message translates to:
  /// **'我的歌单'**
  String get createPlaylistDefaultName;

  /// No description provided for @settingsAppearanceSection.
  ///
  /// In zh, this message translates to:
  /// **'外观'**
  String get settingsAppearanceSection;

  /// No description provided for @settingsThemeMode.
  ///
  /// In zh, this message translates to:
  /// **'主题'**
  String get settingsThemeMode;

  /// No description provided for @settingsThemeSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get settingsThemeSystem;

  /// No description provided for @settingsThemeLight.
  ///
  /// In zh, this message translates to:
  /// **'浅色'**
  String get settingsThemeLight;

  /// No description provided for @settingsThemeDark.
  ///
  /// In zh, this message translates to:
  /// **'深色'**
  String get settingsThemeDark;

  /// No description provided for @settingsPureBlack.
  ///
  /// In zh, this message translates to:
  /// **'纯黑背景'**
  String get settingsPureBlack;

  /// No description provided for @settingsPureBlackSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'深色模式下使用纯黑底色，OLED 屏幕更省电'**
  String get settingsPureBlackSubtitle;

  /// No description provided for @settingsAccentSection.
  ///
  /// In zh, this message translates to:
  /// **'强调色'**
  String get settingsAccentSection;

  /// No description provided for @settingsAccentCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义颜色'**
  String get settingsAccentCustom;

  /// No description provided for @settingsDynamicAccent.
  ///
  /// In zh, this message translates to:
  /// **'跟随封面取色'**
  String get settingsDynamicAccent;

  /// No description provided for @settingsDynamicAccentSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'强调色随正在播放的专辑封面变化'**
  String get settingsDynamicAccentSubtitle;

  /// No description provided for @settingsGlassSection.
  ///
  /// In zh, this message translates to:
  /// **'材质'**
  String get settingsGlassSection;

  /// No description provided for @settingsGlassPreview.
  ///
  /// In zh, this message translates to:
  /// **'玻璃预览'**
  String get settingsGlassPreview;

  /// No description provided for @settingsGlassBlur.
  ///
  /// In zh, this message translates to:
  /// **'模糊强度'**
  String get settingsGlassBlur;

  /// No description provided for @settingsGlassOpacity.
  ///
  /// In zh, this message translates to:
  /// **'不透明度'**
  String get settingsGlassOpacity;

  /// No description provided for @settingsGlassMaterial.
  ///
  /// In zh, this message translates to:
  /// **'材质'**
  String get settingsGlassMaterial;

  /// No description provided for @settingsGlassMaterialLiquid.
  ///
  /// In zh, this message translates to:
  /// **'MD3E'**
  String get settingsGlassMaterialLiquid;

  /// No description provided for @settingsGlassMaterialNative.
  ///
  /// In zh, this message translates to:
  /// **'原生液态玻璃'**
  String get settingsGlassMaterialNative;

  /// No description provided for @settingsNativeGlassNote.
  ///
  /// In zh, this message translates to:
  /// **'iOS 26 及以上使用系统液态玻璃，旧版本使用系统磨砂效果。省电模式下关闭原生玻璃。'**
  String get settingsNativeGlassNote;

  /// No description provided for @settingsImmersiveGlassNote.
  ///
  /// In zh, this message translates to:
  /// **'底栏、菜单、确认弹窗和提示由鸿蒙系统绘制，带沉浸光感材质，其余界面用上面选的材质。'**
  String get settingsImmersiveGlassNote;

  /// No description provided for @settingsImmersiveGlassPowerSaving.
  ///
  /// In zh, this message translates to:
  /// **'省电模式已开启，沉浸光感暂停，底栏、菜单、确认弹窗和提示也用上面选的材质。'**
  String get settingsImmersiveGlassPowerSaving;

  /// No description provided for @settingsImmersiveGlassUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'当前系统或设备没有沉浸光感材质（需要 HarmonyOS 7.0 及以上），底栏、菜单、确认弹窗和提示也用上面选的材质。'**
  String get settingsImmersiveGlassUnsupported;

  /// No description provided for @settingsGlassMaterialHyper.
  ///
  /// In zh, this message translates to:
  /// **'柔光玻璃（Beta）'**
  String get settingsGlassMaterialHyper;

  /// No description provided for @settingsHyperGlassPreview.
  ///
  /// In zh, this message translates to:
  /// **'柔光玻璃'**
  String get settingsHyperGlassPreview;

  /// No description provided for @settingsHyperBlurPreview.
  ///
  /// In zh, this message translates to:
  /// **'模糊'**
  String get settingsHyperBlurPreview;

  /// No description provided for @settingsHyperGlassNote.
  ///
  /// In zh, this message translates to:
  /// **'柔光玻璃（Beta）：菜单、弹窗、底部弹层、提示、底栏和播放页都换成 HyperOS 材质。启动后会在后台编译着色器。'**
  String get settingsHyperGlassNote;

  /// No description provided for @settingsTextShapeSection.
  ///
  /// In zh, this message translates to:
  /// **'文字与形状'**
  String get settingsTextShapeSection;

  /// No description provided for @settingsUiScale.
  ///
  /// In zh, this message translates to:
  /// **'界面大小'**
  String get settingsUiScale;

  /// No description provided for @settingsUiScaleAuto.
  ///
  /// In zh, this message translates to:
  /// **'自动调整界面大小'**
  String get settingsUiScaleAuto;

  /// No description provided for @settingsUiScaleAutoSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'按屏幕大小和系统缩放来定，拖动上面的滑块会改成手动'**
  String get settingsUiScaleAutoSubtitle;

  /// No description provided for @settingsFontScale.
  ///
  /// In zh, this message translates to:
  /// **'字号'**
  String get settingsFontScale;

  /// No description provided for @settingsFontPreview.
  ///
  /// In zh, this message translates to:
  /// **'夜空中最亮的星'**
  String get settingsFontPreview;

  /// No description provided for @settingsCornerStyle.
  ///
  /// In zh, this message translates to:
  /// **'圆角'**
  String get settingsCornerStyle;

  /// No description provided for @settingsCornerRounded.
  ///
  /// In zh, this message translates to:
  /// **'圆润'**
  String get settingsCornerRounded;

  /// No description provided for @settingsCornerStandard.
  ///
  /// In zh, this message translates to:
  /// **'标准'**
  String get settingsCornerStandard;

  /// No description provided for @settingsCornerSquare.
  ///
  /// In zh, this message translates to:
  /// **'方正'**
  String get settingsCornerSquare;

  /// No description provided for @settingsPlaybackSection.
  ///
  /// In zh, this message translates to:
  /// **'播放'**
  String get settingsPlaybackSection;

  /// No description provided for @settingsAutoplay.
  ///
  /// In zh, this message translates to:
  /// **'自动播放'**
  String get settingsAutoplay;

  /// No description provided for @settingsAutoplaySubtitle.
  ///
  /// In zh, this message translates to:
  /// **'列表播完后自动播放相似的歌曲'**
  String get settingsAutoplaySubtitle;

  /// No description provided for @settingsGestureSection.
  ///
  /// In zh, this message translates to:
  /// **'滑动手势'**
  String get settingsGestureSection;

  /// 设置分类：帐号与 Spotify Connect
  ///
  /// In zh, this message translates to:
  /// **'帐号与连接'**
  String get settingsCategoryAccount;

  /// 设置分类：播放与歌词
  ///
  /// In zh, this message translates to:
  /// **'播放与歌词'**
  String get settingsCategoryPlayback;

  /// 设置分类：外观、材质、字号、动效、语言
  ///
  /// In zh, this message translates to:
  /// **'外观与语言'**
  String get settingsCategoryAppearance;

  /// 设置分类：缓存、歌单备份、隐私
  ///
  /// In zh, this message translates to:
  /// **'存储与备份'**
  String get settingsCategoryStorage;

  /// 桌面端设置分类：启动与快捷键（手机上没有快捷键，直接用「启动」）
  ///
  /// In zh, this message translates to:
  /// **'启动与快捷键'**
  String get settingsCategoryStartup;

  /// 设置分类：更新、版本、日志、许可
  ///
  /// In zh, this message translates to:
  /// **'应用信息'**
  String get settingsCategoryAbout;

  /// No description provided for @settingsSmartPrevious.
  ///
  /// In zh, this message translates to:
  /// **'智能上一首'**
  String get settingsSmartPrevious;

  /// No description provided for @settingsSmartPreviousSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'播放不到 3.5 秒时点「上一首」切到上一首，否则从头播放这首歌'**
  String get settingsSmartPreviousSubtitle;

  /// No description provided for @settingsSwipePlayNext.
  ///
  /// In zh, this message translates to:
  /// **'右滑下个播放'**
  String get settingsSwipePlayNext;

  /// No description provided for @settingsSwipePlayNextSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'在歌单和专辑里向右滑动歌曲，把它排到下一首播放'**
  String get settingsSwipePlayNextSubtitle;

  /// No description provided for @settingsSwipeLibrary.
  ///
  /// In zh, this message translates to:
  /// **'左滑加入音乐库'**
  String get settingsSwipeLibrary;

  /// No description provided for @settingsSwipeLibrarySubtitle.
  ///
  /// In zh, this message translates to:
  /// **'在歌单和专辑里向左滑动歌曲，添加到或移出 Spotify 已点赞的歌曲'**
  String get settingsSwipeLibrarySubtitle;

  /// No description provided for @settingsLyricsKeepAwake.
  ///
  /// In zh, this message translates to:
  /// **'歌词界面常亮'**
  String get settingsLyricsKeepAwake;

  /// No description provided for @settingsLyricsKeepAwakeSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'打开歌词时屏幕不会自动熄灭。OLED 屏幕长时间显示同一画面可能烧屏'**
  String get settingsLyricsKeepAwakeSubtitle;

  /// No description provided for @settingsLyricsKeepAwakeWarningTitle.
  ///
  /// In zh, this message translates to:
  /// **'开启歌词界面常亮？'**
  String get settingsLyricsKeepAwakeWarningTitle;

  /// No description provided for @settingsLyricsKeepAwakeWarningMessage.
  ///
  /// In zh, this message translates to:
  /// **'打开歌词期间屏幕会一直亮着、不会自动熄灭，耗电也会增加。\n\nOLED / AMOLED 屏幕长时间显示同一画面（如歌词背景、按钮）可能留下残影，也就是烧屏。不用时请关闭歌词界面或锁屏。'**
  String get settingsLyricsKeepAwakeWarningMessage;

  /// No description provided for @settingsLyricsKeepAwakeEnable.
  ///
  /// In zh, this message translates to:
  /// **'仍然开启'**
  String get settingsLyricsKeepAwakeEnable;

  /// No description provided for @settingsLyricsRhythm.
  ///
  /// In zh, this message translates to:
  /// **'歌词背景随节奏律动'**
  String get settingsLyricsRhythm;

  /// No description provided for @settingsLyricsRhythmSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'播放时每一拍都会在歌词背景的不同位置亮起封面颜色的光，并带着画面转动，暂停时回到原来的自由流动'**
  String get settingsLyricsRhythmSubtitle;

  /// No description provided for @toastPlayNext.
  ///
  /// In zh, this message translates to:
  /// **'下个播放'**
  String get toastPlayNext;

  /// No description provided for @settingsPauseAfterFailures.
  ///
  /// In zh, this message translates to:
  /// **'连续无法播放时暂停'**
  String get settingsPauseAfterFailures;

  /// No description provided for @settingsPauseAfterFailuresSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'连续 {count} 首无法播放就停下，不再继续自动跳过'**
  String settingsPauseAfterFailuresSubtitle(int count);

  /// No description provided for @settingsMotionSection.
  ///
  /// In zh, this message translates to:
  /// **'动效'**
  String get settingsMotionSection;

  /// iOS 动效设置，控制页面滚动时是否缩小音乐条和导航栏
  ///
  /// In zh, this message translates to:
  /// **'上滑时缩小音乐条'**
  String get settingsCollapseMiniPlayer;

  /// 说明如何收起和展开 iOS 底栏
  ///
  /// In zh, this message translates to:
  /// **'上滑浏览页面时收起底栏。回到顶部或轻点左侧按钮即可展开。'**
  String get settingsCollapseMiniPlayerSubtitle;

  /// No description provided for @settingsReduceMotion.
  ///
  /// In zh, this message translates to:
  /// **'减弱动效'**
  String get settingsReduceMotion;

  /// No description provided for @settingsReduceMotionSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'关闭流动背景、过渡与悬停等装饰性动画'**
  String get settingsReduceMotionSubtitle;

  /// No description provided for @settingsIncreaseContrast.
  ///
  /// In zh, this message translates to:
  /// **'增加对比度'**
  String get settingsIncreaseContrast;

  /// No description provided for @settingsIncreaseContrastSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'提高前景和背景的颜色对比。打开后专辑页不再使用封面颜色。'**
  String get settingsIncreaseContrastSubtitle;

  /// No description provided for @settingsPowerSaving.
  ///
  /// In zh, this message translates to:
  /// **'省电模式'**
  String get settingsPowerSaving;

  /// No description provided for @settingsPowerSavingSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'玻璃改用磨砂底、歌词页背景不再流动；歌词滚动与动效全部保留'**
  String get settingsPowerSavingSubtitle;

  /// No description provided for @settingsFrameRate.
  ///
  /// In zh, this message translates to:
  /// **'帧率上限'**
  String get settingsFrameRate;

  /// No description provided for @settingsFrameRateSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'降低可明显减少 GPU 占用，动画速度不变'**
  String get settingsFrameRateSubtitle;

  /// No description provided for @settingsFrameRateFollow.
  ///
  /// In zh, this message translates to:
  /// **'跟随屏幕'**
  String get settingsFrameRateFollow;

  /// No description provided for @settingsFrameRateCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义'**
  String get settingsFrameRateCustom;

  /// No description provided for @settingsFrameRateValue.
  ///
  /// In zh, this message translates to:
  /// **'{fps} fps'**
  String settingsFrameRateValue(int fps);

  /// No description provided for @settingsResetAppearance.
  ///
  /// In zh, this message translates to:
  /// **'恢复默认外观'**
  String get settingsResetAppearance;

  /// No description provided for @settingsCustomColorTitle.
  ///
  /// In zh, this message translates to:
  /// **'自定义强调色'**
  String get settingsCustomColorTitle;

  /// No description provided for @settingsHue.
  ///
  /// In zh, this message translates to:
  /// **'色相'**
  String get settingsHue;

  /// No description provided for @settingsSaturation.
  ///
  /// In zh, this message translates to:
  /// **'饱和度'**
  String get settingsSaturation;

  /// No description provided for @settingsBrightness.
  ///
  /// In zh, this message translates to:
  /// **'亮度'**
  String get settingsBrightness;

  /// No description provided for @settingsLanguageSection.
  ///
  /// In zh, this message translates to:
  /// **'语言'**
  String get settingsLanguageSection;

  /// No description provided for @settingsLanguage.
  ///
  /// In zh, this message translates to:
  /// **'界面语言'**
  String get settingsLanguage;

  /// No description provided for @settingsLanguageSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'同时影响主页推荐等由 Spotify 提供的文案'**
  String get settingsLanguageSubtitle;

  /// No description provided for @settingsLanguageSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsLanguageZh.
  ///
  /// In zh, this message translates to:
  /// **'简体中文'**
  String get settingsLanguageZh;

  /// No description provided for @settingsLanguageEn.
  ///
  /// In zh, this message translates to:
  /// **'English'**
  String get settingsLanguageEn;

  /// No description provided for @settingsStorageSection.
  ///
  /// In zh, this message translates to:
  /// **'存储'**
  String get settingsStorageSection;

  /// No description provided for @settingsAudioCache.
  ///
  /// In zh, this message translates to:
  /// **'音频缓存'**
  String get settingsAudioCache;

  /// No description provided for @settingsAudioCacheUsage.
  ///
  /// In zh, this message translates to:
  /// **'已用 {used}，上限 {limit}'**
  String settingsAudioCacheUsage(String used, String limit);

  /// No description provided for @settingsAudioCacheCalculating.
  ///
  /// In zh, this message translates to:
  /// **'正在计算…'**
  String get settingsAudioCacheCalculating;

  /// No description provided for @settingsAudioCacheLimit.
  ///
  /// In zh, this message translates to:
  /// **'缓存上限'**
  String get settingsAudioCacheLimit;

  /// No description provided for @settingsAudioCacheLimitSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'超出后自动删除最久没播放的歌曲'**
  String get settingsAudioCacheLimitSubtitle;

  /// No description provided for @settingsClearAudioCache.
  ///
  /// In zh, this message translates to:
  /// **'清除音频缓存'**
  String get settingsClearAudioCache;

  /// No description provided for @settingsClearAudioCacheTitle.
  ///
  /// In zh, this message translates to:
  /// **'清除音频缓存？'**
  String get settingsClearAudioCacheTitle;

  /// No description provided for @settingsClearAudioCacheMessage.
  ///
  /// In zh, this message translates to:
  /// **'将清除播放缓存，之后播放时会重新加载。正在播放的歌曲和「已下载的歌曲」中的音频会保留。'**
  String get settingsClearAudioCacheMessage;

  /// No description provided for @settingsAudioCacheCleared.
  ///
  /// In zh, this message translates to:
  /// **'已释放 {size}'**
  String settingsAudioCacheCleared(String size);

  /// No description provided for @settingsLyricsSection.
  ///
  /// In zh, this message translates to:
  /// **'歌词'**
  String get settingsLyricsSection;

  /// No description provided for @settingsLyricsFocusPosition.
  ///
  /// In zh, this message translates to:
  /// **'当前行位置'**
  String get settingsLyricsFocusPosition;

  /// No description provided for @settingsLyricsFocusPositionSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'调整当前歌词在可见歌词区域中的高度，数值越大越靠下。'**
  String get settingsLyricsFocusPositionSubtitle;

  /// No description provided for @lyricsTranslationFromNetease.
  ///
  /// In zh, this message translates to:
  /// **'译词来自网易云音乐社区'**
  String get lyricsTranslationFromNetease;

  /// No description provided for @lyricsTranslationFromQqMusic.
  ///
  /// In zh, this message translates to:
  /// **'译词来自 QQ 音乐'**
  String get lyricsTranslationFromQqMusic;

  /// No description provided for @lyricsTranslationFromAmllTtml.
  ///
  /// In zh, this message translates to:
  /// **'译词来自 AMLL TTML'**
  String get lyricsTranslationFromAmllTtml;

  /// No description provided for @settingsLyricsSize.
  ///
  /// In zh, this message translates to:
  /// **'歌词字号'**
  String get settingsLyricsSize;

  /// No description provided for @settingsLyricsAlign.
  ///
  /// In zh, this message translates to:
  /// **'对齐方式'**
  String get settingsLyricsAlign;

  /// No description provided for @settingsLyricsAlignLeft.
  ///
  /// In zh, this message translates to:
  /// **'左对齐'**
  String get settingsLyricsAlignLeft;

  /// No description provided for @settingsLyricsAlignCenter.
  ///
  /// In zh, this message translates to:
  /// **'居中'**
  String get settingsLyricsAlignCenter;

  /// No description provided for @settingsLyricsImmersiveScreen.
  ///
  /// In zh, this message translates to:
  /// **'全屏歌词铺满整个屏幕'**
  String get settingsLyricsImmersiveScreen;

  /// No description provided for @settingsLyricsImmersiveScreenSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'关闭时只铺满窗口；在全屏歌词里按 F11 也能切换'**
  String get settingsLyricsImmersiveScreenSubtitle;

  /// No description provided for @settingsLyricsFallback.
  ///
  /// In zh, this message translates to:
  /// **'补全歌词'**
  String get settingsLyricsFallback;

  /// No description provided for @settingsLyricsFallbackSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 没有逐行同步歌词时，从 LRCLIB 开放歌词库补全，并按原唱语言挑选'**
  String get settingsLyricsFallbackSubtitle;

  /// No description provided for @settingsLyricsSourceOrder.
  ///
  /// In zh, this message translates to:
  /// **'歌词来源优先级'**
  String get settingsLyricsSourceOrder;

  /// No description provided for @settingsLyricsSourceOrderSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'拖动右侧手柄调整顺序，越靠前越优先。原文与中文译词都按此顺序在各来源之间查找。'**
  String get settingsLyricsSourceOrderSubtitle;

  /// No description provided for @settingsLyricsSourceAmllTtml.
  ///
  /// In zh, this message translates to:
  /// **'AMLL TTML'**
  String get settingsLyricsSourceAmllTtml;

  /// No description provided for @settingsLyricsSourceSpotify.
  ///
  /// In zh, this message translates to:
  /// **'Spotify'**
  String get settingsLyricsSourceSpotify;

  /// No description provided for @settingsLyricsSourceQqMusic.
  ///
  /// In zh, this message translates to:
  /// **'QQ 音乐'**
  String get settingsLyricsSourceQqMusic;

  /// No description provided for @settingsLyricsSourceNetease.
  ///
  /// In zh, this message translates to:
  /// **'网易云音乐'**
  String get settingsLyricsSourceNetease;

  /// No description provided for @settingsLyricsSourceLrclib.
  ///
  /// In zh, this message translates to:
  /// **'LRCLIB'**
  String get settingsLyricsSourceLrclib;

  /// No description provided for @settingsLyricsSourceRoleAmllTtml.
  ///
  /// In zh, this message translates to:
  /// **'逐字歌词、译文与发音'**
  String get settingsLyricsSourceRoleAmllTtml;

  /// No description provided for @settingsLyricsSourceRoleSpotify.
  ///
  /// In zh, this message translates to:
  /// **'原文，自带译文'**
  String get settingsLyricsSourceRoleSpotify;

  /// No description provided for @settingsLyricsSourceRoleLrclib.
  ///
  /// In zh, this message translates to:
  /// **'原文与译文'**
  String get settingsLyricsSourceRoleLrclib;

  /// No description provided for @settingsLyricsSourceRoleCommunity.
  ///
  /// In zh, this message translates to:
  /// **'逐字歌词、中文译词与发音'**
  String get settingsLyricsSourceRoleCommunity;

  /// No description provided for @settingsLyricsSourceDisabled.
  ///
  /// In zh, this message translates to:
  /// **'已在「补全歌词」中关闭'**
  String get settingsLyricsSourceDisabled;

  /// No description provided for @settingsLyricsSourceDrag.
  ///
  /// In zh, this message translates to:
  /// **'拖动即可重新排序'**
  String get settingsLyricsSourceDrag;

  /// No description provided for @settingsLyricsBilingual.
  ///
  /// In zh, this message translates to:
  /// **'社区歌词翻译'**
  String get settingsLyricsBilingual;

  /// No description provided for @settingsLyricsBilingualSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'加载歌词时预取中文译词，依次查 QQ 音乐、网易云，启用补全时最后查 LRCLIB，任务栏歌词同样使用。关闭后仍可手动或自动查询；会向查询来源发送曲名与歌手。'**
  String get settingsLyricsBilingualSubtitle;

  /// No description provided for @settingsTaskbarLyricsSection.
  ///
  /// In zh, this message translates to:
  /// **'任务栏歌词'**
  String get settingsTaskbarLyricsSection;

  /// No description provided for @settingsTaskbarLyrics.
  ///
  /// In zh, this message translates to:
  /// **'在任务栏显示歌词'**
  String get settingsTaskbarLyrics;

  /// No description provided for @settingsTaskbarLyricsSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'任务栏图标居中时显示在左侧，居左时显示在系统托盘左边；任务栏竖向时自动停用。悬停显示播放控制，点按打开 Flutify，右键重新获取歌词'**
  String get settingsTaskbarLyricsSubtitle;

  /// No description provided for @settingsTaskbarLyricsColor.
  ///
  /// In zh, this message translates to:
  /// **'文字颜色'**
  String get settingsTaskbarLyricsColor;

  /// No description provided for @settingsTaskbarLyricsCustomColor.
  ///
  /// In zh, this message translates to:
  /// **'自定义颜色'**
  String get settingsTaskbarLyricsCustomColor;

  /// No description provided for @settingsTaskbarLyricsChangeColor.
  ///
  /// In zh, this message translates to:
  /// **'更改'**
  String get settingsTaskbarLyricsChangeColor;

  /// No description provided for @settingsTaskbarLyricsOpacity.
  ///
  /// In zh, this message translates to:
  /// **'不透明度'**
  String get settingsTaskbarLyricsOpacity;

  /// No description provided for @settingsTaskbarLyricsFontSize.
  ///
  /// In zh, this message translates to:
  /// **'字号'**
  String get settingsTaskbarLyricsFontSize;

  /// No description provided for @settingsTaskbarLyricsOffset.
  ///
  /// In zh, this message translates to:
  /// **'左右位置'**
  String get settingsTaskbarLyricsOffset;

  /// 任务栏歌词左右位置的说明（仅 Windows）
  ///
  /// In zh, this message translates to:
  /// **'往左右挪。歌词会自动避开图标，地方不够时收窄，再不够就缩成小图标'**
  String get settingsTaskbarLyricsOffsetSubtitle;

  /// No description provided for @settingsHomeWidgetsSection.
  ///
  /// In zh, this message translates to:
  /// **'桌面小组件'**
  String get settingsHomeWidgetsSection;

  /// 设置页「桌面小组件」分组说明（仅 Android）：澎湃 OS 里经典小组件藏在列表底部的「安卓小组件」分区，这里提供 App 内直接添加
  ///
  /// In zh, this message translates to:
  /// **'在澎湃 OS 小组件列表底部的「安卓小组件」分区找到 Flutify，也可点「添加」直接放到桌面，长按可调整大小'**
  String get settingsHomeWidgetsSubtitle;

  /// No description provided for @homeWidgetNowPlaying.
  ///
  /// In zh, this message translates to:
  /// **'当前播放栏'**
  String get homeWidgetNowPlaying;

  /// No description provided for @homeWidgetNowPlayingDesc.
  ///
  /// In zh, this message translates to:
  /// **'细长横条，封面、歌名与上一首 / 播放 / 下一首；默认 4×1'**
  String get homeWidgetNowPlayingDesc;

  /// No description provided for @homeWidgetAlbumCard.
  ///
  /// In zh, this message translates to:
  /// **'专辑卡片'**
  String get homeWidgetAlbumCard;

  /// No description provided for @homeWidgetAlbumCardDesc.
  ///
  /// In zh, this message translates to:
  /// **'大封面，背景随封面取色；默认 4×2'**
  String get homeWidgetAlbumCardDesc;

  /// No description provided for @homeWidgetCover.
  ///
  /// In zh, this message translates to:
  /// **'方形封面'**
  String get homeWidgetCover;

  /// No description provided for @homeWidgetCoverDesc.
  ///
  /// In zh, this message translates to:
  /// **'封面满幅铺底，带播放键；默认 2×2'**
  String get homeWidgetCoverDesc;

  /// No description provided for @homeWidgetUpNext.
  ///
  /// In zh, this message translates to:
  /// **'待播清单'**
  String get homeWidgetUpNext;

  /// No description provided for @homeWidgetUpNextDesc.
  ///
  /// In zh, this message translates to:
  /// **'当前曲目与接下来播放，点一行直接播放；默认 4×3'**
  String get homeWidgetUpNextDesc;

  /// No description provided for @homeWidgetAdd.
  ///
  /// In zh, this message translates to:
  /// **'添加'**
  String get homeWidgetAdd;

  /// Settings group for the home-screen cards on HarmonyOS
  ///
  /// In zh, this message translates to:
  /// **'桌面卡片'**
  String get settingsHomeCardsSection;

  /// How to add and resize the cards on HarmonyOS; Add is homeWidgetAdd
  ///
  /// In zh, this message translates to:
  /// **'点「添加」打开系统的卡片页面放到桌面，也可以长按桌面在服务卡片里找到 Flutify。HarmonyOS 6.0 起，长按卡片可调整大小'**
  String get settingsHomeCardsSubtitle;

  /// Description of the now playing card on HarmonyOS; sizes are rows×columns
  ///
  /// In zh, this message translates to:
  /// **'细长横条，封面与播放 / 下一首；放大后有歌名和上一首；默认 1×2'**
  String get homeCardNowPlayingDesc;

  /// Description of the album card on HarmonyOS
  ///
  /// In zh, this message translates to:
  /// **'大封面，背景随封面取色；默认 2×4'**
  String get homeCardAlbumCardDesc;

  /// Description of the up next card on HarmonyOS
  ///
  /// In zh, this message translates to:
  /// **'当前曲目与接下来播放，点一行直接播放；默认 4×4'**
  String get homeCardUpNextDesc;

  /// No description provided for @homeWidgetPinUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'当前桌面不支持从应用内添加，请长按桌面在小组件列表里添加'**
  String get homeWidgetPinUnsupported;

  /// No description provided for @settingsCopyLog.
  ///
  /// In zh, this message translates to:
  /// **'复制诊断日志'**
  String get settingsCopyLog;

  /// No description provided for @settingsCopyLogSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'反馈问题时粘贴给开发者；日志只含运行记录，不含密码'**
  String get settingsCopyLogSubtitle;

  /// No description provided for @settingsCopyLogDone.
  ///
  /// In zh, this message translates to:
  /// **'日志已复制到剪贴板'**
  String get settingsCopyLogDone;

  /// No description provided for @settingsCopyLogEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无日志'**
  String get settingsCopyLogEmpty;

  /// No description provided for @settingsExportLog.
  ///
  /// In zh, this message translates to:
  /// **'导出诊断日志'**
  String get settingsExportLog;

  /// No description provided for @settingsExportLogSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'保存完整运行日志为 .log 或 .txt 文件'**
  String get settingsExportLogSubtitle;

  /// No description provided for @settingsExportLogFormat.
  ///
  /// In zh, this message translates to:
  /// **'选择导出格式'**
  String get settingsExportLogFormat;

  /// No description provided for @settingsExportLogDone.
  ///
  /// In zh, this message translates to:
  /// **'日志已导出：{path}'**
  String settingsExportLogDone(String path);

  /// No description provided for @settingsExportLogFailed.
  ///
  /// In zh, this message translates to:
  /// **'导出日志失败'**
  String get settingsExportLogFailed;

  /// No description provided for @taskbarLyricsColorAuto.
  ///
  /// In zh, this message translates to:
  /// **'自动'**
  String get taskbarLyricsColorAuto;

  /// No description provided for @taskbarLyricsColorWhite.
  ///
  /// In zh, this message translates to:
  /// **'白色'**
  String get taskbarLyricsColorWhite;

  /// No description provided for @taskbarLyricsColorBlack.
  ///
  /// In zh, this message translates to:
  /// **'黑色'**
  String get taskbarLyricsColorBlack;

  /// No description provided for @taskbarLyricsColorAccent.
  ///
  /// In zh, this message translates to:
  /// **'强调色'**
  String get taskbarLyricsColorAccent;

  /// No description provided for @taskbarLyricsColorCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义'**
  String get taskbarLyricsColorCustom;

  /// No description provided for @taskbarLyricsMenuOpen.
  ///
  /// In zh, this message translates to:
  /// **'打开 Flutify'**
  String get taskbarLyricsMenuOpen;

  /// No description provided for @taskbarLyricsMenuRefetch.
  ///
  /// In zh, this message translates to:
  /// **'重新获取歌词'**
  String get taskbarLyricsMenuRefetch;

  /// No description provided for @taskbarLyricsMenuDisable.
  ///
  /// In zh, this message translates to:
  /// **'关闭任务栏歌词'**
  String get taskbarLyricsMenuDisable;

  /// No description provided for @taskbarLyricsPreviewLine1.
  ///
  /// In zh, this message translates to:
  /// **'歌词会在这里随歌声滚动'**
  String get taskbarLyricsPreviewLine1;

  /// No description provided for @taskbarLyricsPreviewLine2.
  ///
  /// In zh, this message translates to:
  /// **'悬停即可切歌、暂停'**
  String get taskbarLyricsPreviewLine2;

  /// No description provided for @taskbarLyricsPreviewLine3.
  ///
  /// In zh, this message translates to:
  /// **'颜色与不透明度即时生效'**
  String get taskbarLyricsPreviewLine3;

  /// No description provided for @settingsOff.
  ///
  /// In zh, this message translates to:
  /// **'关'**
  String get settingsOff;

  /// No description provided for @settingsNormalize.
  ///
  /// In zh, this message translates to:
  /// **'音量均衡'**
  String get settingsNormalize;

  /// No description provided for @settingsNormalizeSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'按 Spotify 提供的响度数据，把偏响的歌调低到一致的音量'**
  String get settingsNormalizeSubtitle;

  /// 设置「播放」里整体衰减输出音量的开关标题，默认关闭
  ///
  /// In zh, this message translates to:
  /// **'音量增益'**
  String get settingsVolumeGain;

  /// 音量增益开关的说明
  ///
  /// In zh, this message translates to:
  /// **'戴耳机觉得整体太响时打开，可以把输出音量整体调低'**
  String get settingsVolumeGainSubtitle;

  /// 音量增益打开后的滑动条标题
  ///
  /// In zh, this message translates to:
  /// **'增益大小'**
  String get settingsVolumeGainAmount;

  /// 音量增益的数值
  ///
  /// In zh, this message translates to:
  /// **'{value} dB'**
  String settingsDecibels(String value);

  /// No description provided for @settingsFade.
  ///
  /// In zh, this message translates to:
  /// **'歌曲间淡入淡出'**
  String get settingsFade;

  /// No description provided for @settingsFadeSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'结尾逐渐淡出，下一首淡入'**
  String get settingsFadeSubtitle;

  /// No description provided for @settingsSeconds.
  ///
  /// In zh, this message translates to:
  /// **'{count} 秒'**
  String settingsSeconds(int count);

  /// No description provided for @settingsStartupSection.
  ///
  /// In zh, this message translates to:
  /// **'启动'**
  String get settingsStartupSection;

  /// No description provided for @settingsStartPage.
  ///
  /// In zh, this message translates to:
  /// **'启动时打开'**
  String get settingsStartPage;

  /// No description provided for @settingsStartPageHome.
  ///
  /// In zh, this message translates to:
  /// **'主页'**
  String get settingsStartPageHome;

  /// No description provided for @settingsStartPageLibrary.
  ///
  /// In zh, this message translates to:
  /// **'音乐库'**
  String get settingsStartPageLibrary;

  /// No description provided for @settingsStartPageLast.
  ///
  /// In zh, this message translates to:
  /// **'上次位置'**
  String get settingsStartPageLast;

  /// No description provided for @settingsDefaultRepeat.
  ///
  /// In zh, this message translates to:
  /// **'默认循环方式'**
  String get settingsDefaultRepeat;

  /// No description provided for @settingsDefaultRepeatSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'切换歌单、专辑等播放列表时默认生效的循环方式'**
  String get settingsDefaultRepeatSubtitle;

  /// No description provided for @settingsRepeatOff.
  ///
  /// In zh, this message translates to:
  /// **'不循环'**
  String get settingsRepeatOff;

  /// No description provided for @settingsRepeatList.
  ///
  /// In zh, this message translates to:
  /// **'列表循环'**
  String get settingsRepeatList;

  /// No description provided for @settingsRepeatTrack.
  ///
  /// In zh, this message translates to:
  /// **'单曲循环'**
  String get settingsRepeatTrack;

  /// No description provided for @settingsRememberWindow.
  ///
  /// In zh, this message translates to:
  /// **'记住窗口大小和位置'**
  String get settingsRememberWindow;

  /// No description provided for @settingsRememberWindowSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'下次启动时还原；显示器变化导致窗口不可见时回到屏幕中央'**
  String get settingsRememberWindowSubtitle;

  /// No description provided for @settingsSpotifyLinks.
  ///
  /// In zh, this message translates to:
  /// **'用 Flutify 打开 Spotify 链接'**
  String get settingsSpotifyLinks;

  /// No description provided for @settingsSpotifyLinksSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'浏览器或其他程序里点开 spotify: 链接时直接在 Flutify 中播放'**
  String get settingsSpotifyLinksSubtitle;

  /// No description provided for @settingsSpotifyLinksOther.
  ///
  /// In zh, this message translates to:
  /// **'当前由 {app} 打开'**
  String settingsSpotifyLinksOther(String app);

  /// No description provided for @settingsSpotifyLinksSystem.
  ///
  /// In zh, this message translates to:
  /// **'Windows「默认应用」里已为 spotify: 链接选择了其他程序，请在系统设置中改为 Flutify'**
  String get settingsSpotifyLinksSystem;

  /// No description provided for @settingsConnectSection.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 畅联功能'**
  String get settingsConnectSection;

  /// No description provided for @settingsConnectEnabled.
  ///
  /// In zh, this message translates to:
  /// **'启用 Spotify Connect'**
  String get settingsConnectEnabled;

  /// No description provided for @settingsConnectEnabledSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'显示并遥控同一帐号在其他设备上的播放'**
  String get settingsConnectEnabledSubtitle;

  /// No description provided for @settingsConnectDeviceName.
  ///
  /// In zh, this message translates to:
  /// **'设备名称'**
  String get settingsConnectDeviceName;

  /// No description provided for @settingsConnectDeviceNameSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'其他设备的设备列表里显示的名字，留空使用默认名'**
  String get settingsConnectDeviceNameSubtitle;

  /// No description provided for @settingsConnectUseDeviceName.
  ///
  /// In zh, this message translates to:
  /// **'使用设备名称'**
  String get settingsConnectUseDeviceName;

  /// No description provided for @settingsConnectReportOnLaunch.
  ///
  /// In zh, this message translates to:
  /// **'启动时同步播放状态'**
  String get settingsConnectReportOnLaunch;

  /// No description provided for @settingsConnectReportOnLaunchSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'打开 Flutify 后即使未播放，也让其他设备看到当前歌曲（会接管空闲的播放会话）'**
  String get settingsConnectReportOnLaunchSubtitle;

  /// No description provided for @settingsRemoteLyricsLead.
  ///
  /// In zh, this message translates to:
  /// **'远程歌词提前'**
  String get settingsRemoteLyricsLead;

  /// No description provided for @settingsRemoteLyricsLeadSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'其他设备上播放时，歌词比演唱慢就调大，快就调小'**
  String get settingsRemoteLyricsLeadSubtitle;

  /// No description provided for @settingsNetworkSection.
  ///
  /// In zh, this message translates to:
  /// **'网络'**
  String get settingsNetworkSection;

  /// No description provided for @settingsProxy.
  ///
  /// In zh, this message translates to:
  /// **'代理'**
  String get settingsProxy;

  /// No description provided for @settingsProxySystem.
  ///
  /// In zh, this message translates to:
  /// **'系统代理'**
  String get settingsProxySystem;

  /// No description provided for @settingsProxyNone.
  ///
  /// In zh, this message translates to:
  /// **'不使用'**
  String get settingsProxyNone;

  /// No description provided for @settingsProxyManual.
  ///
  /// In zh, this message translates to:
  /// **'手动'**
  String get settingsProxyManual;

  /// No description provided for @settingsProxySystemDetected.
  ///
  /// In zh, this message translates to:
  /// **'当前系统代理：{endpoint}'**
  String settingsProxySystemDetected(String endpoint);

  /// No description provided for @settingsProxySystemEmpty.
  ///
  /// In zh, this message translates to:
  /// **'系统未设置代理，直接连接'**
  String get settingsProxySystemEmpty;

  /// No description provided for @settingsProxySystemAuto.
  ///
  /// In zh, this message translates to:
  /// **'系统使用自动代理配置（PAC / 自动检测）'**
  String get settingsProxySystemAuto;

  /// No description provided for @settingsProxyNoneSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'所有请求直接连接，不经过代理'**
  String get settingsProxyNoneSubtitle;

  /// No description provided for @settingsProxyManualSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'填写 HTTP 代理的地址与端口'**
  String get settingsProxyManualSubtitle;

  /// No description provided for @settingsProxyServer.
  ///
  /// In zh, this message translates to:
  /// **'代理服务器'**
  String get settingsProxyServer;

  /// No description provided for @settingsProxyHostHint.
  ///
  /// In zh, this message translates to:
  /// **'127.0.0.1'**
  String get settingsProxyHostHint;

  /// No description provided for @settingsProxyPortHint.
  ///
  /// In zh, this message translates to:
  /// **'端口'**
  String get settingsProxyPortHint;

  /// No description provided for @settingsProxyInvalid.
  ///
  /// In zh, this message translates to:
  /// **'请填写有效的地址和 1–65535 之间的端口'**
  String get settingsProxyInvalid;

  /// No description provided for @settingsProxyAuth.
  ///
  /// In zh, this message translates to:
  /// **'代理认证（可选）'**
  String get settingsProxyAuth;

  /// No description provided for @settingsProxyUsernameHint.
  ///
  /// In zh, this message translates to:
  /// **'用户名'**
  String get settingsProxyUsernameHint;

  /// No description provided for @settingsProxyPasswordHint.
  ///
  /// In zh, this message translates to:
  /// **'密码'**
  String get settingsProxyPasswordHint;

  /// No description provided for @settingsProxyUsernameInvalid.
  ///
  /// In zh, this message translates to:
  /// **'用户名不能包含冒号（:），冒号是用户名与密码的分隔符，代理会认证失败'**
  String get settingsProxyUsernameInvalid;

  /// No description provided for @settingsProxyAuthIncomplete.
  ///
  /// In zh, this message translates to:
  /// **'用户名和密码只填一项时，HTTPS 可用；HTTP 代理认证需要两项都填写'**
  String get settingsProxyAuthIncomplete;

  /// No description provided for @settingsProxyTest.
  ///
  /// In zh, this message translates to:
  /// **'测试连接'**
  String get settingsProxyTest;

  /// No description provided for @settingsProxyTesting.
  ///
  /// In zh, this message translates to:
  /// **'正在连接 Spotify…'**
  String get settingsProxyTesting;

  /// No description provided for @settingsProxyTestOk.
  ///
  /// In zh, this message translates to:
  /// **'连接正常，用时 {ms} 毫秒'**
  String settingsProxyTestOk(int ms);

  /// No description provided for @settingsProxyTestFailed.
  ///
  /// In zh, this message translates to:
  /// **'连接失败：{error}'**
  String settingsProxyTestFailed(String error);

  /// No description provided for @settingsProxyFootnote.
  ///
  /// In zh, this message translates to:
  /// **'仅支持 HTTP 代理（Clash、v2rayN 的混合端口即可）。手动代理可填用户名 / 密码，适合带认证的自建反代；登录页始终跟随系统代理。'**
  String get settingsProxyFootnote;

  /// No description provided for @settingsPrivacySection.
  ///
  /// In zh, this message translates to:
  /// **'隐私'**
  String get settingsPrivacySection;

  /// No description provided for @settingsClearSearchHistory.
  ///
  /// In zh, this message translates to:
  /// **'清除搜索记录'**
  String get settingsClearSearchHistory;

  /// No description provided for @settingsSearchHistoryCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条记录'**
  String settingsSearchHistoryCount(int count);

  /// No description provided for @settingsSearchHistoryEmpty.
  ///
  /// In zh, this message translates to:
  /// **'没有搜索记录'**
  String get settingsSearchHistoryEmpty;

  /// No description provided for @settingsClearLyricsCache.
  ///
  /// In zh, this message translates to:
  /// **'清除歌词缓存'**
  String get settingsClearLyricsCache;

  /// No description provided for @settingsClearLyricsCacheSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'清除后重新从 Spotify 获取歌词'**
  String get settingsClearLyricsCacheSubtitle;

  /// No description provided for @settingsCleared.
  ///
  /// In zh, this message translates to:
  /// **'已清除'**
  String get settingsCleared;

  /// No description provided for @settingsAboutSection.
  ///
  /// In zh, this message translates to:
  /// **'关于'**
  String get settingsAboutSection;

  /// No description provided for @settingsVersion.
  ///
  /// In zh, this message translates to:
  /// **'版本'**
  String get settingsVersion;

  /// No description provided for @shortcutEditHint.
  ///
  /// In zh, this message translates to:
  /// **'点击键帽修改，按下新的组合键保存；Esc 取消，Backspace 清除。'**
  String get shortcutEditHint;

  /// No description provided for @shortcutPressKeys.
  ///
  /// In zh, this message translates to:
  /// **'请按下组合键…'**
  String get shortcutPressKeys;

  /// No description provided for @shortcutNone.
  ///
  /// In zh, this message translates to:
  /// **'未设置'**
  String get shortcutNone;

  /// No description provided for @shortcutNeedsModifier.
  ///
  /// In zh, this message translates to:
  /// **'需要包含 Ctrl、Alt 或 Win，功能键（F1~F24）除外。'**
  String get shortcutNeedsModifier;

  /// No description provided for @shortcutUnsupportedKey.
  ///
  /// In zh, this message translates to:
  /// **'系统不支持把这个按键注册为全局快捷键，请换一个。'**
  String get shortcutUnsupportedKey;

  /// No description provided for @shortcutConflict.
  ///
  /// In zh, this message translates to:
  /// **'已被「{action}」占用。'**
  String shortcutConflict(String action);

  /// No description provided for @shortcutGlobalSection.
  ///
  /// In zh, this message translates to:
  /// **'全局快捷键'**
  String get shortcutGlobalSection;

  /// No description provided for @shortcutGlobalHint.
  ///
  /// In zh, this message translates to:
  /// **'窗口不在前台时也能控制播放。'**
  String get shortcutGlobalHint;

  /// No description provided for @shortcutGlobalFailed.
  ///
  /// In zh, this message translates to:
  /// **'以下全局快捷键注册失败，可能被其他软件占用：{actions}'**
  String shortcutGlobalFailed(String actions);

  /// No description provided for @shortcutResetAll.
  ///
  /// In zh, this message translates to:
  /// **'恢复默认'**
  String get shortcutResetAll;

  /// No description provided for @settingsCloseToTray.
  ///
  /// In zh, this message translates to:
  /// **'关闭时最小化到托盘'**
  String get settingsCloseToTray;

  /// No description provided for @settingsCloseToTraySubtitle.
  ///
  /// In zh, this message translates to:
  /// **'关闭窗口后继续在系统托盘运行，音乐不中断。'**
  String get settingsCloseToTraySubtitle;

  /// No description provided for @settingsPlatformSection.
  ///
  /// In zh, this message translates to:
  /// **'系统集成'**
  String get settingsPlatformSection;

  /// No description provided for @settingsMediaControls.
  ///
  /// In zh, this message translates to:
  /// **'系统媒体控制'**
  String get settingsMediaControls;

  /// No description provided for @settingsMediaControlsSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'在桌面的媒体卡片上显示歌曲，也能用键盘媒体键和耳机按键控制。'**
  String get settingsMediaControlsSubtitle;

  /// No description provided for @settingsJumpList.
  ///
  /// In zh, this message translates to:
  /// **'任务栏右键菜单'**
  String get settingsJumpList;

  /// No description provided for @settingsJumpListSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'右键任务栏上的 Flutify 图标，可以控制播放，或打开最近播放的歌单、专辑和艺人。'**
  String get settingsJumpListSubtitle;

  /// No description provided for @settingsIconShortcuts.
  ///
  /// In zh, this message translates to:
  /// **'长按图标的快捷方式'**
  String get settingsIconShortcuts;

  /// No description provided for @settingsIconShortcutsSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'长按桌面上的 Flutify 图标，可以继续播放、搜索，或打开已点赞的歌曲和最近播放的内容。'**
  String get settingsIconShortcutsSubtitle;

  /// No description provided for @settingsAppleWidgets.
  ///
  /// In zh, this message translates to:
  /// **'小组件和快捷指令'**
  String get settingsAppleWidgets;

  /// No description provided for @settingsAppleWidgetsSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'长按主屏幕空白处可以添加 Flutify 小组件（iOS 17 起）。播放、暂停和切歌在「快捷指令」App 里（iOS 16 起），也可以对 Siri 说。'**
  String get settingsAppleWidgetsSubtitle;

  /// No description provided for @settingsQuickTile.
  ///
  /// In zh, this message translates to:
  /// **'快捷设置磁贴'**
  String get settingsQuickTile;

  /// No description provided for @settingsQuickTileSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'下拉通知栏能看到正在播放的歌曲，点一下就播放或暂停。'**
  String get settingsQuickTileSubtitle;

  /// No description provided for @settingsQuickTileManual.
  ///
  /// In zh, this message translates to:
  /// **'下拉通知栏能看到正在播放的歌曲，点一下就播放或暂停。在快捷设置的编辑页里把 Flutify 拖进去就能用。'**
  String get settingsQuickTileManual;

  /// No description provided for @settingsQuickTileAdd.
  ///
  /// In zh, this message translates to:
  /// **'添加'**
  String get settingsQuickTileAdd;

  /// No description provided for @settingsQuickTilePresent.
  ///
  /// In zh, this message translates to:
  /// **'快捷设置里已经有 Flutify 了'**
  String get settingsQuickTilePresent;

  /// No description provided for @settingsQuickTileFailed.
  ///
  /// In zh, this message translates to:
  /// **'系统没有添加，请在快捷设置的编辑页里手动添加'**
  String get settingsQuickTileFailed;

  /// No description provided for @settingsBackPreview.
  ///
  /// In zh, this message translates to:
  /// **'返回手势预览'**
  String get settingsBackPreview;

  /// No description provided for @settingsBackPreviewSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'从屏幕边缘滑动时先露出上一页，松手才返回，滑回去就取消。'**
  String get settingsBackPreviewSubtitle;

  /// No description provided for @shortcutResume.
  ///
  /// In zh, this message translates to:
  /// **'继续播放'**
  String get shortcutResume;

  /// No description provided for @settingsDockMenu.
  ///
  /// In zh, this message translates to:
  /// **'程序坞菜单'**
  String get settingsDockMenu;

  /// No description provided for @settingsDockMenuSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'右键程序坞里的 Flutify 图标，可以控制播放，或打开最近播放的歌单、专辑和艺人。'**
  String get settingsDockMenuSubtitle;

  /// No description provided for @settingsMenuBarPlayer.
  ///
  /// In zh, this message translates to:
  /// **'菜单栏播放器'**
  String get settingsMenuBarPlayer;

  /// No description provided for @settingsMenuBarPlayerSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'在屏幕顶部的菜单栏放一个图标，点开可以看封面、进度和控制播放。'**
  String get settingsMenuBarPlayerSubtitle;

  /// No description provided for @menuBarPlayerIdle.
  ///
  /// In zh, this message translates to:
  /// **'还没有播放歌曲'**
  String get menuBarPlayerIdle;

  /// No description provided for @iconMenuRecent.
  ///
  /// In zh, this message translates to:
  /// **'最近播放'**
  String get iconMenuRecent;

  /// No description provided for @mediaPlay.
  ///
  /// In zh, this message translates to:
  /// **'播放'**
  String get mediaPlay;

  /// No description provided for @mediaPause.
  ///
  /// In zh, this message translates to:
  /// **'暂停'**
  String get mediaPause;

  /// No description provided for @trayShow.
  ///
  /// In zh, this message translates to:
  /// **'显示 Flutify'**
  String get trayShow;

  /// No description provided for @trayQuit.
  ///
  /// In zh, this message translates to:
  /// **'退出'**
  String get trayQuit;

  /// No description provided for @settingsShortcuts.
  ///
  /// In zh, this message translates to:
  /// **'键盘快捷键'**
  String get settingsShortcuts;

  /// No description provided for @settingsLicenses.
  ///
  /// In zh, this message translates to:
  /// **'开源许可'**
  String get settingsLicenses;

  /// No description provided for @shortcutPlayPause.
  ///
  /// In zh, this message translates to:
  /// **'播放/暂停'**
  String get shortcutPlayPause;

  /// No description provided for @shortcutNext.
  ///
  /// In zh, this message translates to:
  /// **'下一首'**
  String get shortcutNext;

  /// No description provided for @shortcutPrevious.
  ///
  /// In zh, this message translates to:
  /// **'上一首'**
  String get shortcutPrevious;

  /// No description provided for @shortcutVolumeUp.
  ///
  /// In zh, this message translates to:
  /// **'调高音量'**
  String get shortcutVolumeUp;

  /// No description provided for @shortcutVolumeDown.
  ///
  /// In zh, this message translates to:
  /// **'调低音量'**
  String get shortcutVolumeDown;

  /// No description provided for @shortcutShuffle.
  ///
  /// In zh, this message translates to:
  /// **'随机播放'**
  String get shortcutShuffle;

  /// No description provided for @shortcutRepeat.
  ///
  /// In zh, this message translates to:
  /// **'切换循环模式'**
  String get shortcutRepeat;

  /// No description provided for @shortcutSearch.
  ///
  /// In zh, this message translates to:
  /// **'搜索'**
  String get shortcutSearch;

  /// No description provided for @shortcutBack.
  ///
  /// In zh, this message translates to:
  /// **'返回'**
  String get shortcutBack;

  /// No description provided for @shortcutForward.
  ///
  /// In zh, this message translates to:
  /// **'前进'**
  String get shortcutForward;

  /// No description provided for @shortcutImmersive.
  ///
  /// In zh, this message translates to:
  /// **'全屏歌词'**
  String get shortcutImmersive;

  /// No description provided for @shortcutImmersiveMode.
  ///
  /// In zh, this message translates to:
  /// **'全屏歌词中：切换铺满屏幕 / 窗口'**
  String get shortcutImmersiveMode;

  /// No description provided for @shortcutExitImmersive.
  ///
  /// In zh, this message translates to:
  /// **'退出全屏歌词'**
  String get shortcutExitImmersive;

  /// No description provided for @accountTitle.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 帐号'**
  String get accountTitle;

  /// No description provided for @accountSignedOutMessage.
  ///
  /// In zh, this message translates to:
  /// **'登录后同步你的音乐库'**
  String get accountSignedOutMessage;

  /// No description provided for @accountSignIn.
  ///
  /// In zh, this message translates to:
  /// **'登录'**
  String get accountSignIn;

  /// No description provided for @accountSignOut.
  ///
  /// In zh, this message translates to:
  /// **'退出登录'**
  String get accountSignOut;

  /// No description provided for @accountSignOutTitle.
  ///
  /// In zh, this message translates to:
  /// **'退出登录？'**
  String get accountSignOutTitle;

  /// No description provided for @accountSignOutMessage.
  ///
  /// In zh, this message translates to:
  /// **'将清除本机的登录信息和音乐库缓存，退出后需重新登录。'**
  String get accountSignOutMessage;

  /// No description provided for @accountSignOutConfirm.
  ///
  /// In zh, this message translates to:
  /// **'退出'**
  String get accountSignOutConfirm;

  /// No description provided for @sleepTimer.
  ///
  /// In zh, this message translates to:
  /// **'睡眠定时器'**
  String get sleepTimer;

  /// No description provided for @sleepTimerMinutes.
  ///
  /// In zh, this message translates to:
  /// **'{count} 分钟'**
  String sleepTimerMinutes(int count);

  /// No description provided for @sleepTimerHour.
  ///
  /// In zh, this message translates to:
  /// **'1 小时'**
  String get sleepTimerHour;

  /// No description provided for @sleepTimerEndOfTrack.
  ///
  /// In zh, this message translates to:
  /// **'曲目结束时'**
  String get sleepTimerEndOfTrack;

  /// No description provided for @sleepTimerOff.
  ///
  /// In zh, this message translates to:
  /// **'关闭定时器'**
  String get sleepTimerOff;

  /// No description provided for @sleepTimerRemaining.
  ///
  /// In zh, this message translates to:
  /// **'睡眠定时器：剩余 {time}'**
  String sleepTimerRemaining(String time);

  /// No description provided for @sleepTimerEndOfTrackActive.
  ///
  /// In zh, this message translates to:
  /// **'睡眠定时器：本首结束时暂停'**
  String get sleepTimerEndOfTrackActive;

  /// No description provided for @toastSleepTimerSet.
  ///
  /// In zh, this message translates to:
  /// **'睡眠定时器已设为「{label}」'**
  String toastSleepTimerSet(String label);

  /// No description provided for @toastSleepTimerOff.
  ///
  /// In zh, this message translates to:
  /// **'睡眠定时器已关闭'**
  String get toastSleepTimerOff;

  /// No description provided for @shortcutOnHoveredTrack.
  ///
  /// In zh, this message translates to:
  /// **'悬停曲目时：{action}'**
  String shortcutOnHoveredTrack(String action);

  /// No description provided for @trackColumnTitle.
  ///
  /// In zh, this message translates to:
  /// **'标题'**
  String get trackColumnTitle;

  /// No description provided for @trackColumnArtist.
  ///
  /// In zh, this message translates to:
  /// **'艺人'**
  String get trackColumnArtist;

  /// No description provided for @trackColumnAlbum.
  ///
  /// In zh, this message translates to:
  /// **'专辑'**
  String get trackColumnAlbum;

  /// No description provided for @trackColumnAddedAt.
  ///
  /// In zh, this message translates to:
  /// **'添加日期'**
  String get trackColumnAddedAt;

  /// No description provided for @trackColumnDuration.
  ///
  /// In zh, this message translates to:
  /// **'时长'**
  String get trackColumnDuration;

  /// No description provided for @trackSortBy.
  ///
  /// In zh, this message translates to:
  /// **'排序方式'**
  String get trackSortBy;

  /// No description provided for @trackSortCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义顺序'**
  String get trackSortCustom;

  /// No description provided for @trackViewAs.
  ///
  /// In zh, this message translates to:
  /// **'查看方式'**
  String get trackViewAs;

  /// No description provided for @trackViewList.
  ///
  /// In zh, this message translates to:
  /// **'列表'**
  String get trackViewList;

  /// No description provided for @trackViewCompact.
  ///
  /// In zh, this message translates to:
  /// **'紧凑'**
  String get trackViewCompact;

  /// No description provided for @trackSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'在歌单内搜索'**
  String get trackSearchHint;

  /// No description provided for @trackSearchClose.
  ///
  /// In zh, this message translates to:
  /// **'关闭搜索'**
  String get trackSearchClose;

  /// No description provided for @trackSearchNoResults.
  ///
  /// In zh, this message translates to:
  /// **'找不到「{query}」'**
  String trackSearchNoResults(String query);

  /// No description provided for @addedToday.
  ///
  /// In zh, this message translates to:
  /// **'今日'**
  String get addedToday;

  /// No description provided for @addedDaysAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 天前'**
  String addedDaysAgo(int count);

  /// No description provided for @addedWeeksAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 周前'**
  String addedWeeksAgo(int count);

  /// No description provided for @settingsGateway.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 反代'**
  String get settingsGateway;

  /// No description provided for @settingsGatewayDescription.
  ///
  /// In zh, this message translates to:
  /// **'通过自建服务器连接 Spotify API、媒体和 Connect。浏览器登录仍使用 Spotify 原站；保存后新连接生效。'**
  String get settingsGatewayDescription;

  /// No description provided for @settingsGatewayUrl.
  ///
  /// In zh, this message translates to:
  /// **'反代地址（包含路径）'**
  String get settingsGatewayUrl;

  /// No description provided for @settingsGatewayUser.
  ///
  /// In zh, this message translates to:
  /// **'反代用户名'**
  String get settingsGatewayUser;

  /// No description provided for @settingsGatewayPassword.
  ///
  /// In zh, this message translates to:
  /// **'反代密码'**
  String get settingsGatewayPassword;

  /// No description provided for @settingsGatewayInvalid.
  ///
  /// In zh, this message translates to:
  /// **'请填写有效的 HTTPS 地址、单段路径及用户名和密码。'**
  String get settingsGatewayInvalid;

  /// No description provided for @settingsApply.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get settingsApply;

  /// No description provided for @settingsCacheLocation.
  ///
  /// In zh, this message translates to:
  /// **'缓存位置'**
  String get settingsCacheLocation;

  /// No description provided for @settingsAudioCacheLocation.
  ///
  /// In zh, this message translates to:
  /// **'音频缓存位置'**
  String get settingsAudioCacheLocation;

  /// No description provided for @settingsArtworkCacheLocation.
  ///
  /// In zh, this message translates to:
  /// **'封面缓存位置'**
  String get settingsArtworkCacheLocation;

  /// No description provided for @settingsLyricsCacheLocation.
  ///
  /// In zh, this message translates to:
  /// **'歌词缓存位置'**
  String get settingsLyricsCacheLocation;

  /// No description provided for @settingsCacheAppData.
  ///
  /// In zh, this message translates to:
  /// **'应用数据目录（AppData）'**
  String get settingsCacheAppData;

  /// No description provided for @settingsCacheApplication.
  ///
  /// In zh, this message translates to:
  /// **'安装 / 便携程序目录'**
  String get settingsCacheApplication;

  /// No description provided for @settingsCacheCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义目录'**
  String get settingsCacheCustom;

  /// No description provided for @settingsClearAllCache.
  ///
  /// In zh, this message translates to:
  /// **'清理所有缓存'**
  String get settingsClearAllCache;

  /// No description provided for @settingsClearAllCacheHelp.
  ///
  /// In zh, this message translates to:
  /// **'清理音频、封面、歌词和浏览器临时缓存，保留登录、设置、收藏和播放记录；正在播放或下载的音频不受影响。'**
  String get settingsClearAllCacheHelp;

  /// No description provided for @settingsCacheLocationHelp.
  ///
  /// In zh, this message translates to:
  /// **'已有缓存会迁移到新位置，校验成功后删除旧文件。正在播放或下载的音频将在释放后继续迁移。自定义位置使用所选目录下的 FlutifyCache 文件夹。'**
  String get settingsCacheLocationHelp;

  /// No description provided for @settingsCacheMigrated.
  ///
  /// In zh, this message translates to:
  /// **'已迁移 {files} 个文件，{deferred} 个使用中，{failed} 个未成功'**
  String settingsCacheMigrated(int files, int deferred, int failed);

  /// No description provided for @settingsCacheCleared.
  ///
  /// In zh, this message translates to:
  /// **'已释放 {size}，{deferred} 个使用中，{failed} 个未成功'**
  String settingsCacheCleared(String size, int deferred, int failed);

  /// No description provided for @settingsCacheLocationInvalid.
  ///
  /// In zh, this message translates to:
  /// **'目录不可写或路径无效，请选择应用有权访问的本地目录。'**
  String get settingsCacheLocationInvalid;

  /// No description provided for @settingsCacheLocationSaved.
  ///
  /// In zh, this message translates to:
  /// **'缓存位置已更新'**
  String get settingsCacheLocationSaved;

  /// No description provided for @settingsCacheLocationHint.
  ///
  /// In zh, this message translates to:
  /// **'目录绝对路径'**
  String get settingsCacheLocationHint;

  /// No description provided for @settingsCacheChooseDirectory.
  ///
  /// In zh, this message translates to:
  /// **'选择文件夹'**
  String get settingsCacheChooseDirectory;

  /// No description provided for @settingsCachePickerFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法打开系统文件夹选择器，请重试或手动输入路径。'**
  String get settingsCachePickerFailed;

  /// No description provided for @settingsGatewayAutomatic.
  ///
  /// In zh, this message translates to:
  /// **'自动开关反代'**
  String get settingsGatewayAutomatic;

  /// No description provided for @settingsGatewayAutomaticHelp.
  ///
  /// In zh, this message translates to:
  /// **'启动、网络变化、回到应用及每 2 分钟通过 Cloudflare 查询出口国家 / 地区，遵循当前代理设置；查询失败则保持现状。'**
  String get settingsGatewayAutomaticHelp;

  /// No description provided for @settingsGatewayDirectCountries.
  ///
  /// In zh, this message translates to:
  /// **'允许直连的国家/地区代码'**
  String get settingsGatewayDirectCountries;

  /// No description provided for @settingsGatewayDirectCountriesHelp.
  ///
  /// In zh, this message translates to:
  /// **'可选，填两位国家 / 地区代码，用逗号或空格分隔。留空：仅 CN 开启反代，其余直连；填写后：仅列表内直连，其余开启反代。'**
  String get settingsGatewayDirectCountriesHelp;

  /// No description provided for @settingsGatewayCountriesInvalid.
  ///
  /// In zh, this message translates to:
  /// **'请输入两位国家/地区代码，例如 US、JP、HK。'**
  String get settingsGatewayCountriesInvalid;

  /// No description provided for @settingsGatewayLookupFailed.
  ///
  /// In zh, this message translates to:
  /// **'国家/地区查询失败，已保留当前连接方式。'**
  String get settingsGatewayLookupFailed;

  /// No description provided for @settingsGatewayCountryPending.
  ///
  /// In zh, this message translates to:
  /// **'等待查询网络所在国家/地区，暂时保留当前连接方式。'**
  String get settingsGatewayCountryPending;

  /// No description provided for @settingsGatewayCountryStatus.
  ///
  /// In zh, this message translates to:
  /// **'网络所在国家/地区：{country} · {route}'**
  String settingsGatewayCountryStatus(String country, String route);

  /// No description provided for @settingsGatewayRouteProxy.
  ///
  /// In zh, this message translates to:
  /// **'反代已开启'**
  String get settingsGatewayRouteProxy;

  /// No description provided for @settingsGatewayRouteDirect.
  ///
  /// In zh, this message translates to:
  /// **'直连'**
  String get settingsGatewayRouteDirect;

  /// No description provided for @settingsGatewayRecheck.
  ///
  /// In zh, this message translates to:
  /// **'重新查询国家/地区'**
  String get settingsGatewayRecheck;

  /// No description provided for @lyricsTranslate.
  ///
  /// In zh, this message translates to:
  /// **'显示译词'**
  String get lyricsTranslate;

  /// No description provided for @lyricsCancelTranslation.
  ///
  /// In zh, this message translates to:
  /// **'取消译词'**
  String get lyricsCancelTranslation;

  /// No description provided for @lyricsTranslationFailed.
  ///
  /// In zh, this message translates to:
  /// **'译词查找失败，点击重试'**
  String get lyricsTranslationFailed;

  /// No description provided for @lyricsTranslating.
  ///
  /// In zh, this message translates to:
  /// **'正在查找译词 · 点击取消'**
  String get lyricsTranslating;

  /// No description provided for @settingsLyricsAutoTranslate.
  ///
  /// In zh, this message translates to:
  /// **'自动翻译歌词'**
  String get settingsLyricsAutoTranslate;

  /// No description provided for @settingsLyricsAutoTranslateSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'自动查找现有译文：按曲名、歌手依次查 QQ 音乐、网易云，启用补全时最后查 LRCLIB；只采用不丢失已译行的更完整版本，简繁体跟随界面。'**
  String get settingsLyricsAutoTranslateSubtitle;

  /// No description provided for @settingsLyricsExcludeInterface.
  ///
  /// In zh, this message translates to:
  /// **'不自动翻译界面语言'**
  String get settingsLyricsExcludeInterface;

  /// No description provided for @settingsLyricsExcluded.
  ///
  /// In zh, this message translates to:
  /// **'其他不自动翻译的语言'**
  String get settingsLyricsExcluded;

  /// No description provided for @settingsLyricsExcludedHint.
  ///
  /// In zh, this message translates to:
  /// **'用逗号分隔：en, ja, zh-Hans（简体）, zh-Hant（繁体）；zh 排除全部中文，留空清除'**
  String get settingsLyricsExcludedHint;

  /// No description provided for @settingsLyricsExcludedInvalid.
  ///
  /// In zh, this message translates to:
  /// **'请输入语言代码，例如 en、ja、zh-Hans、zh-Hant'**
  String get settingsLyricsExcludedInvalid;

  /// No description provided for @settingsCanvas.
  ///
  /// In zh, this message translates to:
  /// **'Spotify Canvas 动态封面'**
  String get settingsCanvas;

  /// No description provided for @settingsCanvasSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'播放时显示官方短片；无 Canvas 或减少动态效果时显示静态封面。'**
  String get settingsCanvasSubtitle;

  /// 设置开关：艺人页使用 Apple Music 视频，静态照片保留 Spotify 原图
  ///
  /// In zh, this message translates to:
  /// **'Apple Music 艺人视频'**
  String get settingsAppleMusicArtist;

  /// No description provided for @settingsAppleMusicArtistSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'优先播放可用的 Apple Music 艺人视频；否则保留 Spotify 原有照片。会向 Apple 发送艺人名。'**
  String get settingsAppleMusicArtistSubtitle;

  /// No description provided for @settingsLanguageZhHant.
  ///
  /// In zh, this message translates to:
  /// **'繁體中文'**
  String get settingsLanguageZhHant;

  /// No description provided for @lyricsTranslationUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'暂无对应语言的译词'**
  String get lyricsTranslationUnavailable;

  /// No description provided for @settingsLanguageJa.
  ///
  /// In zh, this message translates to:
  /// **'日本語'**
  String get settingsLanguageJa;

  /// No description provided for @homeRefresh.
  ///
  /// In zh, this message translates to:
  /// **'刷新首页'**
  String get homeRefresh;

  /// No description provided for @homeRefreshFailed.
  ///
  /// In zh, this message translates to:
  /// **'刷新失败，请检查网络后重试。'**
  String get homeRefreshFailed;

  /// No description provided for @loginTitle.
  ///
  /// In zh, this message translates to:
  /// **'登录 Spotify'**
  String get loginTitle;

  /// No description provided for @loginSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'在 Spotify 官方登录页登录一次，\n其余授权全部自动完成'**
  String get loginSubtitle;

  /// No description provided for @loginTermsNotice.
  ///
  /// In zh, this message translates to:
  /// **'以官方客户端身份登录不符合 Spotify 服务条款，建议使用小号。'**
  String get loginTermsNotice;

  /// No description provided for @loginPasswordPrivate.
  ///
  /// In zh, this message translates to:
  /// **'Flutify 不接触你的密码'**
  String get loginPasswordPrivate;

  /// No description provided for @loginSignedInAs.
  ///
  /// In zh, this message translates to:
  /// **'已登录为 {name}'**
  String loginSignedInAs(String name);

  /// No description provided for @loginChooseSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'选一种登录方式就好，\n想换的话，退出登录再选另一种'**
  String get loginChooseSubtitle;

  /// No description provided for @loginWebTitle.
  ///
  /// In zh, this message translates to:
  /// **'Web API'**
  String get loginWebTitle;

  /// No description provided for @loginWebDescription.
  ///
  /// In zh, this message translates to:
  /// **'登录 Spotify 网页版。能在这台设备上播放全曲。'**
  String get loginWebDescription;

  /// No description provided for @loginWebDescriptionNoDrm.
  ///
  /// In zh, this message translates to:
  /// **'登录 Spotify 网页版。可浏览曲库与遥控其他设备；当前系统无 Widevine，无法通过网页模式播放加密歌曲。'**
  String get loginWebDescriptionNoDrm;

  /// No description provided for @loginDesktopTitle.
  ///
  /// In zh, this message translates to:
  /// **'Desktop API'**
  String get loginDesktopTitle;

  /// No description provided for @loginDesktopDescription.
  ///
  /// In zh, this message translates to:
  /// **'不用登录网页版。支持曲库、歌单、播放队列、遥控其他设备，并可通过 PlayPlay 在本机直接播放全曲。'**
  String get loginDesktopDescription;

  /// No description provided for @loginDesktopBrowser.
  ///
  /// In zh, this message translates to:
  /// **'浏览器登录'**
  String get loginDesktopBrowser;

  /// No description provided for @loginDesktopQr.
  ///
  /// In zh, this message translates to:
  /// **'扫码登录'**
  String get loginDesktopQr;

  /// No description provided for @loginDesktopWaitingTitle.
  ///
  /// In zh, this message translates to:
  /// **'在浏览器里完成登录'**
  String get loginDesktopWaitingTitle;

  /// No description provided for @loginDesktopWaitingMessage.
  ///
  /// In zh, this message translates to:
  /// **'登录好以后，这里会自动继续。'**
  String get loginDesktopWaitingMessage;

  /// No description provided for @loginDesktopOpenAgain.
  ///
  /// In zh, this message translates to:
  /// **'重新打开浏览器'**
  String get loginDesktopOpenAgain;

  /// No description provided for @loginDesktopNotFinished.
  ///
  /// In zh, this message translates to:
  /// **'登录没有完成，可以再试一次'**
  String get loginDesktopNotFinished;

  /// 电视主页按返回键后的提示
  ///
  /// In zh, this message translates to:
  /// **'再按一次返回键退出'**
  String get tvBackAgain;

  /// 电视：打开卡片对应的页面
  ///
  /// In zh, this message translates to:
  /// **'打开'**
  String get tvOpen;

  /// 电视：更多操作的按钮
  ///
  /// In zh, this message translates to:
  /// **'更多'**
  String get tvMore;

  /// 电视：重新加载列表
  ///
  /// In zh, this message translates to:
  /// **'刷新'**
  String get tvRefresh;

  /// 电视：已在音乐库里，再按会移除
  ///
  /// In zh, this message translates to:
  /// **'已在音乐库'**
  String get tvSaved;

  /// 电视：取消关注艺人
  ///
  /// In zh, this message translates to:
  /// **'取消关注'**
  String get tvUnfollow;

  /// 电视：随机播放整个列表
  ///
  /// In zh, this message translates to:
  /// **'随机播放'**
  String get tvShufflePlay;

  /// 电视：把歌曲移出歌单
  ///
  /// In zh, this message translates to:
  /// **'移出这个歌单'**
  String get tvRemoveFromPlaylist;

  /// 电视列表下方的提示
  ///
  /// In zh, this message translates to:
  /// **'按住确定键，可以收藏、加入队列等'**
  String get tvHoldForMore;

  /// 电视分享面板：二维码下方的说明
  ///
  /// In zh, this message translates to:
  /// **'用手机相机扫一下，就能在手机上打开或转发'**
  String get tvShareHint;

  /// 电视歌曲菜单：下载这首歌
  ///
  /// In zh, this message translates to:
  /// **'下载这首歌'**
  String get tvDownloadSong;

  /// 电视歌词选项：把歌词存成文件
  ///
  /// In zh, this message translates to:
  /// **'下载歌词'**
  String get tvDownloadLyrics;

  /// 电视播放队列：移到最前
  ///
  /// In zh, this message translates to:
  /// **'移到最前'**
  String get tvMoveFirst;

  /// 电视播放队列：上移一位
  ///
  /// In zh, this message translates to:
  /// **'上移'**
  String get tvMoveUp;

  /// 电视播放队列：下移一位
  ///
  /// In zh, this message translates to:
  /// **'下移'**
  String get tvMoveDown;

  /// 电视发现流：从预览改为播放整首歌
  ///
  /// In zh, this message translates to:
  /// **'播放整首'**
  String get tvPlayWhole;

  /// 电视登录页：在电视上打开 Spotify 网页登录
  ///
  /// In zh, this message translates to:
  /// **'在电视上登录网页版'**
  String get tvLoginWebHere;

  /// 电视登录页：在电视的浏览器里完成 Desktop 登录
  ///
  /// In zh, this message translates to:
  /// **'在电视上登录 Desktop'**
  String get tvLoginDesktopHere;

  /// 电视扫码登录页：换一个新的码
  ///
  /// In zh, this message translates to:
  /// **'换一个码'**
  String get tvLoginNewCode;

  /// 电视 Desktop 配对登录第 1 步
  ///
  /// In zh, this message translates to:
  /// **'用手机相机扫这个码，或在浏览器里打开 spotify.com/pair'**
  String get tvPairStepScan;

  /// 电视 Desktop 配对登录第 2 步
  ///
  /// In zh, this message translates to:
  /// **'登录 Spotify，确认配对码和这里一样'**
  String get tvPairStepConfirm;

  /// 电视 Desktop 配对登录的说明
  ///
  /// In zh, this message translates to:
  /// **'手机上不用装 Flutify。确认之后电视会自己登录。'**
  String get tvPairNote;

  /// 电视：歌词来源优先级的说明，代替拖动
  ///
  /// In zh, this message translates to:
  /// **'按确定键调整顺序，越靠前越优先。原文与中文译词都按此顺序在各来源之间查找。'**
  String get tvLyricsSourceOrderSubtitle;

  /// 电视：有新版本的提示，说明在哪里更新
  ///
  /// In zh, this message translates to:
  /// **'{version} 可以更新了，在「设置 → 应用信息」里'**
  String tvUpdateAvailable(String version);

  /// 电视：代替省电模式的设置
  ///
  /// In zh, this message translates to:
  /// **'低性能模式'**
  String get tvLowPerformance;

  /// 电视：低性能模式的说明
  ///
  /// In zh, this message translates to:
  /// **'关掉动画、动态封面和逐字歌词，图片也小一点，遥控器按起来更跟手'**
  String get tvLowPerformanceSubtitle;

  /// 电视：低性能模式自动判断，当前判断为需要打开
  ///
  /// In zh, this message translates to:
  /// **'自动（现在开着）'**
  String get tvLowPerformanceAutoOn;

  /// 电视：低性能模式自动判断，当前判断为不需要
  ///
  /// In zh, this message translates to:
  /// **'自动（现在关着）'**
  String get tvLowPerformanceAutoOff;

  /// 电视：一直打开低性能模式
  ///
  /// In zh, this message translates to:
  /// **'打开'**
  String get tvLowPerformanceOn;

  /// No description provided for @tvLoginTitle.
  ///
  /// In zh, this message translates to:
  /// **'用手机登录'**
  String get tvLoginTitle;

  /// No description provided for @tvLoginDescription.
  ///
  /// In zh, this message translates to:
  /// **'扫一下码，把手机上 Flutify 的登录带到电视上，不用拿遥控器打字。'**
  String get tvLoginDescription;

  /// No description provided for @tvLoginAction.
  ///
  /// In zh, this message translates to:
  /// **'扫码登录'**
  String get tvLoginAction;

  /// 电视登录页：Desktop 登录的扫码和配对码
  ///
  /// In zh, this message translates to:
  /// **'手机配对登录'**
  String get tvLoginDesktopPair;

  /// No description provided for @tvLoginStepScan.
  ///
  /// In zh, this message translates to:
  /// **'手机和电视连同一个 Wi-Fi，用相机扫这个码'**
  String get tvLoginStepScan;

  /// No description provided for @tvLoginStepOpen.
  ///
  /// In zh, this message translates to:
  /// **'在打开的网页里点“打开 Flutify”'**
  String get tvLoginStepOpen;

  /// No description provided for @tvLoginStepConfirm.
  ///
  /// In zh, this message translates to:
  /// **'手机上的数字和这里一样时，点“登录电视”'**
  String get tvLoginStepConfirm;

  /// No description provided for @tvLoginNeeds.
  ///
  /// In zh, this message translates to:
  /// **'手机上要装有安卓版 Flutify，并且是用 Web API 登录的。'**
  String get tvLoginNeeds;

  /// No description provided for @tvLoginNoNetwork.
  ///
  /// In zh, this message translates to:
  /// **'电视还没有连上家里的网络，连好后再试。'**
  String get tvLoginNoNetwork;

  /// No description provided for @tvLoginPageTitle.
  ///
  /// In zh, this message translates to:
  /// **'登录电视上的 Flutify'**
  String get tvLoginPageTitle;

  /// No description provided for @tvLoginPageBody.
  ///
  /// In zh, this message translates to:
  /// **'点下面的按钮，用这台手机上的 Flutify 给电视登录。'**
  String get tvLoginPageBody;

  /// No description provided for @tvLoginPageOpen.
  ///
  /// In zh, this message translates to:
  /// **'打开 Flutify'**
  String get tvLoginPageOpen;

  /// No description provided for @tvLoginPageOtherBrowser.
  ///
  /// In zh, this message translates to:
  /// **'如果点了没反应，点右上角的菜单，选“在浏览器中打开”。'**
  String get tvLoginPageOtherBrowser;

  /// No description provided for @tvLoginConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'登录电视？'**
  String get tvLoginConfirmTitle;

  /// 手机给电视登录前的确认，code 是电视上也显示的四位数字，address 是电视的局域网地址
  ///
  /// In zh, this message translates to:
  /// **'电视上的数字应该是 {code}。确认后，这台手机的 Spotify 登录会发给电视（{address}），电视就能使用你的帐号。'**
  String tvLoginConfirmMessage(String code, String address);

  /// No description provided for @tvLoginConfirmAction.
  ///
  /// In zh, this message translates to:
  /// **'登录电视'**
  String get tvLoginConfirmAction;

  /// No description provided for @tvLoginSent.
  ///
  /// In zh, this message translates to:
  /// **'已经发给电视'**
  String get tvLoginSent;

  /// No description provided for @tvLoginNotSent.
  ///
  /// In zh, this message translates to:
  /// **'没能连上电视。请确认手机和电视在同一个 Wi-Fi，并且电视上还显示着二维码。'**
  String get tvLoginNotSent;

  /// No description provided for @tvLoginNeedsWeb.
  ///
  /// In zh, this message translates to:
  /// **'这台手机是用 Desktop API 登录的，不能给电视登录。换成 Web API 登录后再扫一次。'**
  String get tvLoginNeedsWeb;

  /// No description provided for @accountModeWeb.
  ///
  /// In zh, this message translates to:
  /// **'Web API 登录'**
  String get accountModeWeb;

  /// No description provided for @accountModeDesktop.
  ///
  /// In zh, this message translates to:
  /// **'Desktop API 登录'**
  String get accountModeDesktop;

  /// 播放设置：已用 Desktop API 登录，代替授权开关
  ///
  /// In zh, this message translates to:
  /// **'播放和曲库都用这次登录，不用再授权。'**
  String get accountModeDesktopPlayback;

  /// No description provided for @playbackErrorDesktopSession.
  ///
  /// In zh, this message translates to:
  /// **'现在是 Desktop API 登录，这台设备放不了加密的歌曲。换成 Web 登录就能放'**
  String get playbackErrorDesktopSession;

  /// No description provided for @loginSwitchToWebMessage.
  ///
  /// In zh, this message translates to:
  /// **'换成 Web 登录要先退出现在的 Desktop API 登录。'**
  String get loginSwitchToWebMessage;

  /// No description provided for @loginPlaybackReady.
  ///
  /// In zh, this message translates to:
  /// **'全曲播放已就绪'**
  String get loginPlaybackReady;

  /// No description provided for @loginBack.
  ///
  /// In zh, this message translates to:
  /// **'返回'**
  String get loginBack;

  /// No description provided for @loginFailed.
  ///
  /// In zh, this message translates to:
  /// **'登录失败'**
  String get loginFailed;

  /// No description provided for @webLoginTitle.
  ///
  /// In zh, this message translates to:
  /// **'全曲播放：Web 登录'**
  String get webLoginTitle;

  /// No description provided for @webLoginCardTitle.
  ///
  /// In zh, this message translates to:
  /// **'全曲播放（Web 登录）'**
  String get webLoginCardTitle;

  /// No description provided for @webLoginReady.
  ///
  /// In zh, this message translates to:
  /// **'已就绪，可以播放完整曲目'**
  String get webLoginReady;

  /// No description provided for @webLoginRequired.
  ///
  /// In zh, this message translates to:
  /// **'登录一次以解锁完整曲目播放'**
  String get webLoginRequired;

  /// No description provided for @webLoginConsentHint.
  ///
  /// In zh, this message translates to:
  /// **'如果页面在等你确认，请点「同意」完成授权；其余步骤已自动完成'**
  String get webLoginConsentHint;

  /// No description provided for @webLoginPreparing.
  ///
  /// In zh, this message translates to:
  /// **'正在获取播放凭据…'**
  String get webLoginPreparing;

  /// No description provided for @webLoginAuthorizing.
  ///
  /// In zh, this message translates to:
  /// **'正在完成帐号授权…'**
  String get webLoginAuthorizing;

  /// No description provided for @webLoginFinishing.
  ///
  /// In zh, this message translates to:
  /// **'正在完成登录…'**
  String get webLoginFinishing;

  /// No description provided for @webLoginBackgroundHint.
  ///
  /// In zh, this message translates to:
  /// **'登录已完成，剩下的步骤在后台自动进行'**
  String get webLoginBackgroundHint;

  /// Web 登录页顶部提示：用 Google / Apple 注册的帐号改用邮箱 + 密码登录
  ///
  /// In zh, this message translates to:
  /// **'用 Google 或 Apple 注册的帐号请用「邮箱 + 密码」登录；没有密码可先在 Spotify 官网通过「忘记密码」设置。'**
  String get webLoginSocialHint;

  /// Android Web 登录页：系统 WebView 太旧时的提示，version 是 Chrome 主版本号
  ///
  /// In zh, this message translates to:
  /// **'系统 WebView 版本较旧（Chrome {version}），Apple 等第三方登录页可能打不开。可以先用浏览器给 Spotify 帐号设置密码（用 Apple 隐藏了邮箱的，填 Apple 生成的那个邮箱），再回到这里用邮箱 + 密码登录；也可以在应用商店更新「Android System WebView」后再试。'**
  String webLoginOldWebViewHint(String version);

  /// iOS 登录页打开 Spotify 注册页面的按钮
  ///
  /// In zh, this message translates to:
  /// **'注册 Spotify'**
  String get webLoginSignUp;

  /// iOS 无法打开 Spotify 注册或重设密码页时提示
  ///
  /// In zh, this message translates to:
  /// **'无法打开 Spotify 页面，请检查网络后重试。'**
  String get webLoginBrowserFailed;

  /// Android Web 登录页旧 WebView 提示上的按钮：在系统浏览器打开 Spotify 设置/重置密码页
  ///
  /// In zh, this message translates to:
  /// **'去设置密码'**
  String get webLoginSetPassword;

  /// Web 登录页右上角入口：改用从浏览器复制的 sp_dc 手动登录
  ///
  /// In zh, this message translates to:
  /// **'手动登录'**
  String get manualLoginEntry;

  /// No description provided for @manualLoginTitle.
  ///
  /// In zh, this message translates to:
  /// **'手动登录'**
  String get manualLoginTitle;

  /// No description provided for @manualLoginIntro.
  ///
  /// In zh, this message translates to:
  /// **'登录页打不开或卡住时（比如车机自带的 WebView 太旧），可以在能正常登录的浏览器里登录 open.spotify.com，再把名为 sp_dc 的 Cookie 复制到这里。电脑或手机上的浏览器都可以。'**
  String get manualLoginIntro;

  /// No description provided for @manualLoginSteps.
  ///
  /// In zh, this message translates to:
  /// **'电脑上的 Chrome / Edge：登录 open.spotify.com 后按 F12，打开「应用」（Application）→「Cookie」→ https://open.spotify.com，找到 sp_dc，复制它的值。也可以直接粘贴整段 Cookie，会自动取出 sp_dc。'**
  String get manualLoginSteps;

  /// No description provided for @manualLoginWarning.
  ///
  /// In zh, this message translates to:
  /// **'sp_dc 相当于你的帐号登录状态，只粘贴到这里，不要发给任何人。在那个浏览器里退出登录可能会让它失效。'**
  String get manualLoginWarning;

  /// No description provided for @manualLoginSpDcLabel.
  ///
  /// In zh, this message translates to:
  /// **'sp_dc'**
  String get manualLoginSpDcLabel;

  /// No description provided for @manualLoginSpDcHint.
  ///
  /// In zh, this message translates to:
  /// **'粘贴 sp_dc 的值或整段 Cookie'**
  String get manualLoginSpDcHint;

  /// No description provided for @manualLoginUaLabel.
  ///
  /// In zh, this message translates to:
  /// **'User-Agent（可选）'**
  String get manualLoginUaLabel;

  /// No description provided for @manualLoginUaHint.
  ///
  /// In zh, this message translates to:
  /// **'在那个浏览器的控制台输入 navigator.userAgent 复制结果；留空就用内置的'**
  String get manualLoginUaHint;

  /// No description provided for @manualLoginSubmit.
  ///
  /// In zh, this message translates to:
  /// **'登录'**
  String get manualLoginSubmit;

  /// No description provided for @manualLoginInvalidSpDc.
  ///
  /// In zh, this message translates to:
  /// **'没找到有效的 sp_dc，请检查粘贴的内容'**
  String get manualLoginInvalidSpDc;

  /// No description provided for @manualLoginInvalidUa.
  ///
  /// In zh, this message translates to:
  /// **'User-Agent 只能是一行英文字符'**
  String get manualLoginInvalidUa;

  /// No description provided for @manualLoginRejected.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 不接受这个 sp_dc，可能已经过期或退出登录了，请在浏览器里重新复制一次'**
  String get manualLoginRejected;

  /// 手动登录失败的提示，detail 是错误原因
  ///
  /// In zh, this message translates to:
  /// **'登录没有完成：{detail}'**
  String manualLoginFailed(String detail);

  /// Web 登录页里第三方登录（Apple / Google）打开的弹窗标题
  ///
  /// In zh, this message translates to:
  /// **'登录'**
  String get webLoginPopupTitle;

  /// No description provided for @loginBrowserFallback.
  ///
  /// In zh, this message translates to:
  /// **'无法自动打开浏览器，登录链接已复制，请粘贴到浏览器中打开'**
  String get loginBrowserFallback;

  /// No description provided for @loginBrowserTitle.
  ///
  /// In zh, this message translates to:
  /// **'在浏览器中完成登录'**
  String get loginBrowserTitle;

  /// No description provided for @loginBrowserSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'登录并同意授权后，这里会自动继续'**
  String get loginBrowserSubtitle;

  /// No description provided for @loginReopen.
  ///
  /// In zh, this message translates to:
  /// **'重新打开'**
  String get loginReopen;

  /// No description provided for @loginLinkCopied.
  ///
  /// In zh, this message translates to:
  /// **'登录链接已复制'**
  String get loginLinkCopied;

  /// No description provided for @loginCopyLink.
  ///
  /// In zh, this message translates to:
  /// **'复制链接'**
  String get loginCopyLink;

  /// No description provided for @updatesTitle.
  ///
  /// In zh, this message translates to:
  /// **'软件更新'**
  String get updatesTitle;

  /// No description provided for @updatesChannel.
  ///
  /// In zh, this message translates to:
  /// **'更新通道'**
  String get updatesChannel;

  /// No description provided for @updatesChannelHint.
  ///
  /// In zh, this message translates to:
  /// **'只会更新到实质版本号更高的版本，切换通道不会降级。'**
  String get updatesChannelHint;

  /// No description provided for @updatesChannelRelease.
  ///
  /// In zh, this message translates to:
  /// **'正式版（稳定）'**
  String get updatesChannelRelease;

  /// No description provided for @updatesChannelBeta.
  ///
  /// In zh, this message translates to:
  /// **'测试版'**
  String get updatesChannelBeta;

  /// No description provided for @updatesChannelSelfTest.
  ///
  /// In zh, this message translates to:
  /// **'自测版（开发者自测）'**
  String get updatesChannelSelfTest;

  /// No description provided for @updatesSelfTestWarningTitle.
  ///
  /// In zh, this message translates to:
  /// **'切换到自测版？'**
  String get updatesSelfTestWarningTitle;

  /// No description provided for @updatesSelfTestWarning.
  ///
  /// In zh, this message translates to:
  /// **'自测版由每次提交自动生成，未经任何验证，可能无法启动、丢失数据或损坏设置，请勿日常使用。版本只能升不能降：装上自测版后，需等正式版版本号超过它才能回到正式版。'**
  String get updatesSelfTestWarning;

  /// No description provided for @updatesSelfTestConfirm.
  ///
  /// In zh, this message translates to:
  /// **'我是开发者，仍然切换'**
  String get updatesSelfTestConfirm;

  /// No description provided for @updatesBuild.
  ///
  /// In zh, this message translates to:
  /// **'实质版本号 {build}'**
  String updatesBuild(int build);

  /// No description provided for @updatesMode.
  ///
  /// In zh, this message translates to:
  /// **'更新方式'**
  String get updatesMode;

  /// No description provided for @updatesManual.
  ///
  /// In zh, this message translates to:
  /// **'手动更新'**
  String get updatesManual;

  /// No description provided for @updatesAutomatic.
  ///
  /// In zh, this message translates to:
  /// **'自动下载更新'**
  String get updatesAutomatic;

  /// No description provided for @updatesDisabled.
  ///
  /// In zh, this message translates to:
  /// **'不检查更新'**
  String get updatesDisabled;

  /// No description provided for @updatesHint.
  ///
  /// In zh, this message translates to:
  /// **'自动检查新版本。自动模式在后台下载，完成后由你确认安装，不会中断播放。'**
  String get updatesHint;

  /// No description provided for @updatesCheck.
  ///
  /// In zh, this message translates to:
  /// **'检查更新'**
  String get updatesCheck;

  /// No description provided for @updatesChecking.
  ///
  /// In zh, this message translates to:
  /// **'正在检查更新…'**
  String get updatesChecking;

  /// No description provided for @updatesCurrent.
  ///
  /// In zh, this message translates to:
  /// **'当前版本'**
  String get updatesCurrent;

  /// No description provided for @updatesUpToDate.
  ///
  /// In zh, this message translates to:
  /// **'已是最新版本'**
  String get updatesUpToDate;

  /// No description provided for @updatesAvailable.
  ///
  /// In zh, this message translates to:
  /// **'发现新版本'**
  String get updatesAvailable;

  /// No description provided for @updatesNotes.
  ///
  /// In zh, this message translates to:
  /// **'更新内容'**
  String get updatesNotes;

  /// No description provided for @updatesNoNotes.
  ///
  /// In zh, this message translates to:
  /// **'此版本未提供更新说明。'**
  String get updatesNoNotes;

  /// No description provided for @updatesDownload.
  ///
  /// In zh, this message translates to:
  /// **'下载更新'**
  String get updatesDownload;

  /// No description provided for @updatesDownloading.
  ///
  /// In zh, this message translates to:
  /// **'正在下载并校验…'**
  String get updatesDownloading;

  /// No description provided for @updatesReady.
  ///
  /// In zh, this message translates to:
  /// **'更新已就绪'**
  String get updatesReady;

  /// No description provided for @updatesReadyHint.
  ///
  /// In zh, this message translates to:
  /// **'更新包已下载并校验通过。安装会关闭应用，也可稍后在设置中继续。'**
  String get updatesReadyHint;

  /// No description provided for @updatesAndroidHint.
  ///
  /// In zh, this message translates to:
  /// **'APK 已下载并通过校验。确认后打开系统安装程序。'**
  String get updatesAndroidHint;

  /// No description provided for @updatesInstall.
  ///
  /// In zh, this message translates to:
  /// **'重启并安装'**
  String get updatesInstall;

  /// No description provided for @updatesInstallApk.
  ///
  /// In zh, this message translates to:
  /// **'安装 APK'**
  String get updatesInstallApk;

  /// No description provided for @updatesInstalling.
  ///
  /// In zh, this message translates to:
  /// **'正在准备安装…'**
  String get updatesInstalling;

  /// No description provided for @updatesSkip.
  ///
  /// In zh, this message translates to:
  /// **'跳过本次更新'**
  String get updatesSkip;

  /// No description provided for @updatesLater.
  ///
  /// In zh, this message translates to:
  /// **'稍后'**
  String get updatesLater;

  /// No description provided for @updatesPage.
  ///
  /// In zh, this message translates to:
  /// **'手动更新 · 发布页面'**
  String get updatesPage;

  /// No description provided for @updatesFailed.
  ///
  /// In zh, this message translates to:
  /// **'更新失败，请重试或前往发布页面。'**
  String get updatesFailed;

  /// No description provided for @updatesPermission.
  ///
  /// In zh, this message translates to:
  /// **'请允许 Flutify 安装未知来源应用，返回后再次点击「安装 APK」。'**
  String get updatesPermission;

  /// No description provided for @updatesUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'此平台暂不提供应用内安装，请通过发布页面手动更新。'**
  String get updatesUnsupported;

  /// No description provided for @updatesDetails.
  ///
  /// In zh, this message translates to:
  /// **'查看更新'**
  String get updatesDetails;

  /// No description provided for @webLoginRegionChecking.
  ///
  /// In zh, this message translates to:
  /// **'正在检测网络地区…'**
  String get webLoginRegionChecking;

  /// No description provided for @webLoginRegionCheckingHint.
  ///
  /// In zh, this message translates to:
  /// **'登录页加载前先确认当前网络出口，避免在不可用的地区登录失败'**
  String get webLoginRegionCheckingHint;

  /// No description provided for @webLoginRegionBlockedTitle.
  ///
  /// In zh, this message translates to:
  /// **'当前网络出口位于中国大陆'**
  String get webLoginRegionBlockedTitle;

  /// No description provided for @webLoginRegionBlockedBody.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 在中国大陆不可用，登录大概率会失败或被限制。请开启代理并切换到海外节点，然后重新检测。'**
  String get webLoginRegionBlockedBody;

  /// No description provided for @webLoginRegionRecheck.
  ///
  /// In zh, this message translates to:
  /// **'重新检测'**
  String get webLoginRegionRecheck;

  /// No description provided for @webLoginRegionForceSkip.
  ///
  /// In zh, this message translates to:
  /// **'强制跳过'**
  String get webLoginRegionForceSkip;

  /// No description provided for @webLoginRegionSkipThisRun.
  ///
  /// In zh, this message translates to:
  /// **'本次打开跳过检测'**
  String get webLoginRegionSkipThisRun;

  /// No description provided for @settingsAnimDebugSection.
  ///
  /// In zh, this message translates to:
  /// **'动画调试（临时）'**
  String get settingsAnimDebugSection;

  /// No description provided for @settingsAnimDebugFooter.
  ///
  /// In zh, this message translates to:
  /// **'仅本次运行有效，重启后恢复。用于定位卡顿：逐项关闭，看哪一项关掉后变流畅。'**
  String get settingsAnimDebugFooter;

  /// No description provided for @settingsAnimDebugResetAll.
  ///
  /// In zh, this message translates to:
  /// **'全部恢复'**
  String get settingsAnimDebugResetAll;

  /// No description provided for @settingsAnimDebugAllMotion.
  ///
  /// In zh, this message translates to:
  /// **'关闭所有过渡动画'**
  String get settingsAnimDebugAllMotion;

  /// No description provided for @settingsAnimDebugAllMotionSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'等同系统“移除动画”：界面过渡与流动背景都会停止'**
  String get settingsAnimDebugAllMotionSubtitle;

  /// No description provided for @settingsAnimDebugLyricsLine.
  ///
  /// In zh, this message translates to:
  /// **'关闭歌词行对焦动画'**
  String get settingsAnimDebugLyricsLine;

  /// No description provided for @settingsAnimDebugLyricsLineSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'行的放大、模糊、透明度渐变改为直接切换'**
  String get settingsAnimDebugLyricsLineSubtitle;

  /// No description provided for @settingsAnimDebugLyricsScroll.
  ///
  /// In zh, this message translates to:
  /// **'关闭歌词切行滚动动画'**
  String get settingsAnimDebugLyricsScroll;

  /// No description provided for @settingsAnimDebugLyricsScrollSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'切换歌词行时列表直接跳到位置，没有位移过渡'**
  String get settingsAnimDebugLyricsScrollSubtitle;

  /// No description provided for @settingsAnimDebugLyricsMask.
  ///
  /// In zh, this message translates to:
  /// **'关闭歌词边缘渐隐遮罩'**
  String get settingsAnimDebugLyricsMask;

  /// No description provided for @settingsAnimDebugLyricsMaskSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'去掉歌词区上下边缘的整块离屏遮罩层'**
  String get settingsAnimDebugLyricsMaskSubtitle;

  /// No description provided for @settingsAnimDebugGlass.
  ///
  /// In zh, this message translates to:
  /// **'关闭玻璃背景模糊'**
  String get settingsAnimDebugGlass;

  /// No description provided for @settingsAnimDebugGlassSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'玻璃卡片与按钮不再每帧模糊下方画面'**
  String get settingsAnimDebugGlassSubtitle;

  /// No description provided for @settingsAnimDebugBackground.
  ///
  /// In zh, this message translates to:
  /// **'关闭流动背景动画'**
  String get settingsAnimDebugBackground;

  /// No description provided for @settingsAnimDebugBackgroundSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'歌词背景停在静态画面'**
  String get settingsAnimDebugBackgroundSubtitle;

  /// No description provided for @settingsExternalLyricsSection.
  ///
  /// In zh, this message translates to:
  /// **'车机与状态栏歌词'**
  String get settingsExternalLyricsSection;

  /// No description provided for @settingsEqualizer.
  ///
  /// In zh, this message translates to:
  /// **'均衡器'**
  String get settingsEqualizer;

  /// No description provided for @settingsEqualizerSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'调整各频段的音量，只对这台设备播放的声音起作用。'**
  String get settingsEqualizerSubtitle;

  /// No description provided for @settingsEqualizerPreset.
  ///
  /// In zh, this message translates to:
  /// **'预设'**
  String get settingsEqualizerPreset;

  /// No description provided for @settingsEqualizerReset.
  ///
  /// In zh, this message translates to:
  /// **'全部归零'**
  String get settingsEqualizerReset;

  /// No description provided for @equalizerBand.
  ///
  /// In zh, this message translates to:
  /// **'{frequency} 赫兹'**
  String equalizerBand(int frequency);

  /// No description provided for @equalizerFlat.
  ///
  /// In zh, this message translates to:
  /// **'平直'**
  String get equalizerFlat;

  /// No description provided for @equalizerBassBoost.
  ///
  /// In zh, this message translates to:
  /// **'低音增强'**
  String get equalizerBassBoost;

  /// No description provided for @equalizerBassReducer.
  ///
  /// In zh, this message translates to:
  /// **'低音减弱'**
  String get equalizerBassReducer;

  /// No description provided for @equalizerTrebleBoost.
  ///
  /// In zh, this message translates to:
  /// **'高音增强'**
  String get equalizerTrebleBoost;

  /// No description provided for @equalizerTrebleReducer.
  ///
  /// In zh, this message translates to:
  /// **'高音减弱'**
  String get equalizerTrebleReducer;

  /// No description provided for @equalizerVocal.
  ///
  /// In zh, this message translates to:
  /// **'人声'**
  String get equalizerVocal;

  /// No description provided for @equalizerPop.
  ///
  /// In zh, this message translates to:
  /// **'流行'**
  String get equalizerPop;

  /// No description provided for @equalizerRock.
  ///
  /// In zh, this message translates to:
  /// **'摇滚'**
  String get equalizerRock;

  /// No description provided for @equalizerHipHop.
  ///
  /// In zh, this message translates to:
  /// **'嘻哈'**
  String get equalizerHipHop;

  /// No description provided for @equalizerElectronic.
  ///
  /// In zh, this message translates to:
  /// **'电子'**
  String get equalizerElectronic;

  /// No description provided for @equalizerJazz.
  ///
  /// In zh, this message translates to:
  /// **'爵士'**
  String get equalizerJazz;

  /// No description provided for @equalizerClassical.
  ///
  /// In zh, this message translates to:
  /// **'古典'**
  String get equalizerClassical;

  /// No description provided for @equalizerAcoustic.
  ///
  /// In zh, this message translates to:
  /// **'不插电'**
  String get equalizerAcoustic;

  /// No description provided for @equalizerCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义'**
  String get equalizerCustom;

  /// No description provided for @settingsBluetoothLyrics.
  ///
  /// In zh, this message translates to:
  /// **'蓝牙歌词'**
  String get settingsBluetoothLyrics;

  /// No description provided for @settingsBluetoothLyricsSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'连接蓝牙音频设备时，标题显示当前歌词行，艺人与专辑显示「歌名 - 艺人」，车机屏幕可逐句显示歌词'**
  String get settingsBluetoothLyricsSubtitle;

  /// No description provided for @bluetoothLyricsOff.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get bluetoothLyricsOff;

  /// No description provided for @bluetoothLyricsCar.
  ///
  /// In zh, this message translates to:
  /// **'车载设备'**
  String get bluetoothLyricsCar;

  /// No description provided for @bluetoothLyricsAll.
  ///
  /// In zh, this message translates to:
  /// **'所有设备'**
  String get bluetoothLyricsAll;

  /// No description provided for @settingsBluetoothLyricsTranslation.
  ///
  /// In zh, this message translates to:
  /// **'附带译文'**
  String get settingsBluetoothLyricsTranslation;

  /// No description provided for @settingsBluetoothLyricsTranslationSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'有译文时标题显示为「原文 / 译文」'**
  String get settingsBluetoothLyricsTranslationSubtitle;

  /// No description provided for @settingsBluetoothPermission.
  ///
  /// In zh, this message translates to:
  /// **'允许识别蓝牙设备'**
  String get settingsBluetoothPermission;

  /// No description provided for @settingsBluetoothPermissionSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'识别车载设备需要「附近的设备」权限'**
  String get settingsBluetoothPermissionSubtitle;

  /// No description provided for @settingsBluetoothPermissionGrant.
  ///
  /// In zh, this message translates to:
  /// **'授权'**
  String get settingsBluetoothPermissionGrant;

  /// No description provided for @settingsBluetoothDevices.
  ///
  /// In zh, this message translates to:
  /// **'已连接的蓝牙设备'**
  String get settingsBluetoothDevices;

  /// No description provided for @settingsBluetoothDevicesEmpty.
  ///
  /// In zh, this message translates to:
  /// **'当前没有连接蓝牙音频设备'**
  String get settingsBluetoothDevicesEmpty;

  /// No description provided for @bluetoothDeviceUnnamed.
  ///
  /// In zh, this message translates to:
  /// **'未命名设备'**
  String get bluetoothDeviceUnnamed;

  /// No description provided for @bluetoothDeviceCar.
  ///
  /// In zh, this message translates to:
  /// **'已识别为车载设备，自动显示歌词'**
  String get bluetoothDeviceCar;

  /// No description provided for @bluetoothDeviceAll.
  ///
  /// In zh, this message translates to:
  /// **'所有设备模式下自动显示歌词'**
  String get bluetoothDeviceAll;

  /// No description provided for @bluetoothDeviceManual.
  ///
  /// In zh, this message translates to:
  /// **'在此设备上也显示歌词'**
  String get bluetoothDeviceManual;

  /// No description provided for @settingsFlymeLyrics.
  ///
  /// In zh, this message translates to:
  /// **'Flyme 状态栏歌词'**
  String get settingsFlymeLyrics;

  /// No description provided for @settingsFlymeLyricsSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'播放时在魅族 Flyme 的状态栏显示当前歌词行'**
  String get settingsFlymeLyricsSubtitle;

  /// No description provided for @settingsLiveLyrics.
  ///
  /// In zh, this message translates to:
  /// **'实时歌词通知'**
  String get settingsLiveLyrics;

  /// No description provided for @settingsLiveLyricsSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'播放时把正在唱的歌词显示在状态栏和锁屏上，会多出一条通知。'**
  String get settingsLiveLyricsSubtitle;

  /// No description provided for @settingsLiveLyricsBlocked.
  ///
  /// In zh, this message translates to:
  /// **'系统还没有允许'**
  String get settingsLiveLyricsBlocked;

  /// No description provided for @settingsLiveLyricsBlockedSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'需要在系统设置里允许 Flutify 发送通知和实时通知。'**
  String get settingsLiveLyricsBlockedSubtitle;

  /// No description provided for @settingsLockScreenLyricsSection.
  ///
  /// In zh, this message translates to:
  /// **'锁屏歌词'**
  String get settingsLockScreenLyricsSection;

  /// No description provided for @settingsIslandLyrics.
  ///
  /// In zh, this message translates to:
  /// **'锁屏和灵动岛歌词'**
  String get settingsIslandLyrics;

  /// No description provided for @settingsIslandLyricsSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'播放时把正在唱的歌词显示在锁屏和灵动岛上，要在 App 打开时开始播放。App 在后台太久、系统不再接收更新时，只显示歌名。'**
  String get settingsIslandLyricsSubtitle;

  /// No description provided for @settingsIslandLyricsBlockedSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'需要在系统设置里允许 Flutify 使用实时活动。'**
  String get settingsIslandLyricsBlockedSubtitle;

  /// No description provided for @settingsIslandLyricsTransparent.
  ///
  /// In zh, this message translates to:
  /// **'锁屏卡片透明背景'**
  String get settingsIslandLyricsTransparent;

  /// No description provided for @settingsIslandLyricsTransparentSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'透出壁纸。壁纸太亮或太花时，字可能看不清。'**
  String get settingsIslandLyricsTransparentSubtitle;

  /// No description provided for @settingsIslandLyricsProgress.
  ///
  /// In zh, this message translates to:
  /// **'锁屏卡片进度条'**
  String get settingsIslandLyricsProgress;

  /// No description provided for @settingsIslandLyricsProgressSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'关掉后，灵动岛展开时也不显示'**
  String get settingsIslandLyricsProgressSubtitle;

  /// No description provided for @liveLyricsChannel.
  ///
  /// In zh, this message translates to:
  /// **'实时歌词'**
  String get liveLyricsChannel;

  /// No description provided for @audioOutputTitle.
  ///
  /// In zh, this message translates to:
  /// **'本机音频设备'**
  String get audioOutputTitle;

  /// No description provided for @audioOutputSystemDefault.
  ///
  /// In zh, this message translates to:
  /// **'系统默认设备'**
  String get audioOutputSystemDefault;

  /// No description provided for @audioOutputSelected.
  ///
  /// In zh, this message translates to:
  /// **'正在输出'**
  String get audioOutputSelected;

  /// No description provided for @audioOutputSystemSwitcher.
  ///
  /// In zh, this message translates to:
  /// **'选择输出设备'**
  String get audioOutputSystemSwitcher;

  /// No description provided for @audioOutputSystemSwitcherSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'打开系统输出面板：手机扬声器、蓝牙、有线耳机'**
  String get audioOutputSystemSwitcherSubtitle;

  /// No description provided for @audioOutputSystemUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'此系统没有可用的输出切换面板'**
  String get audioOutputSystemUnavailable;

  /// No description provided for @audioOutputWebViewNote.
  ///
  /// In zh, this message translates to:
  /// **'当前由浏览器内核播放，暂不支持切换，使用系统默认设备'**
  String get audioOutputWebViewNote;

  /// 设备面板里显示当前实际出声的播放引擎
  ///
  /// In zh, this message translates to:
  /// **'当前播放引擎：{engine}'**
  String playbackEngineCurrent(String engine);

  /// No description provided for @playbackEngineLocal.
  ///
  /// In zh, this message translates to:
  /// **'本机播放器'**
  String get playbackEngineLocal;

  /// No description provided for @playbackEngineWebView.
  ///
  /// In zh, this message translates to:
  /// **'WebView（浏览器内核）'**
  String get playbackEngineWebView;

  /// No description provided for @playbackEngineAndroid.
  ///
  /// In zh, this message translates to:
  /// **'Android 原生播放'**
  String get playbackEngineAndroid;

  /// No description provided for @backupTitle.
  ///
  /// In zh, this message translates to:
  /// **'歌单备份'**
  String get backupTitle;

  /// No description provided for @backupFooter.
  ///
  /// In zh, this message translates to:
  /// **'查看各帐号的已点赞歌曲和歌单，可勾选其中一部分一键导入当前帐号。'**
  String get backupFooter;

  /// No description provided for @backupUnsyncedTitle.
  ///
  /// In zh, this message translates to:
  /// **'同步本机歌单到 Spotify'**
  String get backupUnsyncedTitle;

  /// No description provided for @backupUnsyncedSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'有 {count} 个歌单只保存在本机，尚未写入帐号音乐库'**
  String backupUnsyncedSubtitle(int count);

  /// No description provided for @backupEnable.
  ///
  /// In zh, this message translates to:
  /// **'启用歌单备份'**
  String get backupEnable;

  /// No description provided for @backupEnableSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'自动备份本机帐号，也可通过独立 WebView 备份其他帐号的收藏歌单'**
  String get backupEnableSubtitle;

  /// No description provided for @backupAutoCurrent.
  ///
  /// In zh, this message translates to:
  /// **'自动备份本机帐号'**
  String get backupAutoCurrent;

  /// No description provided for @backupAutoCurrentSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'收藏变动后立即保存，不等定时备份'**
  String get backupAutoCurrentSubtitle;

  /// No description provided for @backupInterval.
  ///
  /// In zh, this message translates to:
  /// **'备份频率'**
  String get backupInterval;

  /// No description provided for @backupIntervalSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'最短 20 分钟，避免触发服务端限流'**
  String get backupIntervalSubtitle;

  /// No description provided for @backupIntervalMinutes.
  ///
  /// In zh, this message translates to:
  /// **'{minutes} 分钟'**
  String backupIntervalMinutes(int minutes);

  /// No description provided for @backupIntervalHours.
  ///
  /// In zh, this message translates to:
  /// **'{hours} 小时'**
  String backupIntervalHours(int hours);

  /// No description provided for @backupIntervalDays.
  ///
  /// In zh, this message translates to:
  /// **'{days} 天'**
  String backupIntervalDays(int days);

  /// No description provided for @backupAddAccount.
  ///
  /// In zh, this message translates to:
  /// **'添加要同步歌单的帐号'**
  String get backupAddAccount;

  /// No description provided for @backupAddAccountSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'在独立 WebView 中登录 open.spotify.com，读取其收藏的歌单'**
  String get backupAddAccountSubtitle;

  /// No description provided for @backupSyncToAccount.
  ///
  /// In zh, this message translates to:
  /// **'一键同步已备份的歌单到本帐号'**
  String get backupSyncToAccount;

  /// No description provided for @backupSyncToAccountSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'把已勾选帐号的已点赞歌曲并入本帐号，歌单同步到本帐号'**
  String get backupSyncToAccountSubtitle;

  /// No description provided for @backupNow.
  ///
  /// In zh, this message translates to:
  /// **'立即备份全部帐号'**
  String get backupNow;

  /// No description provided for @backupNowSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'拉取各帐号最新收藏并保存到本地'**
  String get backupNowSubtitle;

  /// No description provided for @backupAccountAdded.
  ///
  /// In zh, this message translates to:
  /// **'已备份帐号「{title}」（{liked}，{playlists}）'**
  String backupAccountAdded(String title, String liked, String playlists);

  /// No description provided for @backupAccountAddFailed.
  ///
  /// In zh, this message translates to:
  /// **'添加备份帐号失败：{error}'**
  String backupAccountAddFailed(String error);

  /// No description provided for @backupSynced.
  ///
  /// In zh, this message translates to:
  /// **'已同步 {playlists}，并入 {liked}'**
  String backupSynced(String playlists, String liked);

  /// No description provided for @backupImporting.
  ///
  /// In zh, this message translates to:
  /// **'正在后台导入 {playlists}…'**
  String backupImporting(String playlists);

  /// No description provided for @backupImported.
  ///
  /// In zh, this message translates to:
  /// **'已导入 {playlists}，并入 {liked}'**
  String backupImported(String playlists, String liked);

  /// No description provided for @backupSavedAll.
  ///
  /// In zh, this message translates to:
  /// **'已保存全部帐号的收藏歌单'**
  String get backupSavedAll;

  /// No description provided for @backupSelectedHeader.
  ///
  /// In zh, this message translates to:
  /// **'已保存的歌单（已选 {selected} / {total}）'**
  String backupSelectedHeader(int selected, int total);

  /// No description provided for @backupImportSelected.
  ///
  /// In zh, this message translates to:
  /// **'导入所选歌单（{count}）'**
  String backupImportSelected(int count);

  /// No description provided for @backupBadgePrevious.
  ///
  /// In zh, this message translates to:
  /// **'以前登录的帐号'**
  String get backupBadgePrevious;

  /// No description provided for @backupBadgeExternal.
  ///
  /// In zh, this message translates to:
  /// **'外部备份帐号'**
  String get backupBadgeExternal;

  /// No description provided for @backupBadgeCurrent.
  ///
  /// In zh, this message translates to:
  /// **'本帐号'**
  String get backupBadgeCurrent;

  /// No description provided for @backupFromThisAccount.
  ///
  /// In zh, this message translates to:
  /// **'来自本帐号'**
  String get backupFromThisAccount;

  /// No description provided for @backupPublic.
  ///
  /// In zh, this message translates to:
  /// **'公开'**
  String get backupPublic;

  /// No description provided for @backupNotPublic.
  ///
  /// In zh, this message translates to:
  /// **'非公开'**
  String get backupNotPublic;

  /// No description provided for @backupPublicHint.
  ///
  /// In zh, this message translates to:
  /// **'不登录也能查看'**
  String get backupPublicHint;

  /// No description provided for @backupNotPublicHint.
  ///
  /// In zh, this message translates to:
  /// **'不登录查看不到'**
  String get backupNotPublicHint;

  /// 歌单已列入备份但曲目还没读到，songs 是已格式化的歌曲数
  ///
  /// In zh, this message translates to:
  /// **'{songs}（未保存）'**
  String backupTracksNotSaved(String songs);

  /// No description provided for @backupAccountTitle.
  ///
  /// In zh, this message translates to:
  /// **'{title}（{badge}）'**
  String backupAccountTitle(String title, String badge);

  /// No description provided for @backupAccountSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'已保存 {liked} · {playlists}'**
  String backupAccountSubtitle(String liked, String playlists);

  /// No description provided for @backupIncludeInSync.
  ///
  /// In zh, this message translates to:
  /// **'参与一键同步'**
  String get backupIncludeInSync;

  /// No description provided for @backupRemoveAccount.
  ///
  /// In zh, this message translates to:
  /// **'移除该备份帐号'**
  String get backupRemoveAccount;

  /// No description provided for @backupExitMultiSelect.
  ///
  /// In zh, this message translates to:
  /// **'退出多选'**
  String get backupExitMultiSelect;

  /// No description provided for @backupPickTracksImport.
  ///
  /// In zh, this message translates to:
  /// **'选择部分歌曲导入'**
  String get backupPickTracksImport;

  /// No description provided for @backupPickTracks.
  ///
  /// In zh, this message translates to:
  /// **'多选收藏歌曲'**
  String get backupPickTracks;

  /// No description provided for @backupDialogImportTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择要导入的歌曲 · {name}'**
  String backupDialogImportTitle(String name);

  /// No description provided for @backupDialogPickTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择要收藏的歌曲 · {name}'**
  String backupDialogPickTitle(String name);

  /// No description provided for @backupDeselectAll.
  ///
  /// In zh, this message translates to:
  /// **'取消全选'**
  String get backupDeselectAll;

  /// No description provided for @backupSelectedCount.
  ///
  /// In zh, this message translates to:
  /// **'已选 {selected} / {total} 首'**
  String backupSelectedCount(int selected, int total);

  /// No description provided for @backupImportedAsPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'已将所选 {songs} 导入为歌单「{name}」'**
  String backupImportedAsPlaylist(String songs, String name);

  /// No description provided for @backupImportAsPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'导入为歌单（{count}）'**
  String backupImportAsPlaylist(int count);

  /// No description provided for @backupImportAsPlaylistShort.
  ///
  /// In zh, this message translates to:
  /// **'导入为本帐号歌单'**
  String get backupImportAsPlaylistShort;

  /// No description provided for @backupLikedMerged.
  ///
  /// In zh, this message translates to:
  /// **'已将 {songs} 并入「已点赞的歌曲」（新增 {added} 首）'**
  String backupLikedMerged(String songs, int added);

  /// No description provided for @backupLikedSaved.
  ///
  /// In zh, this message translates to:
  /// **'已收藏 {songs}（新增 {added} 首）'**
  String backupLikedSaved(String songs, int added);

  /// No description provided for @backupMergeLiked.
  ///
  /// In zh, this message translates to:
  /// **'并入已点赞歌曲（{count}）'**
  String backupMergeLiked(int count);

  /// No description provided for @backupMergeLikedShort.
  ///
  /// In zh, this message translates to:
  /// **'并入已点赞歌曲'**
  String get backupMergeLikedShort;

  /// No description provided for @backupSaveSelected.
  ///
  /// In zh, this message translates to:
  /// **'收藏所选歌曲（{count}）'**
  String backupSaveSelected(int count);

  /// No description provided for @backupLoginTitle.
  ///
  /// In zh, this message translates to:
  /// **'登录要备份的 Spotify 帐号'**
  String get backupLoginTitle;

  /// No description provided for @playlistSyncTitle.
  ///
  /// In zh, this message translates to:
  /// **'同步歌单到 Spotify'**
  String get playlistSyncTitle;

  /// No description provided for @playlistSyncIntro.
  ///
  /// In zh, this message translates to:
  /// **'旧版本中收藏、新建或从备份导入的歌单只保存在本机，官方客户端和网页版看不到。勾选后写入当前帐号：他人的歌单加入音乐库，本机歌单在帐号中新建同名歌单。'**
  String get playlistSyncIntro;

  /// No description provided for @playlistSyncDone.
  ///
  /// In zh, this message translates to:
  /// **'同步完成：{count} 个歌单已写入帐号。'**
  String playlistSyncDone(int count);

  /// No description provided for @playlistSyncPartial.
  ///
  /// In zh, this message translates to:
  /// **'同步完成：成功 {done} 个，失败 {failed} 个，可重试。'**
  String playlistSyncPartial(int done, int failed);

  /// No description provided for @playlistSyncAllDone.
  ///
  /// In zh, this message translates to:
  /// **'所有歌单都已同步到 Spotify。'**
  String get playlistSyncAllDone;

  /// No description provided for @playlistSyncRunning.
  ///
  /// In zh, this message translates to:
  /// **'正在同步，请勿关闭此页面…'**
  String get playlistSyncRunning;

  /// No description provided for @playlistSyncSelected.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count} 个'**
  String playlistSyncSelected(int count);

  /// No description provided for @playlistSyncStart.
  ///
  /// In zh, this message translates to:
  /// **'开始同步'**
  String get playlistSyncStart;

  /// No description provided for @playlistSyncCreate.
  ///
  /// In zh, this message translates to:
  /// **'在帐号中新建歌单（{songs}）'**
  String playlistSyncCreate(String songs);

  /// No description provided for @playlistSyncAdd.
  ///
  /// In zh, this message translates to:
  /// **'添加到音乐库'**
  String get playlistSyncAdd;

  /// No description provided for @playlistSyncStateRunning.
  ///
  /// In zh, this message translates to:
  /// **'正在同步…'**
  String get playlistSyncStateRunning;

  /// No description provided for @playlistSyncStateDone.
  ///
  /// In zh, this message translates to:
  /// **'已同步'**
  String get playlistSyncStateDone;

  /// No description provided for @playlistSyncStateFailed.
  ///
  /// In zh, this message translates to:
  /// **'失败：{error}'**
  String playlistSyncStateFailed(String error);

  /// No description provided for @playlistSyncPromptTitle.
  ///
  /// In zh, this message translates to:
  /// **'有 {count} 个歌单未同步到 Spotify'**
  String playlistSyncPromptTitle(int count);

  /// No description provided for @playlistSyncPromptBody.
  ///
  /// In zh, this message translates to:
  /// **'旧版本中收藏、新建或从备份导入的歌单只保存在本机，官方客户端和网页版看不到。现在收藏 / 取消收藏会同步到帐号，之前遗留的歌单可补同步。\n\n之后也可在「设置 → 存储与备份 → 歌单备份」找到入口。'**
  String get playlistSyncPromptBody;

  /// No description provided for @playlistSyncPromptLater.
  ///
  /// In zh, this message translates to:
  /// **'以后再说'**
  String get playlistSyncPromptLater;

  /// No description provided for @playlistSyncPromptGo.
  ///
  /// In zh, this message translates to:
  /// **'去同步'**
  String get playlistSyncPromptGo;

  /// No description provided for @playerCanvasPlay.
  ///
  /// In zh, this message translates to:
  /// **'播放 Canvas'**
  String get playerCanvasPlay;

  /// No description provided for @playerCanvasStop.
  ///
  /// In zh, this message translates to:
  /// **'停止 Canvas'**
  String get playerCanvasStop;

  /// No description provided for @playlistCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个歌单'**
  String playlistCount(int count);

  /// No description provided for @likedSongCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 首已点赞歌曲'**
  String likedSongCount(int count);

  /// No description provided for @authErrorSessionInvalidated.
  ///
  /// In zh, this message translates to:
  /// **'登录已失效，请重新登录'**
  String get authErrorSessionInvalidated;

  /// No description provided for @authErrorSessionExpired.
  ///
  /// In zh, this message translates to:
  /// **'登录已过期，请重新登录'**
  String get authErrorSessionExpired;

  /// No description provided for @authErrorNetwork.
  ///
  /// In zh, this message translates to:
  /// **'无法连接到 Spotify，请检查网络或代理'**
  String get authErrorNetwork;

  /// No description provided for @authErrorFailed.
  ///
  /// In zh, this message translates to:
  /// **'登录失败：{detail}'**
  String authErrorFailed(String detail);

  /// No description provided for @webLoginSaveSessionFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存 Web 会话失败：{detail}'**
  String webLoginSaveSessionFailed(String detail);

  /// No description provided for @webLoginSessionRejected.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 拒绝了这次登录（HTTP 401），请重试；反复出现多半是代理或 VPN 出口被拦截。'**
  String get webLoginSessionRejected;

  /// No description provided for @webLoginTlsIntercepted.
  ///
  /// In zh, this message translates to:
  /// **'TLS 证书验证失败，无法连接 Spotify（{detail}）。若有代理或安全软件在拦截 HTTPS，请为其配置公共证书，或先关闭。'**
  String webLoginTlsIntercepted(String detail);

  /// No description provided for @webLoginTokenPending.
  ///
  /// In zh, this message translates to:
  /// **'Web token 暂未取到（{detail}），稍后会自动重试'**
  String webLoginTokenPending(String detail);

  /// No description provided for @webLoginPageBlank.
  ///
  /// In zh, this message translates to:
  /// **'登录页没有显示出来。点重试再加载一次，还是不行就用右上角的「手动登录」'**
  String get webLoginPageBlank;

  /// No description provided for @webLoginPreparationFailed.
  ///
  /// In zh, this message translates to:
  /// **'WebView Cookie 清理失败，请重试'**
  String get webLoginPreparationFailed;

  /// No description provided for @radioFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法开始歌曲电台，请稍后重试'**
  String get radioFailed;

  /// No description provided for @startupFailed.
  ///
  /// In zh, this message translates to:
  /// **'启动失败：{stage}'**
  String startupFailed(String stage);

  /// No description provided for @startupTimeout.
  ///
  /// In zh, this message translates to:
  /// **'{stage} 这一步等得太久了。应用还在继续尝试，好了会自动进入。'**
  String startupTimeout(String stage);

  /// No description provided for @startupCopyHint.
  ///
  /// In zh, this message translates to:
  /// **'请复制诊断信息反馈，然后关闭并重新打开应用。'**
  String get startupCopyHint;

  /// No description provided for @startupCopyDiagnostics.
  ///
  /// In zh, this message translates to:
  /// **'复制诊断信息'**
  String get startupCopyDiagnostics;

  /// 启动失败 / 超时页的按钮：结束整个进程后重新打开应用（安卓）
  ///
  /// In zh, this message translates to:
  /// **'重新启动'**
  String get startupRestart;

  /// No description provided for @startupRestartHint.
  ///
  /// In zh, this message translates to:
  /// **'可以先点「重新启动」再试一次；还不行的话，请复制诊断信息反馈。'**
  String get startupRestartHint;

  /// No description provided for @hyperGlassPresetLarge.
  ///
  /// In zh, this message translates to:
  /// **'通用大卡'**
  String get hyperGlassPresetLarge;

  /// No description provided for @hyperGlassPresetPurple.
  ///
  /// In zh, this message translates to:
  /// **'着色紫'**
  String get hyperGlassPresetPurple;

  /// No description provided for @hyperGlassPresetBlue.
  ///
  /// In zh, this message translates to:
  /// **'着色蓝'**
  String get hyperGlassPresetBlue;

  /// No description provided for @hyperGlassPresetBionic.
  ///
  /// In zh, this message translates to:
  /// **'仿生玻璃'**
  String get hyperGlassPresetBionic;

  /// No description provided for @hyperGlassPreviewHint.
  ///
  /// In zh, this message translates to:
  /// **'{name} · 按住体验折射高光'**
  String hyperGlassPreviewHint(String name);

  /// No description provided for @libraryErrorNotSignedIn.
  ///
  /// In zh, this message translates to:
  /// **'未登录，无法同步到 Spotify 帐号'**
  String get libraryErrorNotSignedIn;

  /// No description provided for @libraryErrorRead.
  ///
  /// In zh, this message translates to:
  /// **'读取失败：{detail}'**
  String libraryErrorRead(String detail);

  /// No description provided for @libraryErrorWrite.
  ///
  /// In zh, this message translates to:
  /// **'同步失败：{detail}'**
  String libraryErrorWrite(String detail);

  /// No description provided for @libraryErrorBadResponse.
  ///
  /// In zh, this message translates to:
  /// **'Spotify 返回的数据格式异常：{detail}'**
  String libraryErrorBadResponse(String detail);

  /// No description provided for @libraryErrorPartial.
  ///
  /// In zh, this message translates to:
  /// **'歌单已建好，但写入曲目失败：{detail}'**
  String libraryErrorPartial(String detail);

  /// No description provided for @libraryErrorSaveToLibrary.
  ///
  /// In zh, this message translates to:
  /// **'加入音乐库失败：{detail}'**
  String libraryErrorSaveToLibrary(String detail);

  /// No description provided for @libraryErrorCreatePlaylist.
  ///
  /// In zh, this message translates to:
  /// **'新建歌单失败：{detail}'**
  String libraryErrorCreatePlaylist(String detail);

  /// No description provided for @libraryErrorAddNewToLibrary.
  ///
  /// In zh, this message translates to:
  /// **'歌单已建好，但加入音乐库失败：{detail}'**
  String libraryErrorAddNewToLibrary(String detail);

  /// No description provided for @backupFailed.
  ///
  /// In zh, this message translates to:
  /// **'备份帐号失败：{detail}'**
  String backupFailed(String detail);

  /// No description provided for @backupAccountFailed.
  ///
  /// In zh, this message translates to:
  /// **'帐号「{title}」备份失败：{detail}'**
  String backupAccountFailed(String title, String detail);

  /// No description provided for @creditsFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法加载制作人员信息，请重试'**
  String get creditsFailed;

  /// No description provided for @lyricsShowTranslation.
  ///
  /// In zh, this message translates to:
  /// **'译文'**
  String get lyricsShowTranslation;

  /// No description provided for @lyricsShowPronunciation.
  ///
  /// In zh, this message translates to:
  /// **'发音'**
  String get lyricsShowPronunciation;

  /// 歌词辅助按钮（译文 / 发音 / 歌词来源菜单）的提示
  ///
  /// In zh, this message translates to:
  /// **'歌词选项'**
  String get lyricsOptions;

  /// 歌词菜单里切换本曲歌词来源的入口与列表标题
  ///
  /// In zh, this message translates to:
  /// **'歌词来源'**
  String get lyricsSource;

  /// 歌词来源：不指定，按设置里的优先级自动选
  ///
  /// In zh, this message translates to:
  /// **'自动'**
  String get lyricsSourceAuto;

  /// 「自动」选项的说明
  ///
  /// In zh, this message translates to:
  /// **'按设置中的来源优先级'**
  String get lyricsSourceAutoSubtitle;

  /// 该来源的歌词带逐字时间轴
  ///
  /// In zh, this message translates to:
  /// **'逐字'**
  String get lyricsSourceSyllable;

  /// 该来源的歌词只有逐行时间轴
  ///
  /// In zh, this message translates to:
  /// **'逐行'**
  String get lyricsSourceLine;

  /// 该来源只有纯文本歌词
  ///
  /// In zh, this message translates to:
  /// **'不随播放滚动'**
  String get lyricsSourceUnsynced;

  /// 该来源找不到这首歌的歌词
  ///
  /// In zh, this message translates to:
  /// **'没有这首歌的歌词'**
  String get lyricsSourceNone;

  /// 试查该来源时网络出错
  ///
  /// In zh, this message translates to:
  /// **'查找失败'**
  String get lyricsSourceFailed;

  /// 当前显示的歌词来自该来源
  ///
  /// In zh, this message translates to:
  /// **'正在使用'**
  String get lyricsSourceInUse;

  /// No description provided for @lyricsRichFeatureTitle.
  ///
  /// In zh, this message translates to:
  /// **'Apple Music 逐句 / 逐字歌词'**
  String get lyricsRichFeatureTitle;

  /// No description provided for @lyricsRichFeatureSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'按需开启逐句推进扫光、弹簧上浮、对唱排布、伴唱与多源富歌词；关闭时使用经典歌词'**
  String get lyricsRichFeatureSubtitle;

  /// No description provided for @lyricsKaraokeTitle.
  ///
  /// In zh, this message translates to:
  /// **'逐字卡拉 OK 与富动效'**
  String get lyricsKaraokeTitle;

  /// No description provided for @lyricsKaraokeSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'开启逐字羽化扫光、弹簧上浮、对唱左右声部与伴唱展开动效；关闭后按逐行模式显示'**
  String get lyricsKaraokeSubtitle;

  /// 逐字歌词的粒子效果
  ///
  /// In zh, this message translates to:
  /// **'逐字粒子'**
  String get lyricsParticlesTitle;

  /// 逐字歌词的粒子效果
  ///
  /// In zh, this message translates to:
  /// **'唱到的位置由粒子聚成字，只对逐字歌词生效'**
  String get lyricsParticlesSubtitle;

  /// 逐字歌词的粒子效果
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get lyricsParticlesOff;

  /// 逐字歌词的粒子效果
  ///
  /// In zh, this message translates to:
  /// **'粒子种类'**
  String get lyricsParticlesKind;

  /// 逐字歌词的粒子效果
  ///
  /// In zh, this message translates to:
  /// **'光点'**
  String get lyricsParticlesSpecks;

  /// 逐字歌词的粒子效果
  ///
  /// In zh, this message translates to:
  /// **'雪花'**
  String get lyricsParticlesSnow;

  /// 逐字歌词的粒子效果
  ///
  /// In zh, this message translates to:
  /// **'星光'**
  String get lyricsParticlesStars;

  /// 逐字歌词的粒子效果
  ///
  /// In zh, this message translates to:
  /// **'花瓣'**
  String get lyricsParticlesPetals;

  /// 逐字歌词的粒子效果
  ///
  /// In zh, this message translates to:
  /// **'气泡'**
  String get lyricsParticlesBubbles;

  /// 逐字歌词的粒子效果
  ///
  /// In zh, this message translates to:
  /// **'火花'**
  String get lyricsParticlesEmbers;

  /// 逐字歌词的粒子效果
  ///
  /// In zh, this message translates to:
  /// **'唱到哪里'**
  String get lyricsParticlesSample;

  /// No description provided for @lyricsPreferRichTitle.
  ///
  /// In zh, this message translates to:
  /// **'优先获取逐字富歌词'**
  String get lyricsPreferRichTitle;

  /// No description provided for @lyricsPreferRichSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'当首个来源仅返回普通逐行歌词时，自动继续向 AMLL、QQ 音乐、网易云与 LRCLIB 查询逐字歌词并平滑升级'**
  String get lyricsPreferRichSubtitle;

  /// No description provided for @lyricsAutoPronunciationTitle.
  ///
  /// In zh, this message translates to:
  /// **'自动显示发音与罗马音'**
  String get lyricsAutoPronunciationTitle;

  /// No description provided for @lyricsAutoPronunciationSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'当歌词包含罗马音、拼音等发音轨时默认显示，并在缺少发音时尝试从 QQ 音乐或网易云补齐'**
  String get lyricsAutoPronunciationSubtitle;

  /// No description provided for @lyricsAmllMirrorTitle.
  ///
  /// In zh, this message translates to:
  /// **'AMLL TTML 镜像地址'**
  String get lyricsAmllMirrorTitle;

  /// No description provided for @lyricsAmllMirrorHint.
  ///
  /// In zh, this message translates to:
  /// **'默认：第三方镜像 amll-ttml-db.stevexmh.net，失败时改用 GitHub'**
  String get lyricsAmllMirrorHint;

  /// No description provided for @lyricsAmllMirrorSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'留空时曲目 ID 发往第三方镜像 amll-ttml-db.stevexmh.net（AMLL 作者在仓库说明中提供，国内更易访问），失败时改用 GitHub 原始仓库；也可填写其他镜像前缀或带 trackId 占位符的模板地址'**
  String get lyricsAmllMirrorSubtitle;

  /// No description provided for @lyricsAmllMirrorInvalid.
  ///
  /// In zh, this message translates to:
  /// **'请输入有效的 http:// 或 https:// 地址，留空可恢复默认源'**
  String get lyricsAmllMirrorInvalid;

  /// No description provided for @lyricsAmllMirrorReset.
  ///
  /// In zh, this message translates to:
  /// **'恢复默认'**
  String get lyricsAmllMirrorReset;

  /// No description provided for @settingsLyricsCacheTtl.
  ///
  /// In zh, this message translates to:
  /// **'歌词智能缓存期限'**
  String get settingsLyricsCacheTtl;

  /// No description provided for @settingsLyricsCacheTtlSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'默认缓存每首歌的歌词，超过设定时间未播放将自动删除'**
  String get settingsLyricsCacheTtlSubtitle;

  /// No description provided for @settingsLyricsCacheTtlSubtitleWithCount.
  ///
  /// In zh, this message translates to:
  /// **'默认缓存每首歌的歌词，超时未播放自动删除 · 已缓存 {count} 首'**
  String settingsLyricsCacheTtlSubtitleWithCount(int count);

  /// No description provided for @settingsLyricsCacheTtlDays.
  ///
  /// In zh, this message translates to:
  /// **'{days} 天'**
  String settingsLyricsCacheTtlDays(int days);

  /// No description provided for @settingsLyricsCacheTtlNever.
  ///
  /// In zh, this message translates to:
  /// **'永不'**
  String get settingsLyricsCacheTtlNever;

  /// No description provided for @settingsClearLyricsCacheCount.
  ///
  /// In zh, this message translates to:
  /// **'已缓存 {count} 首歌词，清除后将重新获取'**
  String settingsClearLyricsCacheCount(int count);

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'跳过'**
  String get onboardingSkip;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'下一步'**
  String get onboardingNext;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'上一步'**
  String get onboardingBack;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'开始使用'**
  String get onboardingStart;

  /// 入门引导的步骤读屏标签
  ///
  /// In zh, this message translates to:
  /// **'第 {current} 步，共 {total} 步'**
  String onboardingStepLabel(int current, int total);

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'选个顺眼的外观'**
  String get onboardingAppearanceTitle;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'主题、材质和强调色随时能在设置里换。柔光玻璃是仿 HyperOS 的磨砂玻璃效果，还在测试中。'**
  String get onboardingAppearanceBody;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'Spotify 畅联功能'**
  String get onboardingConnectTitle;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'打开后，同一帐号的手机、电脑和音箱都能看到 Flutify，可以互相接力播放、遥控。'**
  String get onboardingConnectBody;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'本机状态'**
  String get onboardingConnectStatus;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'已出现在其他设备的设备列表里'**
  String get onboardingConnectOnline;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'正在加入设备列表，稍等一下'**
  String get onboardingConnectPending;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'暂时连不上 Spotify，联网后会自动重试'**
  String get onboardingConnectOffline;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'登录后，本机就会出现在其他设备的设备列表里'**
  String get onboardingConnectSignedOut;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'已关闭，其他设备看不到本机'**
  String get onboardingConnectOff;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'播放'**
  String get onboardingPlaybackTitle;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'每次打开用什么循环方式，列表放完要不要接着放相似的歌，都在这里定。'**
  String get onboardingPlaybackBody;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'歌词'**
  String get onboardingLyricsTitle;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'Apple Music 富歌词带逐字扫光和对唱排布，默认关着，想要可以在这里打开。歌词的对齐、字号和来源顺序也能先挑好。'**
  String get onboardingLyricsBody;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'这台设备上的功能'**
  String get onboardingDeviceTitle;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'下面这些只在这台设备上有，用不到就直接下一步。'**
  String get onboardingDeviceBody;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'都设好了'**
  String get onboardingDoneTitle;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'这些随时都能在设置里改。想再走一遍引导，可以在设置的「启动」里点「入门引导」。'**
  String get onboardingDoneBody;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'入门引导'**
  String get settingsOnboarding;

  /// 入门引导 / 设置页入口文案
  ///
  /// In zh, this message translates to:
  /// **'重新走一遍首次使用时的设置引导'**
  String get settingsOnboardingSubtitle;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'超级歌词'**
  String get superScreenTitle;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'整块屏幕只放歌词。电脑上直接全屏，手机上横过来看。'**
  String get superScreenIntro;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'打开超级歌词'**
  String get superScreenOpen;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'退出超级歌词'**
  String get superScreenExit;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'这里收起，其他屏幕继续显示'**
  String get superScreenKeepOthers;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'调节'**
  String get superScreenAdjust;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'把手机横过来'**
  String get superScreenRotate;

  /// 超级歌词，电视遥控器
  ///
  /// In zh, this message translates to:
  /// **'连按两下返回键退出'**
  String get superScreenHelpExitRemote;

  /// 超级歌词，电视遥控器
  ///
  /// In zh, this message translates to:
  /// **'确定键暂停'**
  String get superScreenHelpPauseRemote;

  /// 超级歌词，电视遥控器
  ///
  /// In zh, this message translates to:
  /// **'左右键切歌'**
  String get superScreenHelpSkipRemote;

  /// 超级歌词，电视遥控器
  ///
  /// In zh, this message translates to:
  /// **'上下键打开调整'**
  String get superScreenHelpAdjustRemote;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'长按，或连按两下返回键退出'**
  String get superScreenHelpExit;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'长按退出'**
  String get superScreenHelpExitRear;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'按 Esc、单击右键或长按退出'**
  String get superScreenHelpExitDesktop;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'双击暂停'**
  String get superScreenHelpPause;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'双击或 {keys} 暂停'**
  String superScreenHelpPauseKeys(String keys);

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'左划下一首，右划上一首'**
  String get superScreenHelpSkip;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'左划下一首，右划上一首，也可以按 {keys}'**
  String superScreenHelpSkipKeys(String keys);

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'单击一下，角落会再次显示这些提示'**
  String get superScreenHelpAgain;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'再按一次返回键退出'**
  String get superScreenBackAgain;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'进入'**
  String get superScreenEnter;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'下次不再显示'**
  String get superScreenGuideSkip;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'唱到才出现'**
  String get superScreenReveal;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'还没唱到的词先不显示，下一句也一起隐藏。只对逐字歌词生效'**
  String get superScreenRevealSubtitle;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'进入前显示操作说明'**
  String get superScreenShowGuide;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'在 Flutify 里放歌，歌词会显示在这里'**
  String get superScreenOpenApp;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'极简'**
  String get superScreenMinimal;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'只显示当前这一句，下面的内容全部隐藏'**
  String get superScreenMinimalSubtitle;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'上一句'**
  String get superScreenShowPrevious;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'下一句'**
  String get superScreenShowNext;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'译文'**
  String get superScreenShowTranslation;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'需要在歌词设置里打开「社区歌词翻译」'**
  String get superScreenShowTranslationSubtitle;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'封面'**
  String get superScreenShowCover;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'歌名和歌手'**
  String get superScreenShowTitle;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'进度条'**
  String get superScreenShowProgress;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'时钟'**
  String get superScreenShowClock;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'字号'**
  String get superScreenFontScale;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'字重'**
  String get superScreenWeight;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'常规'**
  String get superScreenWeightRegular;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'粗体'**
  String get superScreenWeightBold;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'对齐'**
  String get superScreenAlign;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'左'**
  String get superScreenAlignLeft;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'居中'**
  String get superScreenAlignCenter;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'右'**
  String get superScreenAlignRight;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'文字颜色'**
  String get superScreenTextColor;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'白色'**
  String get superScreenTextColorWhite;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'封面色'**
  String get superScreenTextColorCover;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'主题色'**
  String get superScreenTextColorAccent;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'背景'**
  String get superScreenBackground;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'流动封面'**
  String get superScreenBackgroundFlow;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'封面色'**
  String get superScreenBackgroundColor;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'纯黑'**
  String get superScreenBackgroundBlack;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'背景压暗'**
  String get superScreenDim;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'边距'**
  String get superScreenMargin;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'换句动画'**
  String get superScreenAnimation;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'滑动'**
  String get superScreenAnimationSlide;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'缩放'**
  String get superScreenAnimationScale;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'淡入'**
  String get superScreenAnimationFade;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'无'**
  String get superScreenAnimationNone;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'歌词提前'**
  String get superScreenLead;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'正数提前，负数延后'**
  String get superScreenLeadSubtitle;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'其他屏幕'**
  String get superScreenDisplays;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'打开后歌词会同时显示在那块屏幕上'**
  String get superScreenDisplaysSubtitle;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'没有检测到其他屏幕'**
  String get superScreenNoDisplays;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'屏幕 {number}'**
  String superScreenDisplayNumber(int number);

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'手机背屏'**
  String get superScreenDisplayRear;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'系统没有允许在这块屏幕上显示'**
  String get superScreenDisplayRefused;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'背屏左侧留空'**
  String get superScreenRearInset;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'避开摄像头'**
  String get superScreenRearInsetSubtitle;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'背屏要在锁屏前打开。系统把背屏切回时钟后，回到 Flutify 会自动重新显示。'**
  String get superScreenRearNote;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'恢复默认'**
  String get superScreenReset;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'关闭超级歌词'**
  String get superScreenStop;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'超级歌词正在「{name}」上显示'**
  String superScreenOnDisplay(String name);

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'在新屏幕上启动超级歌词？'**
  String get superScreenNewDisplayTitle;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'刚接上「{name}」。歌词会铺满那块屏幕，现在这块屏幕照常用。'**
  String superScreenNewDisplayBody(String name);

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'启动'**
  String get superScreenNewDisplayStart;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'以后不再询问'**
  String get superScreenNewDisplayNever;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'接上新屏幕时询问'**
  String get superScreenAskNewDisplay;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'问要不要在那块屏幕上启动超级歌词'**
  String get superScreenAskNewDisplaySubtitle;

  /// 超级歌词
  ///
  /// In zh, this message translates to:
  /// **'歌词只在打开的屏幕上显示，现在这块屏幕照常用，下次也直接在那边打开。退出时在那边按 Esc、单击右键或长按，或在这边再点一次电视图标。关掉开关就改回在这里全屏。'**
  String get superScreenDisplaysDesktop;

  /// 鸿蒙独占功能的设置分组名
  ///
  /// In zh, this message translates to:
  /// **'鸿蒙独占'**
  String get settingsOhosSection;

  /// 鸿蒙独占功能分组下的说明
  ///
  /// In zh, this message translates to:
  /// **'只显示这台设备支持的功能。'**
  String get settingsOhosFooter;

  /// 鸿蒙：按握手机的手摆放按钮
  ///
  /// In zh, this message translates to:
  /// **'智感握姿'**
  String get ohosHoldingHand;

  /// 鸿蒙：按握手机的手摆放按钮
  ///
  /// In zh, this message translates to:
  /// **'左手拿手机时，播放按钮移到左边'**
  String get ohosHoldingHandSubtitle;

  /// 鸿蒙：系统自带的悬浮歌词
  ///
  /// In zh, this message translates to:
  /// **'系统桌面歌词'**
  String get ohosDesktopLyrics;

  /// 鸿蒙：系统自带的悬浮歌词
  ///
  /// In zh, this message translates to:
  /// **'歌词悬浮在其他应用上面。关掉悬浮窗后，重新打开这个开关就会再出现'**
  String get ohosDesktopLyricsSubtitle;

  /// 鸿蒙：系统播控中心里的歌词
  ///
  /// In zh, this message translates to:
  /// **'播控中心歌词'**
  String get ohosControlCenterLyrics;

  /// 鸿蒙：系统播控中心里的歌词
  ///
  /// In zh, this message translates to:
  /// **'在系统的播控中心里看歌词'**
  String get ohosControlCenterLyricsSubtitle;

  /// 鸿蒙：手机立在桌上时打开超级歌词
  ///
  /// In zh, this message translates to:
  /// **'立起来看歌词'**
  String get ohosStandLyrics;

  /// 鸿蒙：手机立在桌上时打开超级歌词
  ///
  /// In zh, this message translates to:
  /// **'播放时把手机立在桌上，自动打开超级歌词，拿起来就关闭'**
  String get ohosStandLyricsSubtitle;

  /// 鸿蒙：应用接续
  ///
  /// In zh, this message translates to:
  /// **'换设备接着听'**
  String get ohosContinuation;

  /// 鸿蒙：应用接续
  ///
  /// In zh, this message translates to:
  /// **'在同一华为帐号的平板、电脑或手机上，从当前位置接着放'**
  String get ohosContinuationSubtitle;

  /// 鸿蒙：从另一台设备接过来的歌
  ///
  /// In zh, this message translates to:
  /// **'接着播放「{track}」'**
  String ohosContinued(String track);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ja', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+script codes are specified.
  switch (locale.languageCode) {
    case 'zh':
      {
        switch (locale.scriptCode) {
          case 'Hant':
            return AppLocalizationsZhHant();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ja':
      return AppLocalizationsJa();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
