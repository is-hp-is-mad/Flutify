// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String playbackRetryWaiting(int attempt, int total, int seconds) {
    return '接続できません。$seconds 秒後に再試行 $attempt/$total';
  }

  @override
  String playbackRetryRunning(int attempt, int total) {
    return '再接続中… 再試行 $attempt/$total';
  }

  @override
  String playbackRetryThrottled(int attempt, int total, int seconds) {
    return 'Spotify がリクエストを制限しています。$seconds 秒後に再試行 $attempt/$total';
  }

  @override
  String get appTitle => 'Flutify';

  @override
  String get shellBack => '戻る';

  @override
  String get shellForward => '進む';

  @override
  String get shellHome => 'ホーム';

  @override
  String get shellSearchShortcut => 'Ctrl K';

  @override
  String get shellAccountMenu => 'アカウント';

  @override
  String get shellCollapseLibrary => 'マイライブラリを折りたたむ';

  @override
  String get shellExpandLibrary => 'マイライブラリを展開';

  @override
  String get shellPlaybackStatus => '再生状況';

  @override
  String get shellHidePanel => '非表示';

  @override
  String get shellAboutArtist => 'アーティストについて';

  @override
  String shellMonthlyFollowers(String count) {
    return 'フォロワー $count 人';
  }

  @override
  String get shellSignInTitle => 'ログインしてマイライブラリを表示';

  @override
  String get shellSignInMessage => '保存したプレイリスト、アルバム、アーティストがここに表示されます。';

  @override
  String get shellSignIn => 'ログイン';

  @override
  String get windowMinimize => '最小化';

  @override
  String get windowMaximize => '最大化';

  @override
  String get windowRestore => '元のサイズに戻す';

  @override
  String get windowClose => '閉じる';

  @override
  String get menuPlayback => '再生';

  @override
  String get menuNavigate => '移動';

  @override
  String get menuEdit => '編集';

  @override
  String get menuUndo => '元に戻す';

  @override
  String get menuRedo => 'やり直す';

  @override
  String get menuCut => '切り取り';

  @override
  String get menuCopy => 'コピー';

  @override
  String get menuPaste => '貼り付け';

  @override
  String get menuSelectAll => 'すべて選択';

  @override
  String get menuWindow => 'ウインドウ';

  @override
  String get menuSettings => '設定…';

  @override
  String get commonCancel => 'キャンセル';

  @override
  String get commonCreate => '作成';

  @override
  String get commonDone => '完了';

  @override
  String get commonClose => '閉じる';

  @override
  String get commonClear => 'クリア';

  @override
  String get commonRemove => '削除';

  @override
  String get commonRetry => '再試行';

  @override
  String get commonLoadMore => 'さらに表示';

  @override
  String get commonMoreOptions => 'その他のオプション';

  @override
  String get commonShowAll => 'すべて表示';

  @override
  String get commonSeeMore => 'もっと見る';

  @override
  String get commonShowLess => '折りたたむ';

  @override
  String get commonSettings => '設定';

  @override
  String get commonShare => 'シェア';

  @override
  String subtitleJoin(String first, String second) {
    return '$first • $second';
  }

  @override
  String get navHome => 'ホーム';

  @override
  String get navSearch => '検索';

  @override
  String get navLibrary => 'マイライブラリ';

  @override
  String get typeTrack => '曲';

  @override
  String get typeArtist => 'アーティスト';

  @override
  String get typePlaylist => 'プレイリスト';

  @override
  String get typePodcast => 'ポッドキャスト';

  @override
  String podcastEpisodeCount(int count) {
    return '$count エピソード';
  }

  @override
  String get podcastPlayed => '再生済み';

  @override
  String podcastResumeFrom(String position) {
    return '$position まで再生';
  }

  @override
  String get podcastEmpty => 'エピソードはまだありません';

  @override
  String get podcastLoadFailed => '番組を読み込めませんでした。接続を確認して再試行してください';

  @override
  String get typeAlbum => 'アルバム';

  @override
  String get typeSingle => 'シングル';

  @override
  String get typeCompilation => 'コンピレーション';

  @override
  String get filterAll => 'すべて';

  @override
  String get filterMusic => '音楽';

  @override
  String get filterPodcasts => 'ポッドキャスト';

  @override
  String get filterSongs => '曲';

  @override
  String get filterArtists => 'アーティスト';

  @override
  String get filterPlaylists => 'プレイリスト';

  @override
  String get filterAlbums => 'アルバム';

  @override
  String songCount(int count) {
    return '$count 曲';
  }

  @override
  String songCountLoaded(int count) {
    return '$count 曲読み込み済み';
  }

  @override
  String followerCount(String count) {
    return 'フォロワー $count 人';
  }

  @override
  String durationHoursMinutes(int hours, int minutes) {
    return '$hours 時間 $minutes 分';
  }

  @override
  String durationMinutesSeconds(int minutes, int seconds) {
    return '$minutes 分 $seconds 秒';
  }

  @override
  String countAndDuration(String count, String duration) {
    return '$count、$duration';
  }

  @override
  String get greetingMorning => 'おはよう';

  @override
  String get greetingAfternoon => 'こんにちは';

  @override
  String get greetingEvening => 'こんばんは';

  @override
  String get likedSongs => 'お気に入りの曲';

  @override
  String get likedSongsDescription => 'お気に入りの曲をまとめて楽しもう。';

  @override
  String get playlistPlayingCachedCopy => 'プレイリストを更新できなかったため、保存済みの内容で再生します。';

  @override
  String get likeAdd => 'お気に入りの曲に追加';

  @override
  String get likeRemove => 'お気に入りの曲から削除';

  @override
  String get libraryAdd => 'マイライブラリに保存';

  @override
  String get libraryRemove => 'マイライブラリから削除';

  @override
  String get homeLoadFailedTitle => 'おすすめを読み込めませんでした';

  @override
  String get homeLoadFailedMessage => 'しばらくしてからもう一度お試しください。';

  @override
  String get homeUpdateRequired => 'おすすめの取得方法が変更されました。Flutify を更新してください。';

  @override
  String get desktopGrantFallback =>
      'Desktop の認証が無効になったため、Web API に切り替えました。再生設定で再認証できます。';

  @override
  String get desktopPlaybackActive => 'Desktop API は有効です';

  @override
  String get desktopPlaybackDisabled => 'Desktop API での再生はオフです';

  @override
  String get desktopPlaybackSignedOut => 'Spotify にログインしてください';

  @override
  String get desktopPlaybackFallback => '認証が無効になったため、Web API を使用中です';

  @override
  String get desktopPlaybackWeb => 'Desktop の認証が完了するまで Web API を使用します';

  @override
  String get desktopPlaybackNeedsGrant => 'QR コードをスキャンして再生を許可してください';

  @override
  String get desktopPlaybackAuthorizing => 'Desktop API を認証中…';

  @override
  String get desktopPlaybackReauthorizing => 'Desktop API を再認証中…';

  @override
  String get desktopPlaybackRefreshing => 'Desktop API のトークンを更新中…';

  @override
  String get authSessionExpiredTitle => 'ログインの有効期限が切れました';

  @override
  String get authSessionExpiredMessage => 'ログインが無効になりました。Spotify に再ログインしてください。';

  @override
  String get authSignInAgain => '再ログイン';

  @override
  String get homeEmptyTitle => 'まだコンテンツがありません';

  @override
  String get homeEmptyMessage => '別のフィルターを試すか、しばらくしてから確認してください。';

  @override
  String get homeClearFilter => 'フィルターを解除';

  @override
  String get homePodcastUnsupported => 'ポッドキャストにはまだ対応していません';

  @override
  String get homeTypePodcast => 'ポッドキャスト';

  @override
  String get homeTypeEpisode => 'エピソード';

  @override
  String get searchHint => '何を聴きたいですか？';

  @override
  String get searchRecent => '最近の検索';

  @override
  String get searchClearAll => 'すべて削除';

  @override
  String get searchBrowseAll => 'すべてのジャンル';

  @override
  String get watchFeedDiscoverTitle => '新しい音楽を発見';

  @override
  String get watchFeedBadge => 'ディスカバリー';

  @override
  String get watchFeedPaused => '一時停止中。タップで再開';

  @override
  String get watchFeedMute => 'ミュート';

  @override
  String get watchFeedUnmute => 'ミュート解除';

  @override
  String watchFeedMonthlyListeners(String count) {
    return '月間リスナー $count 人';
  }

  @override
  String watchFeedEntityTooltip(String name) {
    return 'ショート動画で「$name」を探索';
  }

  @override
  String get searchCategoriesFailedTitle => 'カテゴリーを読み込めませんでした';

  @override
  String get searchCategoriesFailedMessage => '接続を確認して再試行してください。';

  @override
  String get searchFailedTitle => '検索結果を読み込めませんでした';

  @override
  String get searchFailedMessage => '接続を確認して再試行してください。読み込み済みの結果は保持されます。';

  @override
  String searchNoResultsTitle(String query) {
    return '「$query」の検索結果はありません';
  }

  @override
  String get searchNoResultsMessage => '入力内容を確認するか、別のキーワードで検索してください。';

  @override
  String get searchFilterEmptyTitle => 'このカテゴリーには何もありません';

  @override
  String get searchFilterEmptyMessage => '別のフィルターを試してください。';

  @override
  String searchCategoryMix(String name) {
    return '$name ミックス';
  }

  @override
  String searchCategoryMixDescription(String name) {
    return '$name のおすすめを集めたミックス。';
  }

  @override
  String get librarySearchHint => 'マイライブラリを検索';

  @override
  String get libraryCloseSearch => '検索を閉じる';

  @override
  String get libraryCreatePlaylist => 'プレイリストを作成';

  @override
  String get libraryClearFilter => 'フィルターを解除';

  @override
  String get librarySortRecent => '最近追加した順';

  @override
  String get librarySortAlphabetical => '名前順';

  @override
  String get libraryListView => 'リスト表示';

  @override
  String get libraryGridView => 'グリッド表示';

  @override
  String get downloadedSongs => 'ダウンロード済みの曲';

  @override
  String get downloadsEmpty =>
      '曲のメニューから「Download song & lyrics」を選ぶと、保存した曲がここに表示されます。';

  @override
  String get downloadsOnlyNote =>
      'Flutify でダウンロードした曲だけが対象です。ほかの音声ファイルは追加も再生もできません。';

  @override
  String get downloadsOnlyShort => 'Flutify でのダウンロードのみ';

  @override
  String get downloadSearch => '曲やアーティストを検索';

  @override
  String get songDownloading => 'ダウンロード中';

  @override
  String get songDownloaded => 'ダウンロード済み';

  @override
  String get downloadOrderFailed => '曲順を保存できませんでした。もう一度お試しください。';

  @override
  String get downloadRemove => 'ダウンロードを削除';

  @override
  String get downloadRemoveMessage =>
      '次の音声ファイルを端末から削除します。歌詞ファイルとライブラリのお気に入りは残ります。';

  @override
  String get downloadRemoveFailed => '削除できませんでした。ファイルが使用中か確認してください。';

  @override
  String get libraryEmptyTitle => 'まだコンテンツがありません';

  @override
  String get libraryEmptyMessage => '保存したプレイリスト、アーティスト、アルバムがここに表示されます。';

  @override
  String libraryNewPlaylistName(int number) {
    return 'マイプレイリスト #$number';
  }

  @override
  String get playlistDelete => 'プレイリストを削除';

  @override
  String get playlistLikedEmpty => 'お気に入りの曲がここに表示されます。\nハートアイコンを押して曲を保存しましょう。';

  @override
  String get playlistOwnEmpty =>
      'プレイリストに曲を追加しましょう。\n曲のメニューから「プレイリストに追加」を選んでください。';

  @override
  String get playlistEmpty => 'このプレイリストには曲がありません。';

  @override
  String get albumNoTracks => 'このアルバムには再生できる曲がありません。';

  @override
  String albumMoreBy(String name) {
    return '$name の他の作品';
  }

  @override
  String get artistPopular => '人気の曲';

  @override
  String get artistNoPopular => '人気の曲はまだありません。';

  @override
  String get artistNoAlbums => '表示できるアルバムはまだありません。';

  @override
  String get artistNoSongs => '表示できる曲はまだありません。';

  @override
  String get artistDiscography => 'ディスコグラフィ';

  @override
  String get artistFollow => 'フォローする';

  @override
  String get artistFollowing => 'フォロー中';

  @override
  String get artistLatestRelease => '最新リリース';

  @override
  String get artistAlbums => 'アルバム';

  @override
  String get artistSingles => 'シングル & EP';

  @override
  String get artistRelated => 'ファンの間で人気';

  @override
  String get artistAbout => '詳細情報';

  @override
  String get artistGoToRadio => 'アーティストラジオに移動';

  @override
  String artistFeaturing(String name) {
    return 'ここでも聴ける $name';
  }

  @override
  String get artistDiscoveredOn => 'ここで聴ける';

  @override
  String get artistRadioUnavailable => 'このアーティストのアーティストラジオはありません';

  @override
  String get artistRadioFailed => 'アーティストラジオを開始できませんでした。しばらくしてからもう一度お試しください。';

  @override
  String artistMonthlyListeners(String count) {
    return '月間リスナー $count 人';
  }

  @override
  String get playingFromPlaylist => 'プレイリストから再生中';

  @override
  String get playingFromAlbum => 'アルバムから再生中';

  @override
  String get playingFromArtist => 'アーティストから再生中';

  @override
  String get playingFromSearch => '検索結果から再生中';

  @override
  String get playingFromLibrary => 'マイライブラリから再生中';

  @override
  String get playingSong => '曲を再生中';

  @override
  String get playingFromPodcast => 'ポッドキャストから再生中';

  @override
  String get playingFromRadio => 'ラジオから再生中';

  @override
  String get playingFromQueue => 'キューから再生中';

  @override
  String get playingFromFeed => 'ディスカバリーから再生中';

  @override
  String get playingAutoplay => 'あなたへのおすすめ';

  @override
  String get nowPlaying => '再生中';

  @override
  String get openNowPlaying => '再生画面を開く';

  @override
  String get playerNothingPlayingTitle => '再生していません';

  @override
  String get playerNothingPlayingMessage => '曲、アルバム、プレイリストを選んで再生しましょう。';

  @override
  String get playerIdleHint => '再生していません。聴きたい曲を選んでください';

  @override
  String get playerThisDevice => 'このデバイスで再生中';

  @override
  String get playerShuffleOn => 'シャッフルを有効にする';

  @override
  String get playerShuffleOff => 'シャッフルを無効にする';

  @override
  String get playerRepeatOn => 'リピートを有効にする';

  @override
  String get playerRepeatOneOn => '1曲リピートを有効';

  @override
  String get playerRepeatOff => 'リピートを無効にする';

  @override
  String get playerNext => '次へ';

  @override
  String get playerPrevious => '前へ';

  @override
  String get playerMute => 'ミュート';

  @override
  String get playerUnmute => 'ミュート解除';

  @override
  String get playerLyricsFullscreen => '歌詞を全画面表示';

  @override
  String get playerSwipeHint => 'アートワークをスワイプして曲を切り替え';

  @override
  String get playbackErrorSignIn => '音楽を再生するにはログインしてください';

  @override
  String get playbackErrorWebSignIn => '曲全体を再生するには Web ログインが必要です';

  @override
  String get webLoginAction => 'Web ログイン';

  @override
  String get webLoginSuccess => 'Web ログインが完了しました。曲全体を再生できます';

  @override
  String playbackErrorUnavailable(String track) {
    return '「$track」は現在再生できません';
  }

  @override
  String playbackErrorSkipped(String track) {
    return '「$track」は現在再生できないためスキップしました';
  }

  @override
  String playbackErrorNetwork(String track) {
    return '「$track」を読み込めませんでした。接続を確認してください';
  }

  @override
  String playbackErrorThrottled(String track) {
    return 'Spotify がリクエストを制限しているため「$track」を再生できませんでした。数分後にもう一度お試しください';
  }

  @override
  String playbackErrorLicenseRefused(String track) {
    return 'Spotify が「$track」の再生を許可しませんでした。別のネットワークを使うか、ログインし直してください';
  }

  @override
  String playbackErrorWebViewOutdated(String version) {
    return 'WebView2 が古い（$version）ため、曲を再生できない可能性があります。更新してから Flutify を再起動してください';
  }

  @override
  String get playbackErrorWebViewUpdate => 'WebView2 を更新';

  @override
  String get playbackErrorRegionBlocked =>
      'ネットワークの出口が中国本土のため、Spotify を再生できません。海外ノードに切り替えて再試行してください';

  @override
  String get regionCheckSectionTitle => 'ネットワーク地域の確認';

  @override
  String get regionCheckSectionSubtitle =>
      'ログインと再生の前にネットワークの出口を確認し、中国本土なら一覧を停止します';

  @override
  String get regionCheckEnabled => '地域の確認を有効にする';

  @override
  String get regionCheckEnabledHint => 'オフにすると確認は一切行われず、ログインも再生も停止しません';

  @override
  String get regionCheckOnNetworkChange => 'ネットワーク変更時に再確認';

  @override
  String get regionCheckOnNetworkChangeHint =>
      'Wi-Fi やプロキシの切り替え後に再検出します。オフの場合は起動時の結果を使い続けます';

  @override
  String get regionCheckSkipThisRun => '次回起動まで確認しない';

  @override
  String get regionCheckSkipThisRunHint => '今回の起動中だけ有効で、次回起動時に確認を再開します';

  @override
  String get playbackErrorRegionSkipAction => '今回はスキップ';

  @override
  String playbackErrorWidevine(String track) {
    return '「$track」を復号できません。このデバイスでは Widevine DRM を利用できません';
  }

  @override
  String playbackErrorFairPlay(String track) {
    return '「$track」を復号できません：このデバイスで FairPlay セッションを作成できませんでした';
  }

  @override
  String playbackErrorAutoPaused(int count) {
    return '$count 曲連続で再生できなかったため、一時停止しました';
  }

  @override
  String get detailSignInRequired => 'ログインしてコンテンツを表示';

  @override
  String get detailLoadFailed => '読み込めませんでした。接続を確認して再試行してください。';

  @override
  String get queueTitle => '次に再生';

  @override
  String get queueNextInQueue => '次に再生される曲';

  @override
  String get queueClear => '[次に再生]をクリア';

  @override
  String get queueNextUp => '次に再生';

  @override
  String queueNextFrom(String name) {
    return '「$name」から次に再生';
  }

  @override
  String get queueEmpty => '次に再生する曲はありません';

  @override
  String get lyricsTitle => '歌詞';

  @override
  String get lyricsNotPlaying => '再生していません';

  @override
  String get lyricsNothingPlayingMessage => '曲を再生すると、ここに歌詞が表示されます。';

  @override
  String get lyricsUnavailableTitle => '歌詞がありません';

  @override
  String get lyricsUnavailableMessage => 'この曲の歌詞はまだありません。\n音楽をお楽しみください！';

  @override
  String get lyricsUnsynced => 'この歌詞はまだ曲と同期されていません。';

  @override
  String get lyricsFromLrclib => '歌詞の提供：LRCLIB';

  @override
  String get lyricsFromQqMusic => '歌詞の提供：QQ Music';

  @override
  String get lyricsFromNetease => '歌詞の提供：NetEase Music';

  @override
  String get lyricsFromAmllTtml => '歌詞の提供：AMLL TTML';

  @override
  String get lyricsFromSpotify => '歌詞の提供：Spotify';

  @override
  String get lyricsImmersive => '歌詞に集中';

  @override
  String get lyricsExpand => '歌詞を展開';

  @override
  String get lyricsCollapse => '歌詞を折りたたむ';

  @override
  String get lyricsExitImmersive => '歌詞表示を終了 (Esc)';

  @override
  String get lyricsFillScreen => '画面全体に表示 (F11)';

  @override
  String get lyricsFillWindow => 'ウィンドウ内に表示 (F11)';

  @override
  String get lyricsPinControls => 'コントロールを固定（自動で隠さない）';

  @override
  String get lyricsUnpinControls => 'コントロールの固定を解除';

  @override
  String get deviceConnectTitle => 'デバイスに接続';

  @override
  String get deviceConnectShort => 'Connect';

  @override
  String get deviceConnectDescription =>
      'Spotify Connect で PC、スマートフォン、スマートスピーカーに再生を切り替えられます。';

  @override
  String get deviceCurrent => '現在の再生デバイス';

  @override
  String get deviceSpotifyConnect => 'Spotify Connect';

  @override
  String get connectThisDevice => 'このデバイス';

  @override
  String get connectTakeOver => 'このデバイスで再生を続ける';

  @override
  String connectPlayingOn(String device) {
    return '$device で再生中';
  }

  @override
  String get connectOtherDevices => '別のデバイスを選択';

  @override
  String get connectNoDevices => '他のデバイスが見つかりません';

  @override
  String get connectNoDevicesHint =>
      '同じアカウントでログインしたスマートフォン、パソコン、スピーカーで Spotify を開いてください';

  @override
  String get connectUnavailable =>
      '他のデバイスの Spotify を操作するには、デスクトップ方式でログインしてください';

  @override
  String get connectConnecting => 'Spotify Connect に接続中…';

  @override
  String get connectOffline => '接続が切れました。再接続中…';

  @override
  String get connectSameNetwork => '同じネットワーク';

  @override
  String get connectCommandFailed =>
      '操作できませんでした。無料アカウントでは、このリモート操作を利用できない場合があります';

  @override
  String connectVolumeUnsupported(String device) {
    return '$device はリモートでの音量調整に対応していません';
  }

  @override
  String get connectVolume => 'デバイスの音量';

  @override
  String get trackAddToPlaylist => 'プレイリストに追加';

  @override
  String get trackAddToQueue => '[次に再生] に追加';

  @override
  String get trackGoToAlbum => 'アルバムに移動';

  @override
  String get trackGoToRadio => 'ソングラジオに移動';

  @override
  String get trackViewCredits => '楽曲クレジットを表示';

  @override
  String get creditsTitle => 'クレジット';

  @override
  String get creditsSources => '出典';

  @override
  String get creditsEmpty => 'この曲のクレジットはありません';

  @override
  String get radioUnavailable => 'この曲のソングラジオはありません';

  @override
  String trackGoToArtist(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'アーティストに移動',
    );
    return '$_temp0';
  }

  @override
  String get trackNewPlaylist => '新規プレイリスト';

  @override
  String get trackQuickAdd => '追加';

  @override
  String get trackQuickLike => 'いいね！';

  @override
  String get trackQuickLiked => 'お気に入り済み';

  @override
  String get toastLikeAdded => 'お気に入りの曲に追加しました';

  @override
  String get toastLikeRemoved => 'お気に入りの曲から削除しました';

  @override
  String get toastAddedToQueue => '[次に再生] に追加しました';

  @override
  String get shareCopyLink => 'リンクをコピー';

  @override
  String get shareCopyUri => 'URI をコピー';

  @override
  String get shareOpenWeb => 'ブラウザーで開く';

  @override
  String get shareCopied => 'コピーしました';

  @override
  String get shareEmbedTitle => '埋め込み';

  @override
  String get shareEmbedSubtitle => 'ページの HTML に貼り付けて Spotify プレーヤーを表示';

  @override
  String get shareEmbedStandard => '標準';

  @override
  String get shareEmbedCompact => '縮小版';

  @override
  String get shareEmbedDark => 'ダーク';

  @override
  String get shareEmbedCopy => 'コードをコピー';

  @override
  String get shareEmbedUnavailable =>
      'システムの WebView を利用できません。下の埋め込みコードはコピーできます。';

  @override
  String get shareEmbedFailed => 'Spotify の埋め込みを読み込めませんでした。接続を確認して再試行してください。';

  @override
  String toastAddedTo(String name) {
    return '$name に追加しました';
  }

  @override
  String toastAddToPlaylistFailed(String name) {
    return '$name に追加できませんでした。しばらくしてからもう一度お試しください。';
  }

  @override
  String toastAlreadyIn(String name) {
    return '$name に追加済みです';
  }

  @override
  String get createPlaylistTitle => 'プレイリストに名前を付ける';

  @override
  String get createPlaylistHint => 'プレイリスト名';

  @override
  String get createPlaylistDefaultName => 'マイプレイリスト';

  @override
  String get settingsAppearanceSection => '外観';

  @override
  String get settingsThemeMode => 'テーマ';

  @override
  String get settingsThemeSystem => 'システム';

  @override
  String get settingsThemeLight => 'ライト';

  @override
  String get settingsThemeDark => 'ダーク';

  @override
  String get settingsPureBlack => 'ピュアブラック';

  @override
  String get settingsPureBlackSubtitle => 'ダークモードで背景を完全な黒にして、OLED 画面の消費電力を抑えます';

  @override
  String get settingsAccentSection => 'アクセントカラー';

  @override
  String get settingsAccentCustom => 'カスタムカラー';

  @override
  String get settingsDynamicAccent => 'アルバムアートに合わせる';

  @override
  String get settingsDynamicAccentSubtitle => '再生中のアートワークに合わせてアクセントカラーを変更します';

  @override
  String get settingsGlassSection => 'マテリアル';

  @override
  String get settingsGlassPreview => 'ガラス効果のプレビュー';

  @override
  String get settingsGlassBlur => 'ぼかし';

  @override
  String get settingsGlassOpacity => '不透明度';

  @override
  String get settingsGlassMaterial => 'マテリアル';

  @override
  String get settingsGlassMaterialLiquid => 'MD3E';

  @override
  String get settingsGlassMaterialNative => 'ネイティブのLiquid Glass';

  @override
  String get settingsNativeGlassNote =>
      'iOS 26以降ではLiquid Glass、それ以前ではシステムのぼかしを使用します。省電力モードでは無効になります。';

  @override
  String get settingsImmersiveGlassNote =>
      '下部バー、メニュー、確認ダイアログ、通知はHarmonyOSの没入型ライト素材で表示します。そのほかの画面には上で選んだ素材を使用します。';

  @override
  String get settingsImmersiveGlassPowerSaving =>
      '省電力モードがオンのため、没入型ライトは停止しています。下部バー、メニュー、確認ダイアログ、通知にも上で選んだ素材を使用します。';

  @override
  String get settingsImmersiveGlassUnsupported =>
      'このデバイスには没入型ライト素材がありません（HarmonyOS 7.0以降が必要）。下部バー、メニュー、確認ダイアログ、通知にも上で選んだ素材を使用します。';

  @override
  String get settingsGlassMaterialHyper => 'ソフトライトガラス（Beta）';

  @override
  String get settingsHyperGlassPreview => 'ソフトライトガラス';

  @override
  String get settingsHyperBlurPreview => 'ぼかし';

  @override
  String get settingsHyperGlassNote =>
      'ソフトライトガラス（ベータ）：メニュー、ダイアログ、ボトムシート、通知、ボトムバー、プレーヤーに HyperOS の質感を使います。シェーダーは起動後にバックグラウンドでコンパイルします。';

  @override
  String get settingsTextShapeSection => '文字と形';

  @override
  String get settingsUiScale => '表示サイズ';

  @override
  String get settingsUiScaleAuto => '表示サイズを自動で調整';

  @override
  String get settingsUiScaleAutoSubtitle =>
      '画面の大きさとシステムの拡大率に合わせます。上のスライダーを動かすと手動になります。';

  @override
  String get settingsFontScale => '文字サイズ';

  @override
  String get settingsFontPreview => '夜空でいちばん明るい星';

  @override
  String get settingsCornerStyle => '角の形';

  @override
  String get settingsCornerRounded => '丸める';

  @override
  String get settingsCornerStandard => '標準';

  @override
  String get settingsCornerSquare => '四角';

  @override
  String get settingsPlaybackSection => '再生';

  @override
  String get settingsAutoplay => '自動再生';

  @override
  String get settingsAutoplaySubtitle => 'リストの再生が終わったら似た曲を自動で再生します';

  @override
  String get settingsGestureSection => 'スワイプ操作';

  @override
  String get settingsCategoryAccount => 'アカウントと接続';

  @override
  String get settingsCategoryPlayback => '再生と歌詞';

  @override
  String get settingsCategoryAppearance => '外観と言語';

  @override
  String get settingsCategoryStorage => 'ストレージとバックアップ';

  @override
  String get settingsCategoryStartup => '起動とショートカット';

  @override
  String get settingsCategoryAbout => 'アプリ情報';

  @override
  String get settingsSmartPrevious => 'スマート前の曲';

  @override
  String get settingsSmartPreviousSubtitle =>
      '再生開始から 3.5 秒以内は前の曲へ、それ以降は今の曲を最初から再生します';

  @override
  String get settingsSwipePlayNext => '右スワイプで次に再生';

  @override
  String get settingsSwipePlayNextSubtitle => 'プレイリストやアルバムで曲を右にスワイプすると次に再生します';

  @override
  String get settingsSwipeLibrary => '左スワイプでライブラリに追加';

  @override
  String get settingsSwipeLibrarySubtitle =>
      'プレイリストやアルバムで曲を左にスワイプすると Spotify のお気に入りの曲に追加・削除します';

  @override
  String get settingsLyricsKeepAwake => '歌詞画面で画面をオンのままにする';

  @override
  String get settingsLyricsKeepAwakeSubtitle =>
      '歌詞を開いている間は画面が自動で消えません。OLED 画面で同じ表示が長く続くと焼き付きが起きることがあります';

  @override
  String get settingsLyricsKeepAwakeWarningTitle => '歌詞画面で画面をオンのままにしますか？';

  @override
  String get settingsLyricsKeepAwakeWarningMessage =>
      '歌詞を開いている間は画面が点灯したままになり、自動で消えません。電池の消費も増えます。\n\nOLED / AMOLED 画面で同じ表示（歌詞の背景やボタンなど）が長く続くと、残像が残る「焼き付き」が起きることがあります。使わないときは歌詞を閉じるか画面をロックしてください。';

  @override
  String get settingsLyricsKeepAwakeEnable => 'オンにする';

  @override
  String get settingsLyricsRhythm => '歌詞の背景をビートに合わせて動かす';

  @override
  String get settingsLyricsRhythmSubtitle =>
      '再生中は曲のビートごとに、歌詞の背景の違う場所がジャケットの色で光り、渦を巻きます。一時停止中はこれまでどおり自由に流れます';

  @override
  String get toastPlayNext => '次に再生';

  @override
  String get settingsPauseAfterFailures => '再生に失敗し続けたら一時停止';

  @override
  String settingsPauseAfterFailuresSubtitle(int count) {
    return '$count 曲連続で再生できなかったら、自動スキップを停止します';
  }

  @override
  String get settingsMotionSection => 'アニメーション';

  @override
  String get settingsCollapseMiniPlayer => 'スクロール時にミニプレーヤーを縮小';

  @override
  String get settingsCollapseMiniPlayerSubtitle =>
      'ページを上にスワイプすると下部バーが縮小します。先頭に戻るか、左のボタンをタップすると元に戻ります。';

  @override
  String get settingsReduceMotion => '動きを減らす';

  @override
  String get settingsReduceMotionSubtitle => '動く背景、画面切り替え、ホバー時のアニメーションを無効にします';

  @override
  String get settingsIncreaseContrast => 'コントラストを上げる';

  @override
  String get settingsIncreaseContrastSubtitle =>
      '前景と背景の色のコントラストを高めます。オンにするとアルバムページは通常の背景色になります。';

  @override
  String get settingsPowerSaving => '省電力モード';

  @override
  String get settingsPowerSavingSubtitle =>
      'ガラスをすりガラス風の塗りに切り替え、歌詞画面の背景を静止します。歌詞のスクロールと演出はそのまま';

  @override
  String get settingsFrameRate => 'フレームレート上限';

  @override
  String get settingsFrameRateSubtitle =>
      '下げると GPU 使用率が大きく減ります。アニメーションの速さは変わりません';

  @override
  String get settingsFrameRateFollow => '画面に合わせる';

  @override
  String get settingsFrameRateCustom => 'カスタム';

  @override
  String settingsFrameRateValue(int fps) {
    return '$fps fps';
  }

  @override
  String get settingsResetAppearance => '外観をリセット';

  @override
  String get settingsCustomColorTitle => 'カスタムアクセントカラー';

  @override
  String get settingsHue => '色相';

  @override
  String get settingsSaturation => '彩度';

  @override
  String get settingsBrightness => '明るさ';

  @override
  String get settingsLanguageSection => '言語';

  @override
  String get settingsLanguage => 'アプリの言語';

  @override
  String get settingsLanguageSubtitle => 'ホームの見出しなど、Spotify から取得するテキストも変更します';

  @override
  String get settingsLanguageSystem => 'システム';

  @override
  String get settingsLanguageZh => '简体中文';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsStorageSection => 'ストレージ';

  @override
  String get settingsAudioCache => '音声キャッシュ';

  @override
  String settingsAudioCacheUsage(String used, String limit) {
    return '$limit 中 $used 使用中';
  }

  @override
  String get settingsAudioCacheCalculating => '計算中…';

  @override
  String get settingsAudioCacheLimit => 'キャッシュの上限';

  @override
  String get settingsAudioCacheLimitSubtitle => '最後の再生から最も時間が経った曲から削除します';

  @override
  String get settingsClearAudioCache => '音声キャッシュを削除';

  @override
  String get settingsClearAudioCacheTitle => '音声キャッシュを削除しますか？';

  @override
  String get settingsClearAudioCacheMessage =>
      '再生キャッシュを削除し、次回の再生時に再取得します。再生中の曲と「ダウンロード済みの曲」のファイルは残ります。';

  @override
  String settingsAudioCacheCleared(String size) {
    return '$size を解放しました';
  }

  @override
  String get settingsLyricsSection => '歌詞';

  @override
  String get settingsLyricsFocusPosition => '現在の歌詞行の位置';

  @override
  String get settingsLyricsFocusPositionSubtitle =>
      '表示領域内で現在の歌詞行の位置を調整します。値を大きくすると下に移動します。';

  @override
  String get lyricsTranslationFromNetease => '訳詞提供：NetEase Music コミュニティ';

  @override
  String get lyricsTranslationFromQqMusic => '訳詞提供：QQ Music';

  @override
  String get lyricsTranslationFromAmllTtml => '訳詞提供：AMLL TTML';

  @override
  String get settingsLyricsSize => '歌詞の文字サイズ';

  @override
  String get settingsLyricsAlign => '配置';

  @override
  String get settingsLyricsAlignLeft => '左揃え';

  @override
  String get settingsLyricsAlignCenter => '中央揃え';

  @override
  String get settingsLyricsImmersiveScreen => '全画面歌詞を画面いっぱいに表示';

  @override
  String get settingsLyricsImmersiveScreenSubtitle =>
      'オフの場合はウィンドウ内に表示します。全画面歌詞で F11 を押すと切り替えられます';

  @override
  String get settingsLyricsFallback => '見つからない歌詞を補完';

  @override
  String get settingsLyricsFallbackSubtitle =>
      'Spotify に同期歌詞がない場合、公開ライブラリ LRCLIB から曲の原語の歌詞を取得します';

  @override
  String get settingsLyricsSourceOrder => '歌詞ソースの優先順位';

  @override
  String get settingsLyricsSourceOrderSubtitle =>
      '右側のハンドルをドラッグして順番を変更します。上にあるほど優先されます。原文も中国語訳詞も、この順に各ソースから検索します。';

  @override
  String get settingsLyricsSourceAmllTtml => 'AMLL TTML';

  @override
  String get settingsLyricsSourceSpotify => 'Spotify';

  @override
  String get settingsLyricsSourceQqMusic => 'QQ Music';

  @override
  String get settingsLyricsSourceNetease => 'NetEase Music';

  @override
  String get settingsLyricsSourceLrclib => 'LRCLIB';

  @override
  String get settingsLyricsSourceRoleAmllTtml => 'ワード同期歌詞・訳詞・発音';

  @override
  String get settingsLyricsSourceRoleSpotify => '原文、内蔵の訳詞';

  @override
  String get settingsLyricsSourceRoleLrclib => '原文と訳詞';

  @override
  String get settingsLyricsSourceRoleCommunity => '単語同期歌詞・中国語訳詞・発音';

  @override
  String get settingsLyricsSourceDisabled => '「見つからない歌詞を補完」でオフ';

  @override
  String get settingsLyricsSourceDrag => 'ドラッグで並べ替え';

  @override
  String get settingsLyricsBilingual => 'コミュニティの歌詞翻訳';

  @override
  String get settingsLyricsBilingualSubtitle =>
      '歌詞の読み込み時に中国語訳を先読みします。QQ Music、NetEase、補完が有効なら最後に LRCLIB の順に検索し、タスクバー歌詞でも使います。オフでも手動・自動検索は利用でき、曲名とアーティスト名が検索先に送信されます。';

  @override
  String get settingsTaskbarLyricsSection => 'タスクバー歌詞';

  @override
  String get settingsTaskbarLyrics => 'タスクバーに歌詞を表示';

  @override
  String get settingsTaskbarLyricsSubtitle =>
      'アイコンが中央揃えの場合は左端、左揃えの場合は通知領域の左に表示します。縦型タスクバーでは停止します。ホバーで再生操作、クリックで Flutify を開き、右クリックで歌詞を再読み込みできます';

  @override
  String get settingsTaskbarLyricsColor => '文字色';

  @override
  String get settingsTaskbarLyricsCustomColor => 'カスタムカラー';

  @override
  String get settingsTaskbarLyricsChangeColor => '変更';

  @override
  String get settingsTaskbarLyricsOpacity => '不透明度';

  @override
  String get settingsTaskbarLyricsFontSize => '文字サイズ';

  @override
  String get settingsTaskbarLyricsOffset => '左右の位置';

  @override
  String get settingsTaskbarLyricsOffsetSubtitle =>
      '歌詞を左右に動かします。アイコンを自動でよけ、場所が足りないと幅が狭くなり、さらに足りないと小さなアイコンになります';

  @override
  String get settingsHomeWidgetsSection => 'ホーム画面ウィジェット';

  @override
  String get settingsHomeWidgetsSubtitle =>
      'HyperOS ではウィジェット一覧の最下部「Android ウィジェット」に Flutify があります。ここで「追加」をタップして直接配置することもでき、長押しでサイズを変更できます';

  @override
  String get homeWidgetNowPlaying => '再生中バー';

  @override
  String get homeWidgetNowPlayingDesc =>
      'アートワーク、曲名と前へ / 再生 / 次へを表示する細長いバー。標準 4×1';

  @override
  String get homeWidgetAlbumCard => 'アルバムカード';

  @override
  String get homeWidgetAlbumCardDesc => '大きなアートワーク。背景はジャケットの色から生成。標準 4×2';

  @override
  String get homeWidgetCover => 'カバー';

  @override
  String get homeWidgetCoverDesc => 'ジャケットを全面に表示し、再生ボタン付き。標準 2×2';

  @override
  String get homeWidgetUpNext => '次に再生';

  @override
  String get homeWidgetUpNextDesc => '再生中の曲と次に再生の一覧。行をタップするとその曲を再生。標準 4×3';

  @override
  String get homeWidgetAdd => '追加';

  @override
  String get settingsHomeCardsSection => 'ホーム画面カード';

  @override
  String get settingsHomeCardsSubtitle =>
      '「追加」をタップするとシステムのカード画面が開き、ホーム画面に配置できます。ホーム画面を長押しして、サービスカードから Flutify を探すこともできます。HarmonyOS 6.0 以降では、カードを長押ししてサイズを変更できます';

  @override
  String get homeCardNowPlayingDesc =>
      'アートワークと再生 / 次への細長いバー。大きくすると曲名と前へも表示。標準 1×2';

  @override
  String get homeCardAlbumCardDesc => '大きなアートワーク。背景はジャケットの色から生成。標準 2×4';

  @override
  String get homeCardUpNextDesc => '再生中の曲と次に再生の一覧。行をタップするとその曲を再生。標準 4×4';

  @override
  String get homeWidgetPinUnsupported =>
      'このランチャーはアプリからのウィジェット追加に対応していません。ホーム画面を長押ししてウィジェット一覧から追加してください';

  @override
  String get settingsCopyLog => '診断ログをコピー';

  @override
  String get settingsCopyLogSubtitle =>
      '問題の報告時に貼り付けてください。実行記録が含まれますが、パスワードは含まれません';

  @override
  String get settingsCopyLogDone => 'ログをクリップボードにコピーしました';

  @override
  String get settingsCopyLogEmpty => 'ログはまだありません';

  @override
  String get settingsExportLog => '診断ログをエクスポート';

  @override
  String get settingsExportLogSubtitle => '実行ログを .log または .txt ファイルとして保存';

  @override
  String get settingsExportLogFormat => '出力形式を選択';

  @override
  String settingsExportLogDone(String path) {
    return 'ログをエクスポートしました: $path';
  }

  @override
  String get settingsExportLogFailed => 'ログのエクスポートに失敗しました';

  @override
  String get taskbarLyricsColorAuto => '自動';

  @override
  String get taskbarLyricsColorWhite => '白';

  @override
  String get taskbarLyricsColorBlack => '黒';

  @override
  String get taskbarLyricsColorAccent => 'アクセント';

  @override
  String get taskbarLyricsColorCustom => 'カスタム';

  @override
  String get taskbarLyricsMenuOpen => 'Flutify を開く';

  @override
  String get taskbarLyricsMenuRefetch => '歌詞を再読み込み';

  @override
  String get taskbarLyricsMenuDisable => 'タスクバー歌詞をオフ';

  @override
  String get taskbarLyricsPreviewLine1 => '曲に合わせてここに歌詞が流れます';

  @override
  String get taskbarLyricsPreviewLine2 => 'ホバーしてスキップや一時停止';

  @override
  String get taskbarLyricsPreviewLine3 => '色と不透明度はすぐに反映されます';

  @override
  String get settingsOff => 'オフ';

  @override
  String get settingsNormalize => '音量を均一にする';

  @override
  String get settingsNormalizeSubtitle => 'Spotify の音量データを使い、大きな音の曲の音量を下げて揃えます';

  @override
  String get settingsVolumeGain => '音量ゲイン';

  @override
  String get settingsVolumeGainSubtitle =>
      'ヘッドホンなどで全体の音が大きすぎるときにオンにすると、出力全体を下げられます';

  @override
  String get settingsVolumeGainAmount => 'ゲインの大きさ';

  @override
  String settingsDecibels(String value) {
    return '$value dB';
  }

  @override
  String get settingsFade => '曲間のフェード';

  @override
  String get settingsFadeSubtitle => '曲の終わりにフェードアウトし、次の曲をフェードインします';

  @override
  String settingsSeconds(int count) {
    return '$count 秒';
  }

  @override
  String get settingsStartupSection => '起動';

  @override
  String get settingsStartPage => '起動時に開くページ';

  @override
  String get settingsStartPageHome => 'ホーム';

  @override
  String get settingsStartPageLibrary => 'ライブラリ';

  @override
  String get settingsStartPageLast => '前回のページ';

  @override
  String get settingsDefaultRepeat => 'デフォルトのリピート';

  @override
  String get settingsDefaultRepeatSubtitle =>
      'プレイリストやアルバムを切り替えたときに適用されるデフォルトのリピート方式';

  @override
  String get settingsRepeatOff => 'リピートなし';

  @override
  String get settingsRepeatList => 'リストをリピート';

  @override
  String get settingsRepeatTrack => '1曲リピート';

  @override
  String get settingsRememberWindow => 'ウィンドウのサイズと位置を記憶';

  @override
  String get settingsRememberWindowSubtitle =>
      '次回起動時に復元します。前回の画面がない場合は中央に表示します';

  @override
  String get settingsSpotifyLinks => 'Spotify リンクを Flutify で開く';

  @override
  String get settingsSpotifyLinksSubtitle =>
      'ブラウザや他のアプリで spotify: リンクを開くと Flutify で再生します';

  @override
  String settingsSpotifyLinksOther(String app) {
    return '現在は $app で開きます';
  }

  @override
  String get settingsSpotifyLinksSystem =>
      'Windows の「既定のアプリ」で spotify: リンクに別のアプリが選ばれています。設定で Flutify を選んでください';

  @override
  String get settingsConnectSection => 'Spotify Connect';

  @override
  String get settingsConnectEnabled => 'Spotify Connect を有効にする';

  @override
  String get settingsConnectEnabledSubtitle => '他のデバイスの再生を表示・操作します';

  @override
  String get settingsConnectDeviceName => 'デバイス名';

  @override
  String get settingsConnectDeviceNameSubtitle =>
      '他のデバイスの一覧に表示する Flutify の名前です。空欄の場合は既定の名前を使います';

  @override
  String get settingsConnectUseDeviceName => 'デバイス名を使う';

  @override
  String get settingsConnectReportOnLaunch => '起動時に再生情報を同期';

  @override
  String get settingsConnectReportOnLaunchSubtitle =>
      '再生前でも、起動すると他のデバイスに現在の曲を表示します（待機中のセッションを引き継ぎます）';

  @override
  String get settingsRemoteLyricsLead => 'リモート歌詞の先行時間';

  @override
  String get settingsRemoteLyricsLeadSubtitle =>
      '他のデバイスで再生中、歌詞が歌より遅れる場合は増やし、先行する場合は減らしてください';

  @override
  String get settingsNetworkSection => 'ネットワーク';

  @override
  String get settingsProxy => 'プロキシ';

  @override
  String get settingsProxySystem => 'システム';

  @override
  String get settingsProxyNone => 'なし';

  @override
  String get settingsProxyManual => '手動';

  @override
  String settingsProxySystemDetected(String endpoint) {
    return 'システムプロキシ：$endpoint';
  }

  @override
  String get settingsProxySystemEmpty => 'システムプロキシは未設定です。直接接続します';

  @override
  String get settingsProxySystemAuto => 'システムは自動プロキシ構成（PAC / 自動検出）を使用しています';

  @override
  String get settingsProxyNoneSubtitle => 'プロキシを使わず、すべてのリクエストを直接接続します';

  @override
  String get settingsProxyManualSubtitle => 'HTTP プロキシのアドレスとポートを入力してください';

  @override
  String get settingsProxyServer => 'プロキシサーバー';

  @override
  String get settingsProxyHostHint => '127.0.0.1';

  @override
  String get settingsProxyPortHint => 'ポート';

  @override
  String get settingsProxyInvalid => '有効なアドレスと 1～65535 のポートを入力してください';

  @override
  String get settingsProxyAuth => 'プロキシ認証（任意）';

  @override
  String get settingsProxyUsernameHint => 'ユーザー名';

  @override
  String get settingsProxyPasswordHint => 'パスワード';

  @override
  String get settingsProxyUsernameInvalid =>
      'ユーザー名にコロン（:）は使用できません。ユーザー名とパスワードの区切り文字として扱われるため、認証に失敗します';

  @override
  String get settingsProxyAuthIncomplete =>
      'HTTPS では片方だけでも使用できます。HTTP プロキシ認証には両方の入力が必要です';

  @override
  String get settingsProxyTest => '接続をテスト';

  @override
  String get settingsProxyTesting => 'Spotify に接続中…';

  @override
  String settingsProxyTestOk(int ms) {
    return '$ms ms で接続しました';
  }

  @override
  String settingsProxyTestFailed(String error) {
    return '接続に失敗しました：$error';
  }

  @override
  String get settingsProxyFootnote =>
      'HTTP プロキシのみ対応しています（Clash や v2rayN の mixed ポートも利用可）。手動プロキシにはユーザー名とパスワードを設定でき、認証付きの自前リレーに便利です。ログインページは常にシステムのプロキシに従います。';

  @override
  String get settingsPrivacySection => 'プライバシー';

  @override
  String get settingsClearSearchHistory => '検索履歴を削除';

  @override
  String settingsSearchHistoryCount(int count) {
    return '検索履歴 $count 件';
  }

  @override
  String get settingsSearchHistoryEmpty => '検索履歴はありません';

  @override
  String get settingsClearLyricsCache => '歌詞キャッシュを削除';

  @override
  String get settingsClearLyricsCacheSubtitle => '歌詞を Spotify から再取得します';

  @override
  String get settingsCleared => '削除しました';

  @override
  String get settingsAboutSection => 'アプリについて';

  @override
  String get settingsVersion => 'バージョン';

  @override
  String get shortcutEditHint =>
      'キーをクリックして変更し、新しい組み合わせを押します。Esc で取り消し、Backspace で解除。';

  @override
  String get shortcutPressKeys => 'キーを押してください…';

  @override
  String get shortcutNone => '未設定';

  @override
  String get shortcutNeedsModifier => 'Ctrl、Alt、Win のいずれかが必要です（F1～F24 を除く）。';

  @override
  String get shortcutUnsupportedKey =>
      'このキーはグローバルショートカットとして登録できません。別のキーをお試しください。';

  @override
  String shortcutConflict(String action) {
    return '「$action」で使用中です。';
  }

  @override
  String get shortcutGlobalSection => 'グローバルショートカット';

  @override
  String get shortcutGlobalHint => 'ウィンドウがバックグラウンドでも再生を操作できます。';

  @override
  String shortcutGlobalFailed(String actions) {
    return '次のグローバルショートカットを登録できません。他のアプリが使用中の可能性があります：$actions';
  }

  @override
  String get shortcutResetAll => '既定に戻す';

  @override
  String get settingsCloseToTray => '閉じるときにトレイへ最小化';

  @override
  String get settingsCloseToTraySubtitle =>
      'ウィンドウを閉じてもシステムトレイで動作を続け、音楽は止まりません。';

  @override
  String get settingsPlatformSection => 'システム連携';

  @override
  String get settingsMediaControls => 'システムのメディア操作';

  @override
  String get settingsMediaControlsSubtitle =>
      'デスクトップのメディアカードに曲を表示し、キーボードのメディアキーやヘッドセットのボタンで操作できます。';

  @override
  String get settingsJumpList => 'タスクバーの右クリックメニュー';

  @override
  String get settingsJumpListSubtitle =>
      'タスクバーの Flutify アイコンを右クリックすると、再生を操作したり、最近再生したプレイリスト・アルバム・アーティストを開いたりできます。';

  @override
  String get settingsIconShortcuts => 'アイコン長押しのショートカット';

  @override
  String get settingsIconShortcutsSubtitle =>
      'ホーム画面の Flutify アイコンを長押しすると、再生の再開、検索、お気に入りの曲や最近再生した項目を開くことができます。';

  @override
  String get settingsAppleWidgets => 'ウィジェットとショートカット';

  @override
  String get settingsAppleWidgetsSubtitle =>
      'ホーム画面の何もない場所を長押しすると Flutify のウィジェットを追加できます（iOS 17 以降）。再生・一時停止・曲送りは「ショートカット」App にあり（iOS 16 以降）、Siri でも使えます。';

  @override
  String get settingsQuickTile => 'クイック設定タイル';

  @override
  String get settingsQuickTileSubtitle =>
      '通知シェードを下ろすと再生中の曲が表示され、タップで再生・一時停止できます。';

  @override
  String get settingsQuickTileManual =>
      '通知シェードで再生中の曲を確認し、タップで再生・一時停止できます。クイック設定の編集画面で Flutify を追加すると使えます。';

  @override
  String get settingsQuickTileAdd => '追加';

  @override
  String get settingsQuickTilePresent => 'Flutify はすでにクイック設定にあります';

  @override
  String get settingsQuickTileFailed => '追加できませんでした。クイック設定の編集画面で追加してください';

  @override
  String get settingsBackPreview => '戻るジェスチャーのプレビュー';

  @override
  String get settingsBackPreviewSubtitle =>
      '画面端からスワイプすると前のページが先に見えます。指を離すと戻り、スワイプし直すとキャンセルします。';

  @override
  String get shortcutResume => '再生を再開';

  @override
  String get settingsDockMenu => 'Dock メニュー';

  @override
  String get settingsDockMenuSubtitle =>
      'Dock の Flutify アイコンを右クリックすると、再生を操作したり、最近再生したプレイリスト・アルバム・アーティストを開いたりできます。';

  @override
  String get settingsMenuBarPlayer => 'メニューバープレーヤー';

  @override
  String get settingsMenuBarPlayerSubtitle =>
      '画面上部のメニューバーにアイコンを置き、クリックするとカバーと再生位置の表示や操作ができます。';

  @override
  String get menuBarPlayerIdle => '再生中の曲はありません';

  @override
  String get iconMenuRecent => '最近再生した項目';

  @override
  String get mediaPlay => '再生';

  @override
  String get mediaPause => '一時停止';

  @override
  String get trayShow => 'Flutify を表示';

  @override
  String get trayQuit => '終了';

  @override
  String get settingsShortcuts => 'キーボードショートカット';

  @override
  String get settingsLicenses => 'オープンソースライセンス';

  @override
  String get shortcutPlayPause => '再生 / 一時停止';

  @override
  String get shortcutNext => '次の曲';

  @override
  String get shortcutPrevious => '前の曲';

  @override
  String get shortcutVolumeUp => '音量を上げる';

  @override
  String get shortcutVolumeDown => '音量を下げる';

  @override
  String get shortcutShuffle => 'シャッフル';

  @override
  String get shortcutRepeat => 'リピートモードを変更';

  @override
  String get shortcutSearch => '検索';

  @override
  String get shortcutBack => '戻る';

  @override
  String get shortcutForward => '進む';

  @override
  String get shortcutImmersive => '歌詞を全画面表示';

  @override
  String get shortcutImmersiveMode => '全画面歌詞：画面 / ウィンドウを切り替え';

  @override
  String get shortcutExitImmersive => '全画面歌詞を終了';

  @override
  String get accountTitle => 'Spotify アカウント';

  @override
  String get accountSignedOutMessage => 'ログインしてマイライブラリを同期';

  @override
  String get accountSignIn => 'ログイン';

  @override
  String get accountSignOut => 'ログアウト';

  @override
  String get accountSignOutTitle => 'ログアウトしますか？';

  @override
  String get accountSignOutMessage =>
      'このデバイスのログイン情報とライブラリのキャッシュを削除します。再ログインが必要です。';

  @override
  String get accountSignOutConfirm => 'ログアウト';

  @override
  String get sleepTimer => 'スリープタイマー';

  @override
  String sleepTimerMinutes(int count) {
    return '$count 分';
  }

  @override
  String get sleepTimerHour => '1 時間';

  @override
  String get sleepTimerEndOfTrack => '曲の終了時';

  @override
  String get sleepTimerOff => 'タイマーをオフにする';

  @override
  String sleepTimerRemaining(String time) {
    return 'スリープタイマー：残り $time';
  }

  @override
  String get sleepTimerEndOfTrackActive => 'スリープタイマー：曲の終わりで一時停止';

  @override
  String toastSleepTimerSet(String label) {
    return 'スリープタイマーを設定しました：$label';
  }

  @override
  String get toastSleepTimerOff => 'スリープタイマーをオフにしました';

  @override
  String shortcutOnHoveredTrack(String action) {
    return 'ホバー中の曲：$action';
  }

  @override
  String get trackColumnTitle => 'タイトル';

  @override
  String get trackColumnArtist => 'アーティスト';

  @override
  String get trackColumnAlbum => 'アルバム';

  @override
  String get trackColumnAddedAt => '追加日';

  @override
  String get trackColumnDuration => '長さ';

  @override
  String get trackSortBy => '並べ替え';

  @override
  String get trackSortCustom => 'カスタム順';

  @override
  String get trackViewAs => '表示形式';

  @override
  String get trackViewList => 'リスト';

  @override
  String get trackViewCompact => '縮小版';

  @override
  String get trackSearchHint => 'プレイリスト内を検索';

  @override
  String get trackSearchClose => '検索を閉じる';

  @override
  String trackSearchNoResults(String query) {
    return '「$query」が見つかりませんでした';
  }

  @override
  String get addedToday => '今日';

  @override
  String addedDaysAgo(int count) {
    return '$count 日前';
  }

  @override
  String addedWeeksAgo(int count) {
    return '$count 週間前';
  }

  @override
  String get settingsGateway => 'Spotify ゲートウェイ';

  @override
  String get settingsGatewayDescription =>
      '自分のサーバー経由で Spotify の API、メディア、Connect に接続します。ブラウザーでのログインは Spotify に直接接続します。保存後の新しい接続から適用されます。';

  @override
  String get settingsGatewayUrl => 'ゲートウェイ URL（パスを含む）';

  @override
  String get settingsGatewayUser => 'ゲートウェイのユーザー名';

  @override
  String get settingsGatewayPassword => 'ゲートウェイのパスワード';

  @override
  String get settingsGatewayInvalid =>
      'パスが 1 階層の有効な HTTPS URL、ユーザー名、パスワードを入力してください。';

  @override
  String get settingsApply => '保存';

  @override
  String get settingsCacheLocation => 'キャッシュの保存先';

  @override
  String get settingsAudioCacheLocation => '音声キャッシュの保存先';

  @override
  String get settingsArtworkCacheLocation => 'アートワークキャッシュの保存先';

  @override
  String get settingsLyricsCacheLocation => '歌詞キャッシュの保存先';

  @override
  String get settingsCacheAppData => 'アプリデータ (AppData)';

  @override
  String get settingsCacheApplication => 'インストール先 / ポータブルアプリのフォルダー';

  @override
  String get settingsCacheCustom => 'カスタムフォルダー';

  @override
  String get settingsClearAllCache => 'すべてのキャッシュを削除';

  @override
  String get settingsClearAllCacheHelp =>
      '音声、アートワーク、歌詞、ブラウザーの一時キャッシュを削除します。ログイン、設定、ライブラリ、再生履歴と、使用中・ダウンロード中の音声は保持します。';

  @override
  String get settingsCacheLocationHelp =>
      '既存のキャッシュを移動し、検証後に元のファイルを削除します。使用中・ダウンロード中の音声は解放後に移動します。カスタム保存先では、選択したフォルダー内に FlutifyCache を作成します。';

  @override
  String settingsCacheMigrated(int files, int deferred, int failed) {
    return '$files ファイルを移動、$deferred 件使用中、$failed 件失敗';
  }

  @override
  String settingsCacheCleared(String size, int deferred, int failed) {
    return '$size を解放、$deferred 件使用中、$failed 件失敗';
  }

  @override
  String get settingsCacheLocationInvalid =>
      '書き込みできないか、パスが無効です。アプリがアクセスできるローカルフォルダーを選んでください。';

  @override
  String get settingsCacheLocationSaved => 'キャッシュの保存先を更新しました';

  @override
  String get settingsCacheLocationHint => 'フォルダーの絶対パス';

  @override
  String get settingsCacheChooseDirectory => 'フォルダーを選択';

  @override
  String get settingsCachePickerFailed =>
      'フォルダー選択を開けませんでした。再試行するか、パスを入力してください。';

  @override
  String get settingsGatewayAutomatic => 'ゲートウェイを自動切り替え';

  @override
  String get settingsGatewayAutomaticHelp =>
      '起動時、ネットワーク変更時、復帰時、および 2 分ごとに Cloudflare で接続元の国・地域を確認します（現在のプロキシ設定を使用）。確認に失敗した場合は現在の経路を維持します。';

  @override
  String get settingsGatewayDirectCountries => '直接接続を許可する国・地域';

  @override
  String get settingsGatewayDirectCountriesHelp =>
      '2 文字の国・地域コードをカンマまたはスペースで区切って指定します（任意）。空欄の場合は CN のみゲートウェイ経由で、それ以外は直接接続します。指定した場合は一覧内のみ直接接続し、それ以外はゲートウェイ経由になります。';

  @override
  String get settingsGatewayCountriesInvalid =>
      'US、JP、HK などの 2 文字の国・地域コードを入力してください。';

  @override
  String get settingsGatewayLookupFailed => '国・地域を確認できませんでした。現在の経路を保持します。';

  @override
  String get settingsGatewayCountryPending => 'ネットワークの国・地域を確認中です。現在の経路を保持します。';

  @override
  String settingsGatewayCountryStatus(String country, String route) {
    return 'ネットワークの国・地域：$country · $route';
  }

  @override
  String get settingsGatewayRouteProxy => 'ゲートウェイ経由';

  @override
  String get settingsGatewayRouteDirect => '直接接続';

  @override
  String get settingsGatewayRecheck => '国・地域を再確認';

  @override
  String get lyricsTranslate => '訳詞を表示';

  @override
  String get lyricsCancelTranslation => '訳詞を非表示';

  @override
  String get lyricsTranslationFailed => '訳詞を検索できませんでした。タップして再試行';

  @override
  String get lyricsTranslating => '訳詞を検索中 · タップしてキャンセル';

  @override
  String get settingsLyricsAutoTranslate => '訳詞を自動表示';

  @override
  String get settingsLyricsAutoTranslateSubtitle =>
      '既存の訳詞を曲名とアーティスト名で検索します。QQ Music、NetEase、補完が有効なら最後に LRCLIB の順です。訳済みの行を失わない、より完全な結果のみ採用し、簡体字・繁体字は表示言語に従います。';

  @override
  String get settingsLyricsExcludeInterface => 'アプリと同じ言語の曲は除外';

  @override
  String get settingsLyricsExcluded => '他に除外する言語';

  @override
  String get settingsLyricsExcludedHint =>
      'カンマ区切り：en、ja、zh-Hans（簡体字）、zh-Hant（繁体字）。zh は両方を除外します。空欄で解除します。';

  @override
  String get settingsLyricsExcludedInvalid =>
      'en、ja、zh-Hans、zh-Hant などの言語コードを入力してください';

  @override
  String get settingsCanvas => 'Spotify Canvas';

  @override
  String get settingsCanvasSubtitle =>
      '再生中に公式のループ動画を表示します。利用できない場合や「動きを減らす」が有効な場合は静止画を表示します。';

  @override
  String get settingsAppleMusicArtist => 'Apple Music のアーティスト動画';

  @override
  String get settingsAppleMusicArtistSubtitle =>
      '利用可能な場合に Apple Music のアーティスト動画を再生し、それ以外は Spotify の元のアーティスト写真を表示します。アーティスト名が Apple に送信されます。';

  @override
  String get settingsLanguageZhHant => '繁體中文';

  @override
  String get lyricsTranslationUnavailable => 'この言語の訳詞はありません';

  @override
  String get settingsLanguageJa => '日本語';

  @override
  String get homeRefresh => 'ホームを更新';

  @override
  String get homeRefreshFailed => '更新できませんでした。接続を確認して再試行してください。';

  @override
  String get loginTitle => 'Spotify にログイン';

  @override
  String get loginSubtitle => 'Spotify の公式ページで一度ログインすると、\n残りの認証は自動的に完了します';

  @override
  String get loginTermsNotice =>
      '公式クライアントとしてのログインは Spotify の利用規約に適合しません。サブアカウントの使用をおすすめします。';

  @override
  String get loginPasswordPrivate => 'Flutify はパスワードにアクセスしません';

  @override
  String loginSignedInAs(String name) {
    return '$name としてログインしました';
  }

  @override
  String get loginChooseSubtitle => 'ログイン方法を 1 つ選んでください。\n変更するときはログアウトして選び直せます';

  @override
  String get loginWebTitle => 'Web API';

  @override
  String get loginWebDescription =>
      'Spotify の Web 版にログインします。このデバイスで曲全体を再生できます。';

  @override
  String get loginWebDescriptionNoDrm =>
      'Spotify の Web 版にログインします。ライブラリや他デバイス操作は使えますが、この OS には Widevine がないため Web モードでは暗号化曲を再生できません。';

  @override
  String get loginDesktopTitle => 'Desktop API';

  @override
  String get loginDesktopDescription =>
      'Web 版へのログインは不要です。マイライブラリ、プレイリスト、再生キュー、他デバイス操作に加え、PlayPlay でこのデバイス上のフル再生にも対応します。';

  @override
  String get loginDesktopBrowser => 'ブラウザ';

  @override
  String get loginDesktopQr => 'QR コード';

  @override
  String get loginDesktopWaitingTitle => 'ブラウザでログインを完了してください';

  @override
  String get loginDesktopWaitingMessage => 'ログインが終わると、自動的に続行します。';

  @override
  String get loginDesktopOpenAgain => 'ブラウザをもう一度開く';

  @override
  String get loginDesktopNotFinished => 'ログインが完了しませんでした。もう一度お試しください';

  @override
  String get tvBackAgain => 'もう一度「戻る」を押すと終了します';

  @override
  String get tvOpen => '開く';

  @override
  String get tvMore => 'その他';

  @override
  String get tvRefresh => '更新';

  @override
  String get tvSaved => 'ライブラリに追加済み';

  @override
  String get tvUnfollow => 'フォロー解除';

  @override
  String get tvShufflePlay => 'シャッフル再生';

  @override
  String get tvRemoveFromPlaylist => 'このプレイリストから削除';

  @override
  String get tvHoldForMore => '曲の上で決定ボタンを長押しすると、ほかの操作ができます';

  @override
  String get tvShareHint => 'スマホのカメラで読み取ると、スマホで開いたり共有したりできます';

  @override
  String get tvDownloadSong => 'この曲をダウンロード';

  @override
  String get tvDownloadLyrics => '歌詞をダウンロード';

  @override
  String get tvMoveFirst => '先頭へ移動';

  @override
  String get tvMoveUp => '上へ移動';

  @override
  String get tvMoveDown => '下へ移動';

  @override
  String get tvPlayWhole => 'フルで再生';

  @override
  String get tvLoginWebHere => 'このテレビでウェブログイン';

  @override
  String get tvLoginDesktopHere => 'このテレビで Desktop ログイン';

  @override
  String get tvLoginNewCode => '新しいコード';

  @override
  String get tvPairStepScan =>
      'スマホのカメラでこのコードを読み取るか、ブラウザで spotify.com/pair を開きます';

  @override
  String get tvPairStepConfirm => 'Spotify にログインし、コードが同じことを確認します';

  @override
  String get tvPairNote => 'スマホに Flutify は不要です。確認するとテレビが自動でログインします。';

  @override
  String get tvLyricsSourceOrderSubtitle =>
      '決定ボタンで順番を変更します。上にあるほど優先されます。原文も中国語訳詞も、この順に各ソースから検索します。';

  @override
  String tvUpdateAvailable(String version) {
    return '$version に更新できます。「設定 → アプリ情報」から';
  }

  @override
  String get tvLowPerformance => '低パフォーマンスモード';

  @override
  String get tvLowPerformanceSubtitle =>
      'アニメーション、動くカバー、単語ごとの歌詞をオフにし、画像を小さくして、リモコン操作への反応を速くします';

  @override
  String get tvLowPerformanceAutoOn => '自動（オン）';

  @override
  String get tvLowPerformanceAutoOff => '自動（オフ）';

  @override
  String get tvLowPerformanceOn => 'オン';

  @override
  String get tvLoginTitle => 'スマホでログイン';

  @override
  String get tvLoginDescription =>
      'コードを読み取ると、スマホの Flutify のログインをテレビで使えます。リモコンでの文字入力は不要です。';

  @override
  String get tvLoginAction => 'コードを読み取る';

  @override
  String get tvLoginDesktopPair => 'スマホとペアリング';

  @override
  String get tvLoginStepScan => 'スマホをテレビと同じ Wi-Fi に接続し、カメラでこのコードを読み取ります';

  @override
  String get tvLoginStepOpen => '開いたページで「Flutify を開く」をタップします';

  @override
  String get tvLoginStepConfirm => 'スマホの数字がここと同じなら「テレビでログイン」をタップします';

  @override
  String get tvLoginNeeds =>
      'スマホに Android 版 Flutify が必要です。Web API でログインしておいてください。';

  @override
  String get tvLoginNoNetwork => 'テレビが家のネットワークに接続されていません。接続してからもう一度お試しください。';

  @override
  String get tvLoginPageTitle => 'テレビの Flutify にログイン';

  @override
  String get tvLoginPageBody => '下のボタンをタップすると、このスマホの Flutify でテレビにログインできます。';

  @override
  String get tvLoginPageOpen => 'Flutify を開く';

  @override
  String get tvLoginPageOtherBrowser => '反応がない場合は、メニューからブラウザでこのページを開いてください。';

  @override
  String get tvLoginConfirmTitle => 'テレビでログインしますか？';

  @override
  String tvLoginConfirmMessage(String code, String address) {
    return 'テレビの数字は $code のはずです。このスマホの Spotify ログインをテレビ（$address）に送り、テレビであなたのアカウントを使えるようにします。';
  }

  @override
  String get tvLoginConfirmAction => 'テレビでログイン';

  @override
  String get tvLoginSent => 'テレビに送りました';

  @override
  String get tvLoginNotSent =>
      'テレビに接続できませんでした。スマホとテレビが同じ Wi-Fi にあり、テレビに QR コードが表示されているか確認してください。';

  @override
  String get tvLoginNeedsWeb =>
      'このスマホは Desktop API でログインしているため、テレビにログインできません。Web API に切り替えてからもう一度読み取ってください。';

  @override
  String get accountModeWeb => 'Web API でログイン中';

  @override
  String get accountModeDesktop => 'Desktop API でログイン中';

  @override
  String get accountModeDesktopPlayback =>
      '再生もライブラリもこのログインを使います。追加の認証は必要ありません。';

  @override
  String get playbackErrorDesktopSession =>
      'Desktop API のログインでは、暗号化された曲をこのデバイスで再生できません。Web ログインなら再生できます';

  @override
  String get loginSwitchToWebMessage =>
      'Web ログインに切り替えるには、先に Desktop API からログアウトします。';

  @override
  String get loginPlaybackReady => 'フル再生の準備ができました';

  @override
  String get loginBack => '戻る';

  @override
  String get loginFailed => 'ログインに失敗しました';

  @override
  String get webLoginTitle => 'フル再生：Web ログイン';

  @override
  String get webLoginCardTitle => 'フル再生（Web ログイン）';

  @override
  String get webLoginReady => '楽曲をフル再生できます';

  @override
  String get webLoginRequired => 'ログインすると楽曲をフル再生できます';

  @override
  String get webLoginConsentHint =>
      '確認画面が表示された場合は「同意する」を押して認証を完了してください。他の手順は自動的に完了しています。';

  @override
  String get webLoginPreparing => '再生用の認証情報を取得しています…';

  @override
  String get webLoginAuthorizing => 'アカウントの認証を完了しています…';

  @override
  String get webLoginFinishing => 'ログインを完了しています…';

  @override
  String get webLoginBackgroundHint => 'ログインが完了しました。残りの手順は自動的に実行されます。';

  @override
  String get webLoginSocialHint =>
      'Google または Apple で登録した場合は、ここでメールアドレスとパスワードでログインしてください。パスワードがない場合は、Spotify 公式サイトの「パスワードを忘れた場合」から設定できます。';

  @override
  String webLoginOldWebViewHint(String version) {
    return 'システムの WebView が古いため（Chrome $version）、Apple などのログインページが動作しない場合があります。先にブラウザで Spotify のパスワードを設定し（Apple でメールを非公開にした場合は Apple が作成したアドレスを使用）、ここでメールアドレスとパスワードでログインしてください。アプリストアで「Android System WebView」を更新してから再試行することもできます。';
  }

  @override
  String get webLoginSignUp => 'Spotify に登録';

  @override
  String get webLoginBrowserFailed => 'Spotify のページを開けません。接続を確認してもう一度お試しください。';

  @override
  String get webLoginSetPassword => 'パスワードを設定';

  @override
  String get manualLoginEntry => '手動ログイン';

  @override
  String get manualLoginTitle => '手動ログイン';

  @override
  String get manualLoginIntro =>
      'ログインページが開かない・止まる場合（車載機の WebView が古いときなど）は、正常にログインできるブラウザで open.spotify.com にログインし、sp_dc という Cookie をここにコピーしてください。パソコンでもスマホのブラウザでも使えます。';

  @override
  String get manualLoginSteps =>
      'パソコンの Chrome / Edge：open.spotify.com にログインしたら F12 を押し、「アプリケーション」（Application）→「Cookie」→ https://open.spotify.com を開いて sp_dc の値をコピーします。Cookie 全体を貼り付けても sp_dc を自動で取り出します。';

  @override
  String get manualLoginWarning =>
      'sp_dc はアカウントのログイン状態そのものです。ここ以外に貼り付けたり、人に送ったりしないでください。そのブラウザでログアウトすると無効になることがあります。';

  @override
  String get manualLoginSpDcLabel => 'sp_dc';

  @override
  String get manualLoginSpDcHint => 'sp_dc の値または Cookie 全体を貼り付け';

  @override
  String get manualLoginUaLabel => 'User-Agent（任意）';

  @override
  String get manualLoginUaHint =>
      'そのブラウザのコンソールで navigator.userAgent を実行して結果をコピー。空欄なら内蔵のものを使います';

  @override
  String get manualLoginSubmit => 'ログイン';

  @override
  String get manualLoginInvalidSpDc => '有効な sp_dc が見つかりません。貼り付けた内容を確認してください';

  @override
  String get manualLoginInvalidUa => 'User-Agent は 1 行の英数字のみです';

  @override
  String get manualLoginRejected =>
      'Spotify がこの sp_dc を受け付けませんでした。期限切れかログアウト済みの可能性があります。ブラウザからもう一度コピーしてください';

  @override
  String manualLoginFailed(String detail) {
    return 'ログインが完了しませんでした：$detail';
  }

  @override
  String get webLoginPopupTitle => 'ログイン';

  @override
  String get loginBrowserFallback =>
      'ブラウザーを開けませんでした。コピーしたログインリンクをブラウザーに貼り付けてください。';

  @override
  String get loginBrowserTitle => 'ブラウザーでログインを完了してください';

  @override
  String get loginBrowserSubtitle => 'ログインしてアクセスを許可すると、自動的に続行します。';

  @override
  String get loginReopen => 'もう一度開く';

  @override
  String get loginLinkCopied => 'ログインリンクをコピーしました';

  @override
  String get loginCopyLink => 'リンクをコピー';

  @override
  String get updatesTitle => 'ソフトウェア更新';

  @override
  String get updatesChannel => '更新チャンネル';

  @override
  String get updatesChannelHint =>
      'ビルド番号が大きいバージョンにのみ更新されます。チャンネルを切り替えてもダウングレードされません。';

  @override
  String get updatesChannelRelease => '正式版（安定）';

  @override
  String get updatesChannelBeta => 'ベータ版';

  @override
  String get updatesChannelSelfTest => 'セルフテスト版（開発者向け）';

  @override
  String get updatesSelfTestWarningTitle => 'セルフテスト版に切り替えますか？';

  @override
  String get updatesSelfTestWarning =>
      'セルフテスト版はコミットごとに自動生成され、検証は一切行われていません。起動しない、データが失われる、設定が壊れるなどの可能性があるため、日常使用はしないでください。バージョンは上げることしかできず、セルフテスト版を入れた後は、より大きいビルド番号の正式版が出るまで正式版に戻れません。';

  @override
  String get updatesSelfTestConfirm => '開発者です。切り替える';

  @override
  String updatesBuild(int build) {
    return 'ビルド $build';
  }

  @override
  String get updatesMode => '更新方法';

  @override
  String get updatesManual => '手動更新';

  @override
  String get updatesAutomatic => '自動ダウンロード';

  @override
  String get updatesDisabled => '更新を確認しない';

  @override
  String get updatesHint =>
      '新しいバージョンを自動確認します。自動モードはバックグラウンドでダウンロードし、再生を中断せず、確認後にインストールします。';

  @override
  String get updatesCheck => '更新を確認';

  @override
  String get updatesChecking => '更新を確認中…';

  @override
  String get updatesCurrent => '現在のバージョン';

  @override
  String get updatesUpToDate => '最新バージョンです';

  @override
  String get updatesAvailable => '新しいバージョン';

  @override
  String get updatesNotes => '更新内容';

  @override
  String get updatesNoNotes => '更新内容は公開されていません。';

  @override
  String get updatesDownload => '更新をダウンロード';

  @override
  String get updatesDownloading => 'ダウンロード・検証中…';

  @override
  String get updatesReady => '更新の準備ができました';

  @override
  String get updatesReadyHint =>
      'ダウンロードと検証が完了しました。インストール時にアプリを終了します。設定から後で続行することもできます。';

  @override
  String get updatesAndroidHint =>
      'APK のダウンロードと検証が完了しました。確認するとシステムのインストーラーを開きます。';

  @override
  String get updatesInstall => '再起動してインストール';

  @override
  String get updatesInstallApk => 'APK をインストール';

  @override
  String get updatesInstalling => 'インストールの準備中…';

  @override
  String get updatesSkip => 'このバージョンをスキップ';

  @override
  String get updatesLater => '後で';

  @override
  String get updatesPage => '手動更新・リリースページ';

  @override
  String get updatesFailed => '更新に失敗しました。再試行するかリリースページを開いてください。';

  @override
  String get updatesPermission =>
      'Flutify に不明なアプリのインストールを許可し、戻って「APK をインストール」をもう一度押してください。';

  @override
  String get updatesUnsupported =>
      'このプラットフォームではアプリ内インストールに対応していません。リリースページから手動で更新してください。';

  @override
  String get updatesDetails => '更新を表示';

  @override
  String get webLoginRegionChecking => 'ネットワークの地域を確認しています…';

  @override
  String get webLoginRegionCheckingHint =>
      'ログインページを読み込む前にネットワークの出口を確認し、利用できない地域でのログイン失敗を避けます。';

  @override
  String get webLoginRegionBlockedTitle => 'ネットワークの出口が中国本土です';

  @override
  String get webLoginRegionBlockedBody =>
      'Spotify は中国本土では利用できないため、ログインに失敗または制限される可能性が高いです。プロキシをオンにして海外ノードに切り替え、もう一度確認してください。';

  @override
  String get webLoginRegionRecheck => 'もう一度確認';

  @override
  String get webLoginRegionForceSkip => '確認せず続行';

  @override
  String get webLoginRegionSkipThisRun => '次回起動まで確認しない';

  @override
  String get settingsAnimDebugSection => 'アニメーションのデバッグ（一時）';

  @override
  String get settingsAnimDebugFooter =>
      '今回の起動中のみ有効で、再起動すると元に戻ります。コマ落ちの原因特定に使います。1 つずつオフにして、どれで滑らかになるか確認してください。';

  @override
  String get settingsAnimDebugResetAll => 'すべて元に戻す';

  @override
  String get settingsAnimDebugAllMotion => 'すべてのトランジションをオフ';

  @override
  String get settingsAnimDebugAllMotionSubtitle =>
      'システムの「アニメーションを削除」と同じで、画面遷移と流れる背景が止まります';

  @override
  String get settingsAnimDebugLyricsLine => '歌詞行のフォーカスアニメをオフ';

  @override
  String get settingsAnimDebugLyricsLineSubtitle =>
      '拡大・ぼかし・透明度の変化を補間せず即時に切り替えます';

  @override
  String get settingsAnimDebugLyricsScroll => '歌詞の行切り替えスクロールをオフ';

  @override
  String get settingsAnimDebugLyricsScrollSubtitle =>
      '行が変わるとリストが直接位置に移り、移動アニメーションがなくなります';

  @override
  String get settingsAnimDebugLyricsMask => '歌詞の端フェードマスクをオフ';

  @override
  String get settingsAnimDebugLyricsMaskSubtitle =>
      '歌詞エリア上下端のフェードに使う全面オフスクリーンマスクを外します';

  @override
  String get settingsAnimDebugGlass => 'ガラスの背景ぼかしをオフ';

  @override
  String get settingsAnimDebugGlassSubtitle => 'ガラスのカードやボタンが毎フレーム背面をぼかさなくなります';

  @override
  String get settingsAnimDebugBackground => '流れる背景をオフ';

  @override
  String get settingsAnimDebugBackgroundSubtitle => '歌詞の背景が静止画のままになります';

  @override
  String get settingsExternalLyricsSection => '車載・ステータスバー歌詞';

  @override
  String get settingsEqualizer => 'イコライザー';

  @override
  String get settingsEqualizerSubtitle =>
      '周波数帯ごとの音量を調整します。このデバイスで再生する音だけに効きます。';

  @override
  String get settingsEqualizerPreset => 'プリセット';

  @override
  String get settingsEqualizerReset => 'すべて 0 に戻す';

  @override
  String equalizerBand(int frequency) {
    return '$frequency ヘルツ';
  }

  @override
  String get equalizerFlat => 'フラット';

  @override
  String get equalizerBassBoost => '低音を強調';

  @override
  String get equalizerBassReducer => '低音を抑える';

  @override
  String get equalizerTrebleBoost => '高音を強調';

  @override
  String get equalizerTrebleReducer => '高音を抑える';

  @override
  String get equalizerVocal => 'ボーカル';

  @override
  String get equalizerPop => 'ポップ';

  @override
  String get equalizerRock => 'ロック';

  @override
  String get equalizerHipHop => 'ヒップホップ';

  @override
  String get equalizerElectronic => 'エレクトロニック';

  @override
  String get equalizerJazz => 'ジャズ';

  @override
  String get equalizerClassical => 'クラシック';

  @override
  String get equalizerAcoustic => 'アコースティック';

  @override
  String get equalizerCustom => 'カスタム';

  @override
  String get settingsBluetoothLyrics => 'Bluetooth 歌詞';

  @override
  String get settingsBluetoothLyricsSubtitle =>
      'Bluetooth オーディオ機器の接続中は、タイトルに現在の歌詞行、アーティストとアルバムに「曲名 - アーティスト」を表示し、車載ディスプレイで歌詞を 1 行ずつ表示できます';

  @override
  String get bluetoothLyricsOff => 'オフ';

  @override
  String get bluetoothLyricsCar => '車載機器';

  @override
  String get bluetoothLyricsAll => 'すべての機器';

  @override
  String get settingsBluetoothLyricsTranslation => '訳文を含める';

  @override
  String get settingsBluetoothLyricsTranslationSubtitle =>
      '訳文がある場合、タイトルを「原文 / 訳文」で表示します';

  @override
  String get settingsBluetoothPermission => 'Bluetooth 機器の識別を許可';

  @override
  String get settingsBluetoothPermissionSubtitle => '車載機器の識別には「付近のデバイス」権限が必要です';

  @override
  String get settingsBluetoothPermissionGrant => '許可';

  @override
  String get settingsBluetoothDevices => '接続中の Bluetooth 機器';

  @override
  String get settingsBluetoothDevicesEmpty => '接続中の Bluetooth オーディオ機器はありません';

  @override
  String get bluetoothDeviceUnnamed => '名前のない機器';

  @override
  String get bluetoothDeviceCar => '車載機器として認識済み。歌詞を自動表示します';

  @override
  String get bluetoothDeviceAll => 'すべての機器モードで歌詞を自動表示します';

  @override
  String get bluetoothDeviceManual => 'この機器でも歌詞を表示';

  @override
  String get settingsFlymeLyrics => 'Flyme ステータスバー歌詞';

  @override
  String get settingsFlymeLyricsSubtitle =>
      '再生中、Meizu Flyme のステータスバーに現在の歌詞行を表示します';

  @override
  String get settingsLiveLyrics => 'ライブ歌詞通知';

  @override
  String get settingsLiveLyricsSubtitle =>
      '再生中、歌っている歌詞をステータスバーとロック画面に表示します。通知が 1 件増えます。';

  @override
  String get settingsLiveLyricsBlocked => 'まだ許可されていません';

  @override
  String get settingsLiveLyricsBlockedSubtitle =>
      'システム設定で Flutify の通知とライブ通知を許可してください。';

  @override
  String get settingsLockScreenLyricsSection => 'ロック画面の歌詞';

  @override
  String get settingsIslandLyrics => 'ロック画面とダイナミックアイランドの歌詞';

  @override
  String get settingsIslandLyricsSubtitle =>
      '歌っている歌詞をロック画面とダイナミックアイランドに表示します。App を開いた状態で再生を始めてください。バックグラウンドが長く続き、iOS が更新を受け付けなくなると、曲名だけを表示します。';

  @override
  String get settingsIslandLyricsBlockedSubtitle =>
      '「設定」で Flutify のライブアクティビティを許可してください。';

  @override
  String get settingsIslandLyricsTransparent => 'ロック画面のカードを透明にする';

  @override
  String get settingsIslandLyricsTransparentSubtitle =>
      '壁紙が透けて見えます。壁紙が明るい、または模様が細かいと、文字が読みにくくなることがあります。';

  @override
  String get settingsIslandLyricsProgress => 'ロック画面のカードの進行バー';

  @override
  String get settingsIslandLyricsProgressSubtitle =>
      'オフにすると、広げたダイナミックアイランドにも表示しません';

  @override
  String get liveLyricsChannel => 'ライブ歌詞';

  @override
  String get audioOutputTitle => 'このデバイスの音声出力';

  @override
  String get audioOutputSystemDefault => 'システムの既定';

  @override
  String get audioOutputSelected => '出力中';

  @override
  String get audioOutputSystemSwitcher => '出力デバイスを選択';

  @override
  String get audioOutputSystemSwitcherSubtitle =>
      'システムの出力パネルを開く：スピーカー、Bluetooth、有線イヤホン';

  @override
  String get audioOutputSystemUnavailable => 'このシステムには出力切り替えパネルがありません';

  @override
  String get audioOutputWebViewNote => 'ブラウザエンジンで再生中のため切り替えできません。システムの既定を使用します';

  @override
  String playbackEngineCurrent(String engine) {
    return '再生エンジン：$engine';
  }

  @override
  String get playbackEngineLocal => 'ローカルプレーヤー';

  @override
  String get playbackEngineWebView => 'WebView（ブラウザエンジン）';

  @override
  String get playbackEngineAndroid => 'Android ネイティブ';

  @override
  String get backupTitle => 'プレイリストのバックアップ';

  @override
  String get backupFooter => '各アカウントのお気に入りの曲とプレイリストを確認し、選んだ分をこのアカウントに取り込めます。';

  @override
  String get backupUnsyncedTitle => 'ローカルのプレイリストを Spotify に同期';

  @override
  String backupUnsyncedSubtitle(int count) {
    return '$count 件のプレイリストはこのデバイスにのみ保存されており、アカウントのライブラリには未登録です';
  }

  @override
  String get backupEnable => 'プレイリストのバックアップを有効にする';

  @override
  String get backupEnableSubtitle =>
      'このデバイスのアカウントを自動でバックアップし、別の WebView 経由で他のアカウントもバックアップできます';

  @override
  String get backupAutoCurrent => 'このアカウントを自動バックアップ';

  @override
  String get backupAutoCurrentSubtitle => 'お気に入りの変更を、定期バックアップを待たずにすぐ保存します';

  @override
  String get backupInterval => 'バックアップの頻度';

  @override
  String get backupIntervalSubtitle => 'サーバーのレート制限を避けるため、最短 20 分です';

  @override
  String backupIntervalMinutes(int minutes) {
    return '$minutes 分';
  }

  @override
  String backupIntervalHours(int hours) {
    return '$hours 時間';
  }

  @override
  String backupIntervalDays(int days) {
    return '$days 日';
  }

  @override
  String get backupAddAccount => '同期するアカウントを追加';

  @override
  String get backupAddAccountSubtitle =>
      '別の WebView で open.spotify.com にログインし、保存済みのプレイリストを読み込みます';

  @override
  String get backupSyncToAccount => 'バックアップ済みのプレイリストをこのアカウントに同期';

  @override
  String get backupSyncToAccountSubtitle =>
      'チェックしたアカウントのお気に入りの曲をこのアカウントに統合し、プレイリストを同期します';

  @override
  String get backupNow => 'すべてのアカウントを今すぐバックアップ';

  @override
  String get backupNowSubtitle => '各アカウントの最新のお気に入りを取得し、ローカルに保存します';

  @override
  String backupAccountAdded(String title, String liked, String playlists) {
    return '「$title」をバックアップしました（$liked、$playlists）';
  }

  @override
  String backupAccountAddFailed(String error) {
    return 'バックアップ用アカウントを追加できませんでした: $error';
  }

  @override
  String backupSynced(String playlists, String liked) {
    return '$playlistsを同期し、$likedを統合しました';
  }

  @override
  String backupImporting(String playlists) {
    return '$playlistsをバックグラウンドで取り込み中…';
  }

  @override
  String backupImported(String playlists, String liked) {
    return '$playlistsを取り込み、$likedを統合しました';
  }

  @override
  String get backupSavedAll => 'すべてのアカウントのプレイリストを保存しました';

  @override
  String backupSelectedHeader(int selected, int total) {
    return '保存済みのプレイリスト（$selected / $total 件を選択）';
  }

  @override
  String backupImportSelected(int count) {
    return '選択を取り込む（$count）';
  }

  @override
  String get backupBadgePrevious => '以前ログインしたアカウント';

  @override
  String get backupBadgeExternal => '外部バックアップアカウント';

  @override
  String get backupBadgeCurrent => 'このアカウント';

  @override
  String get backupFromThisAccount => 'このアカウントから';

  @override
  String get backupPublic => '公開';

  @override
  String get backupNotPublic => '非公開';

  @override
  String get backupPublicHint => 'ログインなしで閲覧できます';

  @override
  String get backupNotPublicHint => 'ログインしないと閲覧できません';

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
    return '$liked · $playlistsを保存済み';
  }

  @override
  String get backupIncludeInSync => '同期の対象にする';

  @override
  String get backupRemoveAccount => 'このバックアップアカウントを削除';

  @override
  String get backupExitMultiSelect => '複数選択を終了';

  @override
  String get backupPickTracksImport => 'インポートする曲を選択';

  @override
  String get backupPickTracks => '保存する曲を選択';

  @override
  String backupDialogImportTitle(String name) {
    return '取り込む曲を選択 · $name';
  }

  @override
  String backupDialogPickTitle(String name) {
    return '保存する曲を選択 · $name';
  }

  @override
  String get backupDeselectAll => 'すべて選択解除';

  @override
  String backupSelectedCount(int selected, int total) {
    return '$selected / $total 曲を選択';
  }

  @override
  String backupImportedAsPlaylist(String songs, String name) {
    return '選んだ $songs をプレイリスト「$name」として取り込みました';
  }

  @override
  String backupImportAsPlaylist(int count) {
    return 'プレイリストとして取り込む（$count）';
  }

  @override
  String get backupImportAsPlaylistShort => 'プレイリストとして取り込む';

  @override
  String backupLikedMerged(String songs, int added) {
    return '$songsを「お気に入りの曲」に統合しました（新規 $added 曲）';
  }

  @override
  String backupLikedSaved(String songs, int added) {
    return '$songsを保存しました（新規 $added 曲）';
  }

  @override
  String backupMergeLiked(int count) {
    return 'お気に入りの曲に統合（$count）';
  }

  @override
  String get backupMergeLikedShort => 'お気に入りの曲に統合';

  @override
  String backupSaveSelected(int count) {
    return '選択した曲を保存（$count）';
  }

  @override
  String get backupLoginTitle => 'バックアップする Spotify アカウントにログイン';

  @override
  String get playlistSyncTitle => 'プレイリストを Spotify に同期';

  @override
  String get playlistSyncIntro =>
      '以前のバージョンで保存・作成・バックアップから取り込んだプレイリストはこのデバイスにしか保存されておらず、公式アプリや Web プレーヤーには表示されませんでした。選択したものをアカウントに書き込みます。他の人のプレイリストはライブラリに追加し、自分のプレイリストは同じ名前で作り直します。';

  @override
  String playlistSyncDone(int count) {
    return '同期が完了しました。$count 件のプレイリストをアカウントに書き込みました。';
  }

  @override
  String playlistSyncPartial(int done, int failed) {
    return '同期が完了しました。成功 $done 件、失敗 $failed 件。失敗分は再試行できます。';
  }

  @override
  String get playlistSyncAllDone => 'すべてのプレイリストが Spotify に同期済みです。';

  @override
  String get playlistSyncRunning => '同期中です。このページを閉じないでください…';

  @override
  String playlistSyncSelected(int count) {
    return '$count 件を選択';
  }

  @override
  String get playlistSyncStart => '同期を開始';

  @override
  String playlistSyncCreate(String songs) {
    return 'アカウントに作成（$songs）';
  }

  @override
  String get playlistSyncAdd => 'マイライブラリに追加';

  @override
  String get playlistSyncStateRunning => '同期中…';

  @override
  String get playlistSyncStateDone => '同期済み';

  @override
  String playlistSyncStateFailed(String error) {
    return '失敗: $error';
  }

  @override
  String playlistSyncPromptTitle(int count) {
    return '$count 件のプレイリストが Spotify に未同期です';
  }

  @override
  String get playlistSyncPromptBody =>
      '以前のバージョンで保存・作成・バックアップから取り込んだプレイリストはこのデバイスにしか保存されておらず、公式アプリや Web プレーヤーには表示されませんでした。現在は保存・解除がアカウントに同期されます。残っているプレイリストもここで同期できます。\n\n後から「設定 → ストレージとバックアップ → プレイリストのバックアップ」でも開けます。';

  @override
  String get playlistSyncPromptLater => '後で';

  @override
  String get playlistSyncPromptGo => '同期する';

  @override
  String get playerCanvasPlay => 'Canvas を再生';

  @override
  String get playerCanvasStop => 'Canvas を停止';

  @override
  String playlistCount(int count) {
    return '$count 件のプレイリスト';
  }

  @override
  String likedSongCount(int count) {
    return 'お気に入り $count 曲';
  }

  @override
  String get authErrorSessionInvalidated => 'ログインの有効期限が切れました。もう一度ログインしてください。';

  @override
  String get authErrorSessionExpired => 'ログインの有効期限が切れました。もう一度ログインしてください。';

  @override
  String get authErrorNetwork => 'Spotify に接続できません。ネットワークまたはプロキシを確認してください。';

  @override
  String authErrorFailed(String detail) {
    return 'ログインに失敗しました: $detail';
  }

  @override
  String webLoginSaveSessionFailed(String detail) {
    return 'Web セッションを保存できませんでした: $detail';
  }

  @override
  String get webLoginSessionRejected =>
      'Spotify がこのログインを拒否しました（HTTP 401）。再試行してください。繰り返し発生する場合は、プロキシや VPN の出口がブロックされている可能性があります。';

  @override
  String webLoginTlsIntercepted(String detail) {
    return 'TLS 証明書の検証に失敗し、Spotify に接続できません（$detail）。プロキシやセキュリティソフトが HTTPS を傍受している場合は、公開証明書を設定するか、一時的に無効にしてください。';
  }

  @override
  String webLoginTokenPending(String detail) {
    return 'Web トークンをまだ取得できません（$detail）。自動で再試行します。';
  }

  @override
  String get webLoginPageBlank =>
      'ログインページが表示されませんでした。再試行するか、右上の「手動ログイン」を使ってください。';

  @override
  String get webLoginPreparationFailed =>
      'WebView の Cookie を消去できませんでした。もう一度お試しください。';

  @override
  String get radioFailed => '曲のラジオを開始できませんでした。しばらくしてからもう一度お試しください。';

  @override
  String startupFailed(String stage) {
    return '起動に失敗しました: $stage';
  }

  @override
  String startupTimeout(String stage) {
    return '$stage に時間がかかっています。アプリは処理を続けており、終わり次第自動で開きます。';
  }

  @override
  String get startupCopyHint => '診断情報をコピーして報告し、アプリを閉じて開き直してください。';

  @override
  String get startupCopyDiagnostics => '診断情報をコピー';

  @override
  String get startupRestart => '再起動';

  @override
  String get startupRestartHint =>
      '「再起動」でもう一度試してください。それでも失敗する場合は、診断情報をコピーして報告してください。';

  @override
  String get hyperGlassPresetLarge => '汎用の大型カード';

  @override
  String get hyperGlassPresetPurple => 'パープル';

  @override
  String get hyperGlassPresetBlue => 'ブルー';

  @override
  String get hyperGlassPresetBionic => 'バイオニックガラス';

  @override
  String hyperGlassPreviewHint(String name) {
    return '$name · 長押しで屈折ハイライトを体験';
  }

  @override
  String get libraryErrorNotSignedIn => 'ログインしていないため、Spotify アカウントに同期できません。';

  @override
  String libraryErrorRead(String detail) {
    return 'ライブラリを読み込めませんでした: $detail';
  }

  @override
  String libraryErrorWrite(String detail) {
    return '同期に失敗しました: $detail';
  }

  @override
  String libraryErrorBadResponse(String detail) {
    return 'Spotify から予期しない形式のデータが返されました: $detail';
  }

  @override
  String libraryErrorPartial(String detail) {
    return 'プレイリストは作成されましたが、曲の追加に失敗しました: $detail';
  }

  @override
  String libraryErrorSaveToLibrary(String detail) {
    return 'マイライブラリへの追加に失敗しました: $detail';
  }

  @override
  String libraryErrorCreatePlaylist(String detail) {
    return 'プレイリストの作成に失敗しました: $detail';
  }

  @override
  String libraryErrorAddNewToLibrary(String detail) {
    return 'プレイリストは作成されましたが、マイライブラリへの追加に失敗しました: $detail';
  }

  @override
  String backupFailed(String detail) {
    return 'バックアップに失敗しました: $detail';
  }

  @override
  String backupAccountFailed(String title, String detail) {
    return '「$title」をバックアップできませんでした: $detail';
  }

  @override
  String get creditsFailed => 'クレジットを読み込めませんでした。もう一度お試しください。';

  @override
  String get lyricsShowTranslation => '翻訳';

  @override
  String get lyricsShowPronunciation => '発音';

  @override
  String get lyricsOptions => '歌詞オプション';

  @override
  String get lyricsSource => '歌詞のソース';

  @override
  String get lyricsSourceAuto => '自動';

  @override
  String get lyricsSourceAutoSubtitle => '設定の優先順位に従う';

  @override
  String get lyricsSourceSyllable => '単語ごと';

  @override
  String get lyricsSourceLine => '行ごと';

  @override
  String get lyricsSourceUnsynced => '同期なし';

  @override
  String get lyricsSourceNone => 'この曲の歌詞はありません';

  @override
  String get lyricsSourceFailed => '取得できませんでした';

  @override
  String get lyricsSourceInUse => '使用中';

  @override
  String get lyricsRichFeatureTitle => 'Apple Music 逐語・逐句リッチ歌詞';

  @override
  String get lyricsRichFeatureSubtitle =>
      '必要に応じて単語ごとのスイープ演出、スプリング浮上、デュエット配置、コーラス、マルチソースリッチ歌詞を有効にします。オフ時はクラシック歌詞を使用します';

  @override
  String get lyricsKaraokeTitle => '単語ごとのカラオケとリッチモーション';

  @override
  String get lyricsKaraokeSubtitle =>
      '単語単位のスイープ演出、スプリング浮上、デュエット左右配置、コーラス展開を有効にします。オフにすると行単位で表示します';

  @override
  String get lyricsParticlesTitle => '単語ごとのパーティクル';

  @override
  String get lyricsParticlesSubtitle => '歌っている箇所の文字を粒子で形づくります。単語同期歌詞でのみ有効です';

  @override
  String get lyricsParticlesOff => 'オフ';

  @override
  String get lyricsParticlesKind => '粒子の種類';

  @override
  String get lyricsParticlesSpecks => '光の粒';

  @override
  String get lyricsParticlesSnow => '雪';

  @override
  String get lyricsParticlesStars => '星';

  @override
  String get lyricsParticlesPetals => '花びら';

  @override
  String get lyricsParticlesBubbles => '泡';

  @override
  String get lyricsParticlesEmbers => '火花';

  @override
  String get lyricsParticlesSample => 'うたう';

  @override
  String get lyricsPreferRichTitle => '単語同期リッチ歌詞を優先';

  @override
  String get lyricsPreferRichSubtitle =>
      '最初のソースが行同期歌詞のみの場合、AMLL・QQ Music・NetEase・LRCLIB から単語同期歌詞を探してシームレスにアップグレードします';

  @override
  String get lyricsAutoPronunciationTitle => '発音・ローマ字を自動表示';

  @override
  String get lyricsAutoPronunciationSubtitle =>
      'ローマ字やピンインなどの発音トラックがある場合に自動表示し、不足時は QQ Music や NetEase から補完します';

  @override
  String get lyricsAmllMirrorTitle => 'AMLL TTML ミラー URL';

  @override
  String get lyricsAmllMirrorHint =>
      '既定：サードパーティのミラー amll-ttml-db.stevexmh.net（失敗時は GitHub）';

  @override
  String get lyricsAmllMirrorSubtitle =>
      '空欄の場合、曲の ID はサードパーティのミラー amll-ttml-db.stevexmh.net（AMLL リポジトリの README に記載、中国本土から接続しやすい）に送信され、失敗時は GitHub のリポジトリに切り替えます。他のミラーのプレフィックスや trackId プレースホルダー付きのテンプレート URL も設定できます';

  @override
  String get lyricsAmllMirrorInvalid =>
      '有効な http:// または https:// の URL を入力するか、空欄にして既定に戻してください';

  @override
  String get lyricsAmllMirrorReset => '既定に戻す';

  @override
  String get settingsLyricsCacheTtl => '歌詞スマートキャッシュの保持期間';

  @override
  String get settingsLyricsCacheTtlSubtitle =>
      'すべての曲の歌詞を自動でキャッシュし、この期間再生されない曲は自動削除します';

  @override
  String settingsLyricsCacheTtlSubtitleWithCount(int count) {
    return '曲ごとに歌詞をキャッシュし未再生の曲を自動削除 · $count曲キャッシュ済み';
  }

  @override
  String settingsLyricsCacheTtlDays(int days) {
    return '$days日';
  }

  @override
  String get settingsLyricsCacheTtlNever => '無期限';

  @override
  String settingsClearLyricsCacheCount(int count) {
    return '$count曲の歌詞をキャッシュ中 — 削除後に再取得します';
  }

  @override
  String get onboardingSkip => 'スキップ';

  @override
  String get onboardingNext => '次へ';

  @override
  String get onboardingBack => '戻る';

  @override
  String get onboardingStart => 'はじめる';

  @override
  String onboardingStepLabel(int current, int total) {
    return 'ステップ $current / $total';
  }

  @override
  String get onboardingAppearanceTitle => '好きな見た目を選びましょう';

  @override
  String get onboardingAppearanceBody =>
      'テーマ、素材、アクセントカラーは設定からいつでも変更できます。ソフトライトガラスは HyperOS 風のすりガラス効果で、まだベータ版です。';

  @override
  String get onboardingConnectTitle => 'Spotify Connect';

  @override
  String get onboardingConnectBody =>
      'オンにすると、同じアカウントのスマホ、パソコン、スピーカーから Flutify が見え、再生の引き継ぎやリモート操作ができます。';

  @override
  String get onboardingConnectStatus => 'このデバイス';

  @override
  String get onboardingConnectOnline => 'ほかのデバイスのデバイス一覧に表示されています';

  @override
  String get onboardingConnectPending => 'デバイス一覧に追加しています。少しお待ちください';

  @override
  String get onboardingConnectOffline => 'Spotify に接続できません。オンラインになると自動で再試行します';

  @override
  String get onboardingConnectSignedOut => 'ログインすると、ほかのデバイスのデバイス一覧に表示されます';

  @override
  String get onboardingConnectOff => 'オフです。ほかのデバイスからは見えません';

  @override
  String get onboardingPlaybackTitle => '再生';

  @override
  String get onboardingPlaybackBody =>
      '起動時のリピート方法と、リストの再生が終わったら似た曲を続けて流すかをここで決めます。';

  @override
  String get onboardingLyricsTitle => '歌詞';

  @override
  String get onboardingLyricsBody =>
      'Apple Music のリッチ歌詞は、1 語ずつのハイライトやデュエット表示に対応しています。初期設定はオフで、ここでオンにできます。歌詞の配置、文字サイズ、取得元の順番もここで選べます。';

  @override
  String get onboardingDeviceTitle => 'このデバイスの機能';

  @override
  String get onboardingDeviceBody => '以下はこのデバイスでのみ使える機能です。不要なら次へ進んでください。';

  @override
  String get onboardingDoneTitle => '準備ができました';

  @override
  String get onboardingDoneBody =>
      'これらは設定からいつでも変更できます。もう一度このガイドを見るには、設定の「起動」から「はじめてガイド」を開いてください。';

  @override
  String get settingsOnboarding => 'はじめてガイド';

  @override
  String get settingsOnboardingSubtitle => '初回のセットアップガイドをもう一度表示します';

  @override
  String get superScreenTitle => 'スーパー歌詞';

  @override
  String get superScreenIntro => '画面全体に歌詞だけを表示します。パソコンでは全画面、スマートフォンでは横向きです。';

  @override
  String get superScreenOpen => 'スーパー歌詞を開く';

  @override
  String get superScreenExit => 'スーパー歌詞を閉じる';

  @override
  String get superScreenKeepOthers => 'ここだけ閉じて他の画面は続ける';

  @override
  String get superScreenAdjust => '調整';

  @override
  String get superScreenRotate => 'スマートフォンを横向きにしてください';

  @override
  String get superScreenHelpExitRemote => '戻るを 2 回押すと終了';

  @override
  String get superScreenHelpPauseRemote => '決定ボタンで一時停止';

  @override
  String get superScreenHelpSkipRemote => '左右ボタンで曲を変更';

  @override
  String get superScreenHelpAdjustRemote => '上下ボタンで調整';

  @override
  String get superScreenHelpExit => '長押し、または戻るを 2 回押すと終了';

  @override
  String get superScreenHelpExitRear => '長押しで終了';

  @override
  String get superScreenHelpExitDesktop => 'Esc、右クリック、または長押しで終了';

  @override
  String get superScreenHelpPause => 'ダブルタップで一時停止';

  @override
  String superScreenHelpPauseKeys(String keys) {
    return 'ダブルクリックまたは $keys で一時停止';
  }

  @override
  String get superScreenHelpSkip => '左スワイプで次の曲、右スワイプで前の曲';

  @override
  String superScreenHelpSkipKeys(String keys) {
    return '左スワイプで次の曲、右スワイプで前の曲（$keys も可）';
  }

  @override
  String get superScreenHelpAgain => '1 回タップすると、隅にもう一度表示します';

  @override
  String get superScreenBackAgain => 'もう一度戻るを押すと終了';

  @override
  String get superScreenEnter => '開始';

  @override
  String get superScreenGuideSkip => '次回から表示しない';

  @override
  String get superScreenReveal => '歌った単語から表示';

  @override
  String get superScreenRevealSubtitle => 'まだ歌っていない単語と次の行を隠します。単語同期歌詞でのみ有効です';

  @override
  String get superScreenShowGuide => '開く前に操作方法を表示';

  @override
  String get superScreenOpenApp => 'Flutify で曲を再生すると、ここに歌詞が表示されます';

  @override
  String get superScreenMinimal => 'ミニマル';

  @override
  String get superScreenMinimalSubtitle => '今の 1 行だけを表示し、以下の項目はすべて隠します';

  @override
  String get superScreenShowPrevious => '前の行';

  @override
  String get superScreenShowNext => '次の行';

  @override
  String get superScreenShowTranslation => '翻訳';

  @override
  String get superScreenShowTranslationSubtitle =>
      '先に歌詞の設定で「コミュニティの歌詞翻訳」をオンにしてください';

  @override
  String get superScreenShowCover => 'ジャケット';

  @override
  String get superScreenShowTitle => '曲名とアーティスト';

  @override
  String get superScreenShowProgress => '進行バー';

  @override
  String get superScreenShowClock => '時計';

  @override
  String get superScreenFontScale => '文字サイズ';

  @override
  String get superScreenWeight => '文字の太さ';

  @override
  String get superScreenWeightRegular => '標準';

  @override
  String get superScreenWeightBold => '太字';

  @override
  String get superScreenAlign => '配置';

  @override
  String get superScreenAlignLeft => '左';

  @override
  String get superScreenAlignCenter => '中央';

  @override
  String get superScreenAlignRight => '右';

  @override
  String get superScreenTextColor => '文字色';

  @override
  String get superScreenTextColorWhite => '白';

  @override
  String get superScreenTextColorCover => 'ジャケット';

  @override
  String get superScreenTextColorAccent => 'アクセント';

  @override
  String get superScreenBackground => '背景';

  @override
  String get superScreenBackgroundFlow => '流れるジャケット';

  @override
  String get superScreenBackgroundColor => 'ジャケットの色';

  @override
  String get superScreenBackgroundBlack => '黒';

  @override
  String get superScreenDim => '背景を暗くする';

  @override
  String get superScreenMargin => '余白';

  @override
  String get superScreenAnimation => '行の切り替え';

  @override
  String get superScreenAnimationSlide => 'スライド';

  @override
  String get superScreenAnimationScale => '拡大';

  @override
  String get superScreenAnimationFade => 'フェード';

  @override
  String get superScreenAnimationNone => 'なし';

  @override
  String get superScreenLead => '歌詞のタイミング';

  @override
  String get superScreenLeadSubtitle => 'プラスで早く、マイナスで遅くなります';

  @override
  String get superScreenDisplays => '他の画面';

  @override
  String get superScreenDisplaysSubtitle => 'オンにすると、その画面にも歌詞を表示します';

  @override
  String get superScreenNoDisplays => '他の画面が見つかりません';

  @override
  String superScreenDisplayNumber(int number) {
    return '画面 $number';
  }

  @override
  String get superScreenDisplayRear => '背面ディスプレイ';

  @override
  String get superScreenDisplayRefused => 'この画面への表示をシステムが許可しませんでした';

  @override
  String get superScreenRearInset => '背面ディスプレイの左余白';

  @override
  String get superScreenRearInsetSubtitle => 'カメラを避けます';

  @override
  String get superScreenRearNote =>
      '背面ディスプレイはロックする前にオンにしてください。システムが時計に戻しても、Flutify を開くと再び表示されます。';

  @override
  String get superScreenReset => '初期設定に戻す';

  @override
  String get superScreenStop => 'スーパー歌詞を閉じる';

  @override
  String superScreenOnDisplay(String name) {
    return 'スーパー歌詞を「$name」に表示しています';
  }

  @override
  String get superScreenNewDisplayTitle => '新しい画面でスーパー歌詞を始めますか？';

  @override
  String superScreenNewDisplayBody(String name) {
    return '「$name」が接続されました。歌詞はその画面いっぱいに表示され、今の画面はそのまま使えます。';
  }

  @override
  String get superScreenNewDisplayStart => '始める';

  @override
  String get superScreenNewDisplayNever => '今後は確認しない';

  @override
  String get superScreenAskNewDisplay => '画面を接続したときに確認';

  @override
  String get superScreenAskNewDisplaySubtitle => 'その画面でスーパー歌詞を始めるか確認します';

  @override
  String get superScreenDisplaysDesktop =>
      '歌詞はオンにした画面だけに表示され、今の画面はそのまま使えます。次回もその画面で開きます。閉じるには、その画面で Esc、右クリック、長押しのいずれか、またはこちらのテレビのボタンを使います。オフにすると、この画面の全画面表示に戻ります。';

  @override
  String get settingsOhosSection => 'HarmonyOS 限定';

  @override
  String get settingsOhosFooter => 'このデバイスで使える機能だけを表示しています。';

  @override
  String get ohosHoldingHand => '持ち手に合わせる';

  @override
  String get ohosHoldingHandSubtitle => '左手で持つと、再生ボタンが左側に移動します';

  @override
  String get ohosDesktopLyrics => 'システムのフローティング歌詞';

  @override
  String get ohosDesktopLyricsSubtitle =>
      'ほかのアプリの上に歌詞を表示します。閉じたあとは、このスイッチを入れ直すと再び表示されます';

  @override
  String get ohosControlCenterLyrics => '再生コントロールの歌詞';

  @override
  String get ohosControlCenterLyricsSubtitle => 'システムの再生コントロールに歌詞を表示します';

  @override
  String get ohosStandLyrics => '立てかけると歌詞を表示';

  @override
  String get ohosStandLyricsSubtitle => '再生中にスマートフォンを立てかけるとスーパー歌詞が開き、手に取ると閉じます';

  @override
  String get ohosContinuation => '別のデバイスで続きを聴く';

  @override
  String get ohosContinuationSubtitle =>
      '同じ HUAWEI ID のタブレット、パソコン、スマートフォンで、続きから再生します';

  @override
  String ohosContinued(String track) {
    return '「$track」の続きを再生';
  }
}
