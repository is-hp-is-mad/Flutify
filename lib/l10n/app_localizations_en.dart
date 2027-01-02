// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String playbackRetryWaiting(int attempt, int total, int seconds) {
    return 'No connection. Retry $attempt/$total in $seconds s';
  }

  @override
  String playbackRetryRunning(int attempt, int total) {
    return 'Reconnecting… Retry $attempt/$total';
  }

  @override
  String playbackRetryThrottled(int attempt, int total, int seconds) {
    return 'Spotify is limiting requests. Retry $attempt/$total in $seconds s';
  }

  @override
  String get appTitle => 'Flutify';

  @override
  String get shellBack => 'Go back';

  @override
  String get shellForward => 'Go forward';

  @override
  String get shellHome => 'Home';

  @override
  String get shellSearchShortcut => 'Ctrl K';

  @override
  String get shellAccountMenu => 'Account';

  @override
  String get shellCollapseLibrary => 'Collapse Your Library';

  @override
  String get shellExpandLibrary => 'Expand Your Library';

  @override
  String get shellPlaybackStatus => 'Playback status';

  @override
  String get shellHidePanel => 'Hide';

  @override
  String get shellAboutArtist => 'About the artist';

  @override
  String shellMonthlyFollowers(String count) {
    return '$count followers';
  }

  @override
  String get shellSignInTitle => 'Log in to see your library';

  @override
  String get shellSignInMessage =>
      'Saved playlists, albums and artists will show up here.';

  @override
  String get shellSignIn => 'Log in';

  @override
  String get windowMinimize => 'Minimize';

  @override
  String get windowMaximize => 'Maximize';

  @override
  String get windowRestore => 'Restore';

  @override
  String get windowClose => 'Close';

  @override
  String get menuPlayback => 'Playback';

  @override
  String get menuNavigate => 'Navigate';

  @override
  String get menuEdit => 'Edit';

  @override
  String get menuUndo => 'Undo';

  @override
  String get menuRedo => 'Redo';

  @override
  String get menuCut => 'Cut';

  @override
  String get menuCopy => 'Copy';

  @override
  String get menuPaste => 'Paste';

  @override
  String get menuSelectAll => 'Select All';

  @override
  String get menuWindow => 'Window';

  @override
  String get menuSettings => 'Settings…';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonCreate => 'Create';

  @override
  String get commonDone => 'Done';

  @override
  String get commonClose => 'Close';

  @override
  String get commonClear => 'Clear';

  @override
  String get commonRemove => 'Remove';

  @override
  String get commonRetry => 'Retry';

  @override
  String get commonLoadMore => 'Load more';

  @override
  String get commonMoreOptions => 'More options';

  @override
  String get commonShowAll => 'Show all';

  @override
  String get commonSeeMore => 'See more';

  @override
  String get commonShowLess => 'Show less';

  @override
  String get commonSettings => 'Settings';

  @override
  String get commonShare => 'Share';

  @override
  String subtitleJoin(String first, String second) {
    return '$first • $second';
  }

  @override
  String get navHome => 'Home';

  @override
  String get navSearch => 'Search';

  @override
  String get navLibrary => 'Your Library';

  @override
  String get typeTrack => 'Song';

  @override
  String get typeArtist => 'Artist';

  @override
  String get typePlaylist => 'Playlist';

  @override
  String get typePodcast => 'Podcast';

  @override
  String podcastEpisodeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodes',
      one: '1 episode',
    );
    return '$_temp0';
  }

  @override
  String get podcastPlayed => 'Played';

  @override
  String podcastResumeFrom(String position) {
    return 'At $position';
  }

  @override
  String get podcastEmpty => 'No episodes yet';

  @override
  String get podcastLoadFailed =>
      'Couldn\'t load the show. Check your connection and try again';

  @override
  String get typeAlbum => 'Album';

  @override
  String get typeSingle => 'Single';

  @override
  String get typeCompilation => 'Compilation';

  @override
  String get filterAll => 'All';

  @override
  String get filterMusic => 'Music';

  @override
  String get filterPodcasts => 'Podcasts';

  @override
  String get filterSongs => 'Songs';

  @override
  String get filterArtists => 'Artists';

  @override
  String get filterPlaylists => 'Playlists';

  @override
  String get filterAlbums => 'Albums';

  @override
  String songCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String songCountLoaded(int count) {
    return '$count loaded';
  }

  @override
  String followerCount(String count) {
    return '$count followers';
  }

  @override
  String durationHoursMinutes(int hours, int minutes) {
    return '$hours hr $minutes min';
  }

  @override
  String durationMinutesSeconds(int minutes, int seconds) {
    return '$minutes min $seconds sec';
  }

  @override
  String countAndDuration(String count, String duration) {
    return '$count, $duration';
  }

  @override
  String get greetingMorning => 'Good morning';

  @override
  String get greetingAfternoon => 'Good afternoon';

  @override
  String get greetingEvening => 'Good evening';

  @override
  String get likedSongs => 'Liked Songs';

  @override
  String get likedSongsDescription => 'All your favorite songs in one place.';

  @override
  String get playlistPlayingCachedCopy =>
      'Could not refresh this playlist. Playing the saved copy.';

  @override
  String get likeAdd => 'Save to Liked Songs';

  @override
  String get likeRemove => 'Remove from Liked Songs';

  @override
  String get libraryAdd => 'Save to Your Library';

  @override
  String get libraryRemove => 'Remove from Your Library';

  @override
  String get homeLoadFailedTitle => 'Couldn\'t load recommendations';

  @override
  String get homeLoadFailedMessage => 'Please try again later.';

  @override
  String get homeUpdateRequired =>
      'Recommendations have changed. Update Flutify and try again.';

  @override
  String get desktopGrantFallback =>
      'Desktop authorization expired. Switched to Web API. Authorize again in Playback settings.';

  @override
  String get desktopPlaybackActive => 'Desktop API enabled';

  @override
  String get desktopPlaybackDisabled => 'Desktop API playback is off';

  @override
  String get desktopPlaybackSignedOut => 'Log in to Spotify first';

  @override
  String get desktopPlaybackFallback => 'Authorization expired. Using Web API.';

  @override
  String get desktopPlaybackWeb => 'Using Web API until Desktop is authorized';

  @override
  String get desktopPlaybackNeedsGrant =>
      'Scan the QR code to authorize playback';

  @override
  String get desktopPlaybackAuthorizing => 'Authorizing Desktop API…';

  @override
  String get desktopPlaybackReauthorizing => 'Reauthorizing Desktop API…';

  @override
  String get desktopPlaybackRefreshing => 'Refreshing the Desktop API token…';

  @override
  String get authSessionExpiredTitle => 'Your session has expired';

  @override
  String get authSessionExpiredMessage =>
      'Your session is no longer valid. Log in to Spotify again.';

  @override
  String get authSignInAgain => 'Log in again';

  @override
  String get homeEmptyTitle => 'Nothing here yet';

  @override
  String get homeEmptyMessage => 'Try another filter, or check back later.';

  @override
  String get homeClearFilter => 'Clear filter';

  @override
  String get homePodcastUnsupported => 'Podcasts aren\'t supported yet';

  @override
  String get homeTypePodcast => 'Podcast';

  @override
  String get homeTypeEpisode => 'Episode';

  @override
  String get searchHint => 'What do you want to listen to?';

  @override
  String get searchRecent => 'Recent searches';

  @override
  String get searchClearAll => 'Clear all';

  @override
  String get searchBrowseAll => 'Browse all';

  @override
  String get watchFeedDiscoverTitle => 'Discover something new';

  @override
  String get watchFeedBadge => 'Discovery';

  @override
  String get watchFeedPaused => 'Paused. Tap to resume';

  @override
  String get watchFeedMute => 'Mute';

  @override
  String get watchFeedUnmute => 'Unmute';

  @override
  String watchFeedMonthlyListeners(String count) {
    return '$count monthly listeners';
  }

  @override
  String watchFeedEntityTooltip(String name) {
    return 'Explore $name in short videos';
  }

  @override
  String get searchCategoriesFailedTitle => 'Couldn\'t load categories';

  @override
  String get searchCategoriesFailedMessage =>
      'Check your connection and try again.';

  @override
  String get searchFailedTitle => 'Couldn\'t load search results';

  @override
  String get searchFailedMessage =>
      'Check your connection and try again. Your loaded results will stay here.';

  @override
  String searchNoResultsTitle(String query) {
    return 'No results found for \"$query\"';
  }

  @override
  String get searchNoResultsMessage =>
      'Please check the spelling or search for something else.';

  @override
  String get searchFilterEmptyTitle => 'Nothing in this category';

  @override
  String get searchFilterEmptyMessage =>
      'Try another filter to see more results.';

  @override
  String searchCategoryMix(String name) {
    return '$name Mix';
  }

  @override
  String searchCategoryMixDescription(String name) {
    return 'Best of $name curated with fresh vibes.';
  }

  @override
  String get librarySearchHint => 'Search in Your Library';

  @override
  String get libraryCloseSearch => 'Close search';

  @override
  String get libraryCreatePlaylist => 'Create playlist';

  @override
  String get libraryClearFilter => 'Clear filter';

  @override
  String get librarySortRecent => 'Recently added';

  @override
  String get librarySortAlphabetical => 'Alphabetical';

  @override
  String get libraryListView => 'List view';

  @override
  String get libraryGridView => 'Grid view';

  @override
  String get downloadedSongs => 'Downloaded Songs';

  @override
  String get downloadsEmpty =>
      'Choose “Download song & lyrics” from a song’s menu to save its audio here.';

  @override
  String get downloadsOnlyNote =>
      'Only songs downloaded in Flutify. Other audio files can\'t be added or played.';

  @override
  String get downloadsOnlyShort => 'Flutify downloads only';

  @override
  String get downloadSearch => 'Search songs or artists';

  @override
  String get songDownloading => 'Downloading';

  @override
  String get songDownloaded => 'Downloaded';

  @override
  String get downloadOrderFailed =>
      'Could not save the song order. Please try again.';

  @override
  String get downloadRemove => 'Remove download';

  @override
  String get downloadRemoveMessage =>
      'This audio file will be deleted from your device. Lyrics files and saved library items will be kept.';

  @override
  String get downloadRemoveFailed =>
      'Could not remove the download. Check if the file is in use.';

  @override
  String get libraryEmptyTitle => 'Nothing here yet';

  @override
  String get libraryEmptyMessage =>
      'Saved playlists, artists and albums will show up here.';

  @override
  String libraryNewPlaylistName(int number) {
    return 'My Playlist #$number';
  }

  @override
  String get playlistDelete => 'Delete playlist';

  @override
  String get playlistLikedEmpty =>
      'Songs you like will appear here.\nSave songs by tapping the heart icon.';

  @override
  String get playlistOwnEmpty =>
      'Let\'s find something for your playlist.\nUse \"Add to playlist\" from any song\'s menu.';

  @override
  String get playlistEmpty => 'This playlist is empty.';

  @override
  String get albumNoTracks => 'No tracks available for this album.';

  @override
  String albumMoreBy(String name) {
    return 'More by $name';
  }

  @override
  String get artistPopular => 'Popular';

  @override
  String get artistNoPopular => 'No popular tracks yet.';

  @override
  String get artistNoAlbums => 'No albums available yet.';

  @override
  String get artistNoSongs => 'No songs available yet.';

  @override
  String get artistDiscography => 'Discography';

  @override
  String get artistFollow => 'Follow';

  @override
  String get artistFollowing => 'Following';

  @override
  String get artistLatestRelease => 'Latest Release';

  @override
  String get artistAlbums => 'Albums';

  @override
  String get artistSingles => 'Singles & EPs';

  @override
  String get artistRelated => 'Fans Also Like';

  @override
  String get artistAbout => 'About';

  @override
  String get artistGoToRadio => 'Go to artist radio';

  @override
  String artistFeaturing(String name) {
    return 'Featuring $name';
  }

  @override
  String get artistDiscoveredOn => 'Discovered on';

  @override
  String get artistRadioUnavailable =>
      'No artist radio available for this artist';

  @override
  String get artistRadioFailed =>
      'Couldn\'t start the artist radio. Try again later.';

  @override
  String artistMonthlyListeners(String count) {
    return '$count monthly listeners';
  }

  @override
  String get playingFromPlaylist => 'PLAYING FROM PLAYLIST';

  @override
  String get playingFromAlbum => 'PLAYING FROM ALBUM';

  @override
  String get playingFromArtist => 'PLAYING FROM ARTIST';

  @override
  String get playingFromSearch => 'PLAYING FROM SEARCH';

  @override
  String get playingFromLibrary => 'PLAYING FROM YOUR LIBRARY';

  @override
  String get playingSong => 'PLAYING SONG';

  @override
  String get playingFromPodcast => 'PLAYING FROM PODCAST';

  @override
  String get playingFromRadio => 'PLAYING FROM RADIO';

  @override
  String get playingFromQueue => 'PLAYING FROM QUEUE';

  @override
  String get playingFromFeed => 'PLAYING FROM DISCOVERY';

  @override
  String get playingAutoplay => 'RECOMMENDED FOR YOU';

  @override
  String get nowPlaying => 'Now playing';

  @override
  String get openNowPlaying => 'Open Now Playing';

  @override
  String get playerNothingPlayingTitle => 'Nothing playing';

  @override
  String get playerNothingPlayingMessage =>
      'Pick a song, album or playlist to start listening.';

  @override
  String get playerIdleHint => 'Nothing playing — pick something to listen to';

  @override
  String get playerThisDevice => 'Listening on this device';

  @override
  String get playerShuffleOn => 'Enable shuffle';

  @override
  String get playerShuffleOff => 'Disable shuffle';

  @override
  String get playerRepeatOn => 'Enable repeat';

  @override
  String get playerRepeatOneOn => 'Enable repeat one';

  @override
  String get playerRepeatOff => 'Disable repeat';

  @override
  String get playerNext => 'Next';

  @override
  String get playerPrevious => 'Previous';

  @override
  String get playerMute => 'Mute';

  @override
  String get playerUnmute => 'Unmute';

  @override
  String get playerLyricsFullscreen => 'Full-screen lyrics';

  @override
  String get playerSwipeHint => 'Swipe the artwork to change songs';

  @override
  String get playbackErrorSignIn => 'Log in to play music';

  @override
  String get playbackErrorWebSignIn =>
      'Full-track playback requires a Web login first';

  @override
  String get webLoginAction => 'Web login';

  @override
  String get webLoginSuccess =>
      'Web login complete — full-track playback is ready';

  @override
  String playbackErrorUnavailable(String track) {
    return '\"$track\" isn\'t available right now';
  }

  @override
  String playbackErrorSkipped(String track) {
    return '\"$track\" isn\'t available right now, skipped';
  }

  @override
  String playbackErrorNetwork(String track) {
    return 'Couldn\'t load \"$track\". Check your connection.';
  }

  @override
  String playbackErrorThrottled(String track) {
    return 'Spotify is limiting requests, so \"$track\" couldn\'t play. Try again in a few minutes.';
  }

  @override
  String playbackErrorLicenseRefused(String track) {
    return 'Spotify refused to authorize \"$track\". Try another network, or log in again.';
  }

  @override
  String playbackErrorWebViewOutdated(String version) {
    return 'Songs can\'t play, most likely because WebView2 is out of date ($version). Update it, then restart Flutify.';
  }

  @override
  String get playbackErrorWebViewUpdate => 'Update WebView2';

  @override
  String get playbackErrorRegionBlocked =>
      'Your network exits in mainland China, where Spotify doesn\'t work. Switch to an overseas node and try again';

  @override
  String get regionCheckSectionTitle => 'Network region check';

  @override
  String get regionCheckSectionSubtitle =>
      'Confirm where your network exits before logging in or playing; mainland China stops the list';

  @override
  String get regionCheckEnabled => 'Enable region check';

  @override
  String get regionCheckEnabledHint =>
      'When off, no check runs at all and neither login nor playback is blocked';

  @override
  String get regionCheckOnNetworkChange => 'Re-check when the network changes';

  @override
  String get regionCheckOnNetworkChangeHint =>
      'Detect again after switching Wi-Fi or proxy; when off, the last result is reused until launch';

  @override
  String get regionCheckSkipThisRun => 'Skip checks until next launch';

  @override
  String get regionCheckSkipThisRunHint =>
      'Applies to this run only; detection resumes on the next launch';

  @override
  String get playbackErrorRegionSkipAction => 'Skip this time';

  @override
  String playbackErrorWidevine(String track) {
    return 'Can\'t decrypt \"$track\": Widevine DRM is unavailable on this device';
  }

  @override
  String playbackErrorFairPlay(String track) {
    return 'Can\'t decrypt \"$track\": this device couldn\'t create a FairPlay session';
  }

  @override
  String playbackErrorAutoPaused(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count songs in a row could not be played, so playback was paused',
      one: 'A song could not be played, so playback was paused',
    );
    return '$_temp0';
  }

  @override
  String get detailSignInRequired => 'Log in to see what\'s here';

  @override
  String get detailLoadFailed =>
      'Couldn\'t load this. Check your connection and try again.';

  @override
  String get queueTitle => 'Queue';

  @override
  String get queueNextInQueue => 'Next in queue';

  @override
  String get queueClear => 'Clear queue';

  @override
  String get queueNextUp => 'Next up';

  @override
  String queueNextFrom(String name) {
    return 'Next from: $name';
  }

  @override
  String get queueEmpty => 'Nothing queued up next';

  @override
  String get lyricsTitle => 'Lyrics';

  @override
  String get lyricsNotPlaying => 'Not playing';

  @override
  String get lyricsNothingPlayingMessage =>
      'Play a song to see its lyrics here.';

  @override
  String get lyricsUnavailableTitle => 'Lyrics aren\'t available';

  @override
  String get lyricsUnavailableMessage =>
      'We don\'t have lyrics for this song yet.\nEnjoy the music!';

  @override
  String get lyricsUnsynced => 'These lyrics aren\'t synced to the song yet.';

  @override
  String get lyricsFromLrclib => 'Lyrics from LRCLIB';

  @override
  String get lyricsFromQqMusic => 'Lyrics from QQ Music';

  @override
  String get lyricsFromNetease => 'Lyrics from NetEase Music';

  @override
  String get lyricsFromAmllTtml => 'Lyrics from AMLL TTML';

  @override
  String get lyricsFromSpotify => 'Lyrics from Spotify';

  @override
  String get lyricsImmersive => 'Immersive lyrics';

  @override
  String get lyricsExpand => 'Expand lyrics';

  @override
  String get lyricsCollapse => 'Collapse lyrics';

  @override
  String get lyricsExitImmersive => 'Exit lyrics (Esc)';

  @override
  String get lyricsFillScreen => 'Fill the screen (F11)';

  @override
  String get lyricsFillWindow => 'Fit to window (F11)';

  @override
  String get lyricsPinControls => 'Pin controls (don\'t auto-hide)';

  @override
  String get lyricsUnpinControls => 'Unpin controls';

  @override
  String get deviceConnectTitle => 'Connect to a device';

  @override
  String get deviceConnectShort => 'Connect';

  @override
  String get deviceConnectDescription =>
      'Spotify Connect allows you to seamlessly stream to your PC, phone, or smart speakers.';

  @override
  String get deviceCurrent => 'Current Listening Device';

  @override
  String get deviceSpotifyConnect => 'Spotify Connect';

  @override
  String get connectThisDevice => 'This device';

  @override
  String get connectTakeOver => 'Continue playing here';

  @override
  String connectPlayingOn(String device) {
    return 'Playing on $device';
  }

  @override
  String get connectOtherDevices => 'Select another device';

  @override
  String get connectNoDevices => 'No other devices found';

  @override
  String get connectNoDevicesHint =>
      'Open Spotify on a phone, computer or speaker logged in to the same account';

  @override
  String get connectUnavailable =>
      'Log in with the desktop method to control Spotify on your other devices';

  @override
  String get connectConnecting => 'Connecting to Spotify Connect…';

  @override
  String get connectOffline => 'Connection lost, retrying…';

  @override
  String get connectSameNetwork => 'Same network';

  @override
  String get connectCommandFailed =>
      'That didn\'t work: free accounts may not support this remote action';

  @override
  String connectVolumeUnsupported(String device) {
    return '$device doesn\'t support remote volume control';
  }

  @override
  String get connectVolume => 'Device volume';

  @override
  String get trackAddToPlaylist => 'Add to playlist';

  @override
  String get trackAddToQueue => 'Add to queue';

  @override
  String get trackGoToAlbum => 'Go to album';

  @override
  String get trackGoToRadio => 'Go to song radio';

  @override
  String get trackViewCredits => 'View credits';

  @override
  String get creditsTitle => 'Credits';

  @override
  String get creditsSources => 'Sources';

  @override
  String get creditsEmpty => 'No credits available for this song';

  @override
  String get radioUnavailable => 'No song radio available for this song';

  @override
  String trackGoToArtist(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Go to artists',
      one: 'Go to artist',
    );
    return '$_temp0';
  }

  @override
  String get trackNewPlaylist => 'New playlist';

  @override
  String get trackQuickAdd => 'Add';

  @override
  String get trackQuickLike => 'Like';

  @override
  String get trackQuickLiked => 'Liked';

  @override
  String get toastLikeAdded => 'Added to Liked Songs';

  @override
  String get toastLikeRemoved => 'Removed from Liked Songs';

  @override
  String get toastAddedToQueue => 'Added to queue';

  @override
  String get shareCopyLink => 'Copy link';

  @override
  String get shareCopyUri => 'Copy URI';

  @override
  String get shareOpenWeb => 'Open web';

  @override
  String get shareCopied => 'Copied';

  @override
  String get shareEmbedTitle => 'Embed';

  @override
  String get shareEmbedSubtitle =>
      'Paste into your page\'s HTML to show a Spotify player';

  @override
  String get shareEmbedStandard => 'Standard';

  @override
  String get shareEmbedCompact => 'Compact';

  @override
  String get shareEmbedDark => 'Dark';

  @override
  String get shareEmbedCopy => 'Copy code';

  @override
  String get shareEmbedUnavailable =>
      'The system WebView is unavailable. You can still copy the embed code below.';

  @override
  String get shareEmbedFailed =>
      'The Spotify embed could not load. Check your connection and retry.';

  @override
  String toastAddedTo(String name) {
    return 'Added to $name';
  }

  @override
  String toastAddToPlaylistFailed(String name) {
    return 'Couldn\'t add to $name. Try again later.';
  }

  @override
  String toastAlreadyIn(String name) {
    return 'Already in $name';
  }

  @override
  String get createPlaylistTitle => 'Give your playlist a name';

  @override
  String get createPlaylistHint => 'Playlist name';

  @override
  String get createPlaylistDefaultName => 'My Playlist';

  @override
  String get settingsAppearanceSection => 'Appearance';

  @override
  String get settingsThemeMode => 'Theme';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsPureBlack => 'Pure black';

  @override
  String get settingsPureBlackSubtitle =>
      'Use true black in dark mode to save power on OLED screens';

  @override
  String get settingsAccentSection => 'Accent colour';

  @override
  String get settingsAccentCustom => 'Custom colour';

  @override
  String get settingsDynamicAccent => 'Match album artwork';

  @override
  String get settingsDynamicAccentSubtitle =>
      'The accent follows the artwork of what\'s playing';

  @override
  String get settingsGlassSection => 'Material';

  @override
  String get settingsGlassPreview => 'Glass preview';

  @override
  String get settingsGlassBlur => 'Blur';

  @override
  String get settingsGlassOpacity => 'Opacity';

  @override
  String get settingsGlassMaterial => 'Material';

  @override
  String get settingsGlassMaterialLiquid => 'MD3E';

  @override
  String get settingsGlassMaterialNative => 'Native Liquid Glass';

  @override
  String get settingsNativeGlassNote =>
      'Uses Liquid Glass on iOS 26 or later and system blur on earlier versions. Power saving mode turns off native glass.';

  @override
  String get settingsImmersiveGlassNote =>
      'The bottom bar, menus, confirmation dialogs and toasts are drawn by HarmonyOS with its immersive light material. The rest of the app uses the material chosen above.';

  @override
  String get settingsImmersiveGlassPowerSaving =>
      'Power saving mode is on, so immersive light is paused. The bottom bar, menus, confirmation dialogs and toasts use the material chosen above as well.';

  @override
  String get settingsImmersiveGlassUnsupported =>
      'This device does not have the immersive light material (it needs HarmonyOS 7.0 or later). The bottom bar, menus, confirmation dialogs and toasts use the material chosen above as well.';

  @override
  String get settingsGlassMaterialHyper => 'Soft-light glass (Beta)';

  @override
  String get settingsHyperGlassPreview => 'Soft-light glass';

  @override
  String get settingsHyperBlurPreview => 'Blur';

  @override
  String get settingsHyperGlassNote =>
      'Soft-light glass (Beta): menus, dialogs, bottom sheets, toasts, the bottom bar and the player use HyperOS materials. Shaders are compiled in the background after launch.';

  @override
  String get settingsTextShapeSection => 'Text & shape';

  @override
  String get settingsUiScale => 'Interface size';

  @override
  String get settingsUiScaleAuto => 'Set interface size automatically';

  @override
  String get settingsUiScaleAutoSubtitle =>
      'Follows your screen and the system\'s scaling. Moving the slider above sets it by hand.';

  @override
  String get settingsFontScale => 'Text size';

  @override
  String get settingsFontPreview => 'The brightest star in the night sky';

  @override
  String get settingsCornerStyle => 'Corners';

  @override
  String get settingsCornerRounded => 'Rounded';

  @override
  String get settingsCornerStandard => 'Standard';

  @override
  String get settingsCornerSquare => 'Square';

  @override
  String get settingsPlaybackSection => 'Playback';

  @override
  String get settingsAutoplay => 'Autoplay';

  @override
  String get settingsAutoplaySubtitle =>
      'When your music ends, keep playing similar songs';

  @override
  String get settingsGestureSection => 'Swipe gestures';

  @override
  String get settingsCategoryAccount => 'Account & Connect';

  @override
  String get settingsCategoryPlayback => 'Playback & lyrics';

  @override
  String get settingsCategoryAppearance => 'Appearance & language';

  @override
  String get settingsCategoryStorage => 'Storage & backup';

  @override
  String get settingsCategoryStartup => 'Startup & shortcuts';

  @override
  String get settingsCategoryAbout => 'App info';

  @override
  String get settingsSmartPrevious => 'Smart previous';

  @override
  String get settingsSmartPreviousSubtitle =>
      'Within the first 3.5 seconds, Previous goes to the previous song; after that it restarts the current song';

  @override
  String get settingsSwipePlayNext => 'Swipe right to play next';

  @override
  String get settingsSwipePlayNextSubtitle =>
      'Swipe a song right in playlists and albums to play it next';

  @override
  String get settingsSwipeLibrary => 'Swipe left to add to library';

  @override
  String get settingsSwipeLibrarySubtitle =>
      'Swipe a song left in playlists and albums to save it to or remove it from your Spotify Liked Songs';

  @override
  String get settingsLyricsKeepAwake => 'Keep screen on for lyrics';

  @override
  String get settingsLyricsKeepAwakeSubtitle =>
      'The screen won\'t turn off while lyrics are open. Showing the same image for a long time can cause burn-in on OLED screens';

  @override
  String get settingsLyricsKeepAwakeWarningTitle =>
      'Keep the screen on for lyrics?';

  @override
  String get settingsLyricsKeepAwakeWarningMessage =>
      'While lyrics are open, the screen stays on and won\'t turn off by itself, which also uses more battery.\n\nOn OLED / AMOLED screens, showing the same image for a long time (such as the lyrics background or buttons) can leave a permanent ghost image, known as burn-in. Close the lyrics or lock your phone when you\'re not using it.';

  @override
  String get settingsLyricsKeepAwakeEnable => 'Turn on anyway';

  @override
  String get settingsLyricsRhythm => 'Lyrics background follows the beat';

  @override
  String get settingsLyricsRhythmSubtitle =>
      'While music plays, every beat lights up a new spot of the lyrics background in the cover\'s colors and swirls it along; when paused it flows freely as before';

  @override
  String get toastPlayNext => 'Play Next';

  @override
  String get settingsPauseAfterFailures => 'Pause when songs keep failing';

  @override
  String settingsPauseAfterFailuresSubtitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Stop auto-skipping after $count unplayable songs in a row',
      one: 'Stop auto-skipping after 1 unplayable song',
    );
    return '$_temp0';
  }

  @override
  String get settingsMotionSection => 'Motion';

  @override
  String get settingsCollapseMiniPlayer => 'Collapse mini player on scroll';

  @override
  String get settingsCollapseMiniPlayerSubtitle =>
      'Swipe up on a page to collapse the bottom bar. Scroll to the top or tap the left button to expand it.';

  @override
  String get settingsReduceMotion => 'Reduce motion';

  @override
  String get settingsReduceMotionSubtitle =>
      'Turns off flowing backgrounds, transitions and hover animations';

  @override
  String get settingsIncreaseContrast => 'Increase Contrast';

  @override
  String get settingsIncreaseContrastSubtitle =>
      'Increase color contrast between foreground and background. Album pages use the normal background.';

  @override
  String get settingsPowerSaving => 'Power saving';

  @override
  String get settingsPowerSavingSubtitle =>
      'Glass uses a frosted fill and the lyrics background stops flowing; lyric scrolling and effects stay';

  @override
  String get settingsFrameRate => 'Frame rate limit';

  @override
  String get settingsFrameRateSubtitle =>
      'Lower values noticeably cut GPU usage; animation speed is unchanged';

  @override
  String get settingsFrameRateFollow => 'Display';

  @override
  String get settingsFrameRateCustom => 'Custom';

  @override
  String settingsFrameRateValue(int fps) {
    return '$fps fps';
  }

  @override
  String get settingsResetAppearance => 'Reset appearance';

  @override
  String get settingsCustomColorTitle => 'Custom accent colour';

  @override
  String get settingsHue => 'Hue';

  @override
  String get settingsSaturation => 'Saturation';

  @override
  String get settingsBrightness => 'Brightness';

  @override
  String get settingsLanguageSection => 'Language';

  @override
  String get settingsLanguage => 'App language';

  @override
  String get settingsLanguageSubtitle =>
      'Also changes text provided by Spotify, such as home feed titles';

  @override
  String get settingsLanguageSystem => 'System';

  @override
  String get settingsLanguageZh => '简体中文';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsStorageSection => 'Storage';

  @override
  String get settingsAudioCache => 'Audio cache';

  @override
  String settingsAudioCacheUsage(String used, String limit) {
    return '$used of $limit used';
  }

  @override
  String get settingsAudioCacheCalculating => 'Calculating…';

  @override
  String get settingsAudioCacheLimit => 'Cache limit';

  @override
  String get settingsAudioCacheLimitSubtitle =>
      'Songs you haven\'t played for the longest are removed first';

  @override
  String get settingsClearAudioCache => 'Clear audio cache';

  @override
  String get settingsClearAudioCacheTitle => 'Clear audio cache?';

  @override
  String get settingsClearAudioCacheMessage =>
      'Cached audio will be cleared and fetched again on playback. The current song and files in Downloaded Songs will be kept.';

  @override
  String settingsAudioCacheCleared(String size) {
    return 'Freed $size';
  }

  @override
  String get settingsLyricsSection => 'Lyrics';

  @override
  String get settingsLyricsFocusPosition => 'Current line position';

  @override
  String get settingsLyricsFocusPositionSubtitle =>
      'Adjust the current line within the visible lyrics area. Higher values move it down.';

  @override
  String get lyricsTranslationFromNetease =>
      'Translations from the NetEase Music community';

  @override
  String get lyricsTranslationFromQqMusic => 'Translations from QQ Music';

  @override
  String get lyricsTranslationFromAmllTtml => 'Translations from AMLL TTML';

  @override
  String get settingsLyricsSize => 'Lyrics size';

  @override
  String get settingsLyricsAlign => 'Alignment';

  @override
  String get settingsLyricsAlignLeft => 'Left';

  @override
  String get settingsLyricsAlignCenter => 'Centre';

  @override
  String get settingsLyricsImmersiveScreen =>
      'Full-screen lyrics fill the screen';

  @override
  String get settingsLyricsImmersiveScreenSubtitle =>
      'When off, they fill only the window. Press F11 in full-screen lyrics to switch';

  @override
  String get settingsLyricsFallback => 'Fill in missing lyrics';

  @override
  String get settingsLyricsFallbackSubtitle =>
      'When Spotify has no time-synced lyrics, get them from the open LRCLIB library in the song\'s original language';

  @override
  String get settingsLyricsSourceOrder => 'Lyrics source priority';

  @override
  String get settingsLyricsSourceOrderSubtitle =>
      'Drag the handle to reorder; sources higher up are tried first. Original lyrics and Chinese translations are both looked up across the sources in this order.';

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
  String get settingsLyricsSourceRoleAmllTtml =>
      'Word-by-word lyrics, translation & pronunciation';

  @override
  String get settingsLyricsSourceRoleSpotify =>
      'Original lyrics, built-in translation';

  @override
  String get settingsLyricsSourceRoleLrclib =>
      'Original lyrics and translation';

  @override
  String get settingsLyricsSourceRoleCommunity =>
      'Word-by-word lyrics, Chinese translation & pronunciation';

  @override
  String get settingsLyricsSourceDisabled =>
      'Turned off in Fill in missing lyrics';

  @override
  String get settingsLyricsSourceDrag => 'Drag to reorder';

  @override
  String get settingsLyricsBilingual => 'Community lyric translations';

  @override
  String get settingsLyricsBilingualSubtitle =>
      'Preload Chinese translations from QQ Music, then NetEase, and finally LRCLIB when fallback is on. Taskbar lyrics use them too. Turning this off still allows manual and automatic searches. The song title and artist are sent to the sources.';

  @override
  String get settingsTaskbarLyricsSection => 'Taskbar lyrics';

  @override
  String get settingsTaskbarLyrics => 'Show lyrics on the taskbar';

  @override
  String get settingsTaskbarLyricsSubtitle =>
      'Shown on the left when taskbar icons are centered, or just left of the system tray when left-aligned; paused on vertical taskbars. Hover for playback controls, click to open Flutify, right-click to reload lyrics';

  @override
  String get settingsTaskbarLyricsColor => 'Text color';

  @override
  String get settingsTaskbarLyricsCustomColor => 'Custom color';

  @override
  String get settingsTaskbarLyricsChangeColor => 'Change';

  @override
  String get settingsTaskbarLyricsOpacity => 'Opacity';

  @override
  String get settingsTaskbarLyricsFontSize => 'Font size';

  @override
  String get settingsTaskbarLyricsOffset => 'Horizontal position';

  @override
  String get settingsTaskbarLyricsOffsetSubtitle =>
      'Move the lyrics left or right. They keep off the icons, get narrower when space is short, and then shrink to a small icon';

  @override
  String get settingsHomeWidgetsSection => 'Home screen widgets';

  @override
  String get settingsHomeWidgetsSubtitle =>
      'On HyperOS, find Flutify under Android widgets at the bottom of the widget list, or tap Add here to place one directly. Long-press to resize';

  @override
  String get homeWidgetNowPlaying => 'Now Playing bar';

  @override
  String get homeWidgetNowPlayingDesc =>
      'Slim bar with artwork, title and previous / play / next; 4×1 by default';

  @override
  String get homeWidgetAlbumCard => 'Album card';

  @override
  String get homeWidgetAlbumCardDesc =>
      'Large artwork with colors picked from the cover; 4×2 by default';

  @override
  String get homeWidgetCover => 'Cover';

  @override
  String get homeWidgetCoverDesc =>
      'Full-bleed artwork with a play button; 2×2 by default';

  @override
  String get homeWidgetUpNext => 'Up next';

  @override
  String get homeWidgetUpNextDesc =>
      'Current track and the queue; tap a row to play it; 4×3 by default';

  @override
  String get homeWidgetAdd => 'Add';

  @override
  String get settingsHomeCardsSection => 'Home screen cards';

  @override
  String get settingsHomeCardsSubtitle =>
      'Tap Add to open the system\'s card page and place one, or long-press the home screen and find Flutify under service widgets. From HarmonyOS 6.0 on, long-press a card to resize it';

  @override
  String get homeCardNowPlayingDesc =>
      'Slim bar with artwork, play and next; larger sizes add the title and previous; 1×2 by default';

  @override
  String get homeCardAlbumCardDesc =>
      'Large artwork with colors picked from the cover; 2×4 by default';

  @override
  String get homeCardUpNextDesc =>
      'Current track and the queue; tap a row to play it; 4×4 by default';

  @override
  String get homeWidgetPinUnsupported =>
      'This launcher can\'t add widgets from apps. Long-press the home screen and add it from the widget list';

  @override
  String get settingsCopyLog => 'Copy diagnostic log';

  @override
  String get settingsCopyLogSubtitle =>
      'Paste it when reporting a problem; contains run records, no passwords';

  @override
  String get settingsCopyLogDone => 'Log copied to clipboard';

  @override
  String get settingsCopyLogEmpty => 'No log yet';

  @override
  String get settingsExportLog => 'Export diagnostic log';

  @override
  String get settingsExportLogSubtitle =>
      'Save full runtime log as a .log or .txt file';

  @override
  String get settingsExportLogFormat => 'Choose export format';

  @override
  String settingsExportLogDone(String path) {
    return 'Log exported: $path';
  }

  @override
  String get settingsExportLogFailed => 'Failed to export log';

  @override
  String get taskbarLyricsColorAuto => 'Auto';

  @override
  String get taskbarLyricsColorWhite => 'White';

  @override
  String get taskbarLyricsColorBlack => 'Black';

  @override
  String get taskbarLyricsColorAccent => 'Accent';

  @override
  String get taskbarLyricsColorCustom => 'Custom';

  @override
  String get taskbarLyricsMenuOpen => 'Open Flutify';

  @override
  String get taskbarLyricsMenuRefetch => 'Reload lyrics';

  @override
  String get taskbarLyricsMenuDisable => 'Turn off taskbar lyrics';

  @override
  String get taskbarLyricsPreviewLine1 =>
      'Lyrics scroll here as the song plays';

  @override
  String get taskbarLyricsPreviewLine2 => 'Hover to skip or pause';

  @override
  String get taskbarLyricsPreviewLine3 => 'Color and opacity apply instantly';

  @override
  String get settingsOff => 'Off';

  @override
  String get settingsNormalize => 'Normalize volume';

  @override
  String get settingsNormalizeSubtitle =>
      'Uses Spotify\'s loudness data to turn loud songs down to a consistent level';

  @override
  String get settingsVolumeGain => 'Volume gain';

  @override
  String get settingsVolumeGainSubtitle =>
      'Turn on to lower the overall output when everything is too loud, for example on headphones';

  @override
  String get settingsVolumeGainAmount => 'Gain amount';

  @override
  String settingsDecibels(String value) {
    return '$value dB';
  }

  @override
  String get settingsFade => 'Fade between songs';

  @override
  String get settingsFadeSubtitle =>
      'Fades out at the end of a song and fades the next one in';

  @override
  String settingsSeconds(int count) {
    return '$count s';
  }

  @override
  String get settingsStartupSection => 'Startup';

  @override
  String get settingsStartPage => 'Open at launch';

  @override
  String get settingsStartPageHome => 'Home';

  @override
  String get settingsStartPageLibrary => 'Library';

  @override
  String get settingsStartPageLast => 'Last page';

  @override
  String get settingsDefaultRepeat => 'Default repeat mode';

  @override
  String get settingsDefaultRepeatSubtitle =>
      'Repeat mode applied by default when switching playlists or albums';

  @override
  String get settingsRepeatOff => 'No repeat';

  @override
  String get settingsRepeatList => 'Repeat list';

  @override
  String get settingsRepeatTrack => 'Repeat track';

  @override
  String get settingsRememberWindow => 'Remember window size and position';

  @override
  String get settingsRememberWindowSubtitle =>
      'Restored at next launch; centred again if the screen it was on is gone';

  @override
  String get settingsSpotifyLinks => 'Open Spotify links with Flutify';

  @override
  String get settingsSpotifyLinksSubtitle =>
      'spotify: links clicked in a browser or another app play in Flutify';

  @override
  String settingsSpotifyLinksOther(String app) {
    return 'Currently opened by $app';
  }

  @override
  String get settingsSpotifyLinksSystem =>
      'Windows Default apps has another program chosen for spotify: links. Choose Flutify there.';

  @override
  String get settingsConnectSection => 'Spotify Connect';

  @override
  String get settingsConnectEnabled => 'Enable Spotify Connect';

  @override
  String get settingsConnectEnabledSubtitle =>
      'Show and control playback on your other devices';

  @override
  String get settingsConnectDeviceName => 'Device name';

  @override
  String get settingsConnectDeviceNameSubtitle =>
      'How Flutify appears in your other devices\' device list. Leave empty for the default';

  @override
  String get settingsConnectUseDeviceName => 'Use device name';

  @override
  String get settingsConnectReportOnLaunch => 'Sync playback on launch';

  @override
  String get settingsConnectReportOnLaunchSubtitle =>
      'Show Flutify\'s current track on your other devices as soon as it opens, even before playing (takes over an idle session)';

  @override
  String get settingsRemoteLyricsLead => 'Remote lyrics lead';

  @override
  String get settingsRemoteLyricsLeadSubtitle =>
      'When another device is playing: raise it if lyrics lag behind the singing, lower it if they run ahead';

  @override
  String get settingsNetworkSection => 'Network';

  @override
  String get settingsProxy => 'Proxy';

  @override
  String get settingsProxySystem => 'System';

  @override
  String get settingsProxyNone => 'None';

  @override
  String get settingsProxyManual => 'Manual';

  @override
  String settingsProxySystemDetected(String endpoint) {
    return 'System proxy: $endpoint';
  }

  @override
  String get settingsProxySystemEmpty =>
      'No system proxy set — connecting directly';

  @override
  String get settingsProxySystemAuto =>
      'System uses an automatic proxy configuration (PAC / auto-detect)';

  @override
  String get settingsProxyNoneSubtitle =>
      'All requests connect directly, without a proxy';

  @override
  String get settingsProxyManualSubtitle =>
      'Enter the address and port of an HTTP proxy';

  @override
  String get settingsProxyServer => 'Proxy server';

  @override
  String get settingsProxyHostHint => '127.0.0.1';

  @override
  String get settingsProxyPortHint => 'Port';

  @override
  String get settingsProxyInvalid =>
      'Enter a valid address and a port between 1 and 65535';

  @override
  String get settingsProxyAuth => 'Proxy authentication (optional)';

  @override
  String get settingsProxyUsernameHint => 'Username';

  @override
  String get settingsProxyPasswordHint => 'Password';

  @override
  String get settingsProxyUsernameInvalid =>
      'The username can\'t contain a colon (:). It separates the username from the password, so the proxy would reject the credentials';

  @override
  String get settingsProxyAuthIncomplete =>
      'HTTPS can use one-sided credentials; HTTP proxy authentication requires both fields';

  @override
  String get settingsProxyTest => 'Test connection';

  @override
  String get settingsProxyTesting => 'Connecting to Spotify…';

  @override
  String settingsProxyTestOk(int ms) {
    return 'Connected in $ms ms';
  }

  @override
  String settingsProxyTestFailed(String error) {
    return 'Connection failed: $error';
  }

  @override
  String get settingsProxyFootnote =>
      'Only HTTP proxies are supported (the mixed port of Clash or v2rayN works). A manual proxy may use a username and password, e.g. a self-hosted relay. The login page always follows the system proxy.';

  @override
  String get settingsPrivacySection => 'Privacy';

  @override
  String get settingsClearSearchHistory => 'Clear search history';

  @override
  String settingsSearchHistoryCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count searches',
      one: '1 search',
    );
    return '$_temp0';
  }

  @override
  String get settingsSearchHistoryEmpty => 'No search history';

  @override
  String get settingsClearLyricsCache => 'Clear lyrics cache';

  @override
  String get settingsClearLyricsCacheSubtitle =>
      'Lyrics will be fetched from Spotify again';

  @override
  String get settingsCleared => 'Cleared';

  @override
  String get settingsAboutSection => 'About';

  @override
  String get settingsVersion => 'Version';

  @override
  String get shortcutEditHint =>
      'Click a shortcut to change it and press the new keys. Esc cancels, Backspace clears.';

  @override
  String get shortcutPressKeys => 'Press keys…';

  @override
  String get shortcutNone => 'Not set';

  @override
  String get shortcutNeedsModifier =>
      'Must include Ctrl, Alt or Win, unless it is a function key (F1–F24).';

  @override
  String get shortcutUnsupportedKey =>
      'This key cannot be registered as a global shortcut. Try another one.';

  @override
  String shortcutConflict(String action) {
    return 'Already used by \"$action\".';
  }

  @override
  String get shortcutGlobalSection => 'Global shortcuts';

  @override
  String get shortcutGlobalHint =>
      'Control playback while the window is in the background.';

  @override
  String shortcutGlobalFailed(String actions) {
    return 'Could not register these global shortcuts, another app may be using them: $actions';
  }

  @override
  String get shortcutResetAll => 'Reset to defaults';

  @override
  String get settingsCloseToTray => 'Minimize to tray on close';

  @override
  String get settingsCloseToTraySubtitle =>
      'Keep running in the system tray after closing the window, without stopping the music.';

  @override
  String get settingsPlatformSection => 'System integration';

  @override
  String get settingsMediaControls => 'System media controls';

  @override
  String get settingsMediaControlsSubtitle =>
      'Shows the song on your desktop\'s media card and responds to keyboard media keys and headset buttons.';

  @override
  String get settingsJumpList => 'Taskbar right-click menu';

  @override
  String get settingsJumpListSubtitle =>
      'Right-click the Flutify icon on the taskbar to control playback or open recently played playlists, albums and artists.';

  @override
  String get settingsIconShortcuts => 'App icon shortcuts';

  @override
  String get settingsIconShortcutsSubtitle =>
      'Touch and hold the Flutify icon to resume playback, search, or open Liked Songs and what you played recently.';

  @override
  String get settingsAppleWidgets => 'Widgets and Shortcuts';

  @override
  String get settingsAppleWidgetsSubtitle =>
      'Touch and hold an empty spot on the Home Screen to add the Flutify widget (iOS 17+). Play, pause and skip are in the Shortcuts app (iOS 16+) and work with Siri.';

  @override
  String get settingsQuickTile => 'Quick Settings tile';

  @override
  String get settingsQuickTileSubtitle =>
      'Pull down the notification shade to see the current song. Tap to play or pause.';

  @override
  String get settingsQuickTileManual =>
      'See the current song in the notification shade and tap to play or pause. To use it, edit Quick Settings and drag Flutify in.';

  @override
  String get settingsQuickTileAdd => 'Add';

  @override
  String get settingsQuickTilePresent => 'Flutify is already in Quick Settings';

  @override
  String get settingsQuickTileFailed =>
      'The system didn\'t add it. Add it yourself while editing Quick Settings';

  @override
  String get settingsBackPreview => 'Back gesture preview';

  @override
  String get settingsBackPreviewSubtitle =>
      'Swiping from the edge shows the previous page first. Let go to go back, or slide back to stay.';

  @override
  String get shortcutResume => 'Resume';

  @override
  String get settingsDockMenu => 'Dock menu';

  @override
  String get settingsDockMenuSubtitle =>
      'Right-click the Flutify icon in the Dock to control playback or open recently played playlists, albums and artists.';

  @override
  String get settingsMenuBarPlayer => 'Menu bar player';

  @override
  String get settingsMenuBarPlayerSubtitle =>
      'Adds an icon to the menu bar. Click it to see the cover and progress and to control playback.';

  @override
  String get menuBarPlayerIdle => 'Nothing is playing';

  @override
  String get iconMenuRecent => 'Recently played';

  @override
  String get mediaPlay => 'Play';

  @override
  String get mediaPause => 'Pause';

  @override
  String get trayShow => 'Show Flutify';

  @override
  String get trayQuit => 'Quit';

  @override
  String get settingsShortcuts => 'Keyboard shortcuts';

  @override
  String get settingsLicenses => 'Open-source licences';

  @override
  String get shortcutPlayPause => 'Play / pause';

  @override
  String get shortcutNext => 'Next song';

  @override
  String get shortcutPrevious => 'Previous song';

  @override
  String get shortcutVolumeUp => 'Volume up';

  @override
  String get shortcutVolumeDown => 'Volume down';

  @override
  String get shortcutShuffle => 'Shuffle';

  @override
  String get shortcutRepeat => 'Change repeat mode';

  @override
  String get shortcutSearch => 'Search';

  @override
  String get shortcutBack => 'Back';

  @override
  String get shortcutForward => 'Forward';

  @override
  String get shortcutImmersive => 'Full-screen lyrics';

  @override
  String get shortcutImmersiveMode =>
      'In full-screen lyrics: fill screen / window';

  @override
  String get shortcutExitImmersive => 'Exit full-screen lyrics';

  @override
  String get accountTitle => 'Spotify account';

  @override
  String get accountSignedOutMessage => 'Log in to sync your library';

  @override
  String get accountSignIn => 'Log in';

  @override
  String get accountSignOut => 'Log out';

  @override
  String get accountSignOutTitle => 'Log out?';

  @override
  String get accountSignOutMessage =>
      'Your saved login and library cache will be removed from this device. You\'ll need to log in again.';

  @override
  String get accountSignOutConfirm => 'Log out';

  @override
  String get sleepTimer => 'Sleep timer';

  @override
  String sleepTimerMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes',
      one: '1 minute',
    );
    return '$_temp0';
  }

  @override
  String get sleepTimerHour => '1 hour';

  @override
  String get sleepTimerEndOfTrack => 'End of track';

  @override
  String get sleepTimerOff => 'Turn off timer';

  @override
  String sleepTimerRemaining(String time) {
    return 'Sleep timer: $time left';
  }

  @override
  String get sleepTimerEndOfTrackActive =>
      'Sleep timer: pausing at end of track';

  @override
  String toastSleepTimerSet(String label) {
    return 'Sleep timer set: $label';
  }

  @override
  String get toastSleepTimerOff => 'Sleep timer turned off';

  @override
  String shortcutOnHoveredTrack(String action) {
    return 'Hovered track: $action';
  }

  @override
  String get trackColumnTitle => 'Title';

  @override
  String get trackColumnArtist => 'Artist';

  @override
  String get trackColumnAlbum => 'Album';

  @override
  String get trackColumnAddedAt => 'Date added';

  @override
  String get trackColumnDuration => 'Duration';

  @override
  String get trackSortBy => 'Sort by';

  @override
  String get trackSortCustom => 'Custom order';

  @override
  String get trackViewAs => 'View as';

  @override
  String get trackViewList => 'List';

  @override
  String get trackViewCompact => 'Compact';

  @override
  String get trackSearchHint => 'Search in playlist';

  @override
  String get trackSearchClose => 'Close search';

  @override
  String trackSearchNoResults(String query) {
    return 'Couldn\'t find \"$query\"';
  }

  @override
  String get addedToday => 'Today';

  @override
  String addedDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String addedWeeksAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count weeks ago',
      one: '1 week ago',
    );
    return '$_temp0';
  }

  @override
  String get settingsGateway => 'Spotify gateway';

  @override
  String get settingsGatewayDescription =>
      'Connect to Spotify APIs, media and Connect through your server. Browser login stays on Spotify. Applies to new connections after saving.';

  @override
  String get settingsGatewayUrl => 'Gateway URL (including path)';

  @override
  String get settingsGatewayUser => 'Gateway username';

  @override
  String get settingsGatewayPassword => 'Gateway password';

  @override
  String get settingsGatewayInvalid =>
      'Enter a valid HTTPS URL with one path segment, username and password.';

  @override
  String get settingsApply => 'Save';

  @override
  String get settingsCacheLocation => 'Cache location';

  @override
  String get settingsAudioCacheLocation => 'Audio cache location';

  @override
  String get settingsArtworkCacheLocation => 'Artwork cache location';

  @override
  String get settingsLyricsCacheLocation => 'Lyrics cache location';

  @override
  String get settingsCacheAppData => 'Application data (AppData)';

  @override
  String get settingsCacheApplication =>
      'Installation / portable app directory';

  @override
  String get settingsCacheCustom => 'Custom directory';

  @override
  String get settingsClearAllCache => 'Clear all caches';

  @override
  String get settingsClearAllCacheHelp =>
      'Clear audio, artwork, lyrics and browser temporary caches. Your login, settings, library and playback history are kept, as is audio in use or downloading.';

  @override
  String get settingsCacheLocationHelp =>
      'Existing caches are moved and originals deleted after verification. Audio in use or downloading is moved when released. Custom locations use a FlutifyCache folder inside the selected directory.';

  @override
  String settingsCacheMigrated(int files, int deferred, int failed) {
    return 'Moved $files files; $deferred in use; $failed unsuccessful';
  }

  @override
  String settingsCacheCleared(String size, int deferred, int failed) {
    return 'Freed $size; $deferred in use; $failed unsuccessful';
  }

  @override
  String get settingsCacheLocationInvalid =>
      'The directory is not writable or the path is invalid. Choose a local directory the app can access.';

  @override
  String get settingsCacheLocationSaved => 'Cache location updated';

  @override
  String get settingsCacheLocationHint => 'Absolute directory path';

  @override
  String get settingsCacheChooseDirectory => 'Choose folder';

  @override
  String get settingsCachePickerFailed =>
      'Couldn\'t open the folder picker. Try again or enter a path.';

  @override
  String get settingsGatewayAutomatic => 'Switch gateway automatically';

  @override
  String get settingsGatewayAutomaticHelp =>
      'Checks the exit country/region through Cloudflare on launch, network changes, resume and every 2 minutes, using your current proxy settings. If a check fails, the current route stays.';

  @override
  String get settingsGatewayDirectCountries =>
      'Countries/regions allowed to connect directly';

  @override
  String get settingsGatewayDirectCountriesHelp =>
      'Optional two-letter codes separated by commas or spaces. Empty: only CN uses the gateway and the rest connect directly. Filled: only listed countries/regions connect directly and the rest use the gateway.';

  @override
  String get settingsGatewayCountriesInvalid =>
      'Use two-letter country/region codes, for example US, JP, HK.';

  @override
  String get settingsGatewayLookupFailed =>
      'Country/region lookup failed; keeping the current route.';

  @override
  String get settingsGatewayCountryPending =>
      'Waiting for the network\'s country/region; keeping the current route.';

  @override
  String settingsGatewayCountryStatus(String country, String route) {
    return 'Network country/region: $country · $route';
  }

  @override
  String get settingsGatewayRouteProxy => 'Gateway enabled';

  @override
  String get settingsGatewayRouteDirect => 'Direct connection';

  @override
  String get settingsGatewayRecheck => 'Check country/region again';

  @override
  String get lyricsTranslate => 'Show translation';

  @override
  String get lyricsCancelTranslation => 'Hide translation';

  @override
  String get lyricsTranslationFailed =>
      'Could not find translations. Tap to retry';

  @override
  String get lyricsTranslating => 'Finding translations · Tap to cancel';

  @override
  String get settingsLyricsAutoTranslate => 'Translate lyrics automatically';

  @override
  String get settingsLyricsAutoTranslateSubtitle =>
      'Find existing translations by song title and artist: QQ Music, then NetEase, and finally LRCLIB when fallback is on. A more complete result is used only if it keeps every line already translated. Chinese script follows the interface.';

  @override
  String get settingsLyricsExcludeInterface => 'Skip the interface language';

  @override
  String get settingsLyricsExcluded => 'Other languages to skip';

  @override
  String get settingsLyricsExcludedHint =>
      'Comma-separated: en, ja, zh-Hans (Simplified), zh-Hant (Traditional); zh excludes both. Leave empty to clear.';

  @override
  String get settingsLyricsExcludedInvalid =>
      'Enter language codes, e.g. en, ja, zh-Hans, zh-Hant';

  @override
  String get settingsCanvas => 'Spotify Canvas';

  @override
  String get settingsCanvasSubtitle =>
      'Show official looping artwork during playback. Use still artwork when unavailable or when reduced motion is enabled.';

  @override
  String get settingsAppleMusicArtist => 'Apple Music artist videos';

  @override
  String get settingsAppleMusicArtistSubtitle =>
      'Play Apple Music artist videos when available; otherwise keep the original Spotify artist photo. Sends the artist name to Apple.';

  @override
  String get settingsLanguageZhHant => '繁體中文';

  @override
  String get lyricsTranslationUnavailable => 'No translation in this language';

  @override
  String get settingsLanguageJa => '日本語';

  @override
  String get homeRefresh => 'Refresh home';

  @override
  String get homeRefreshFailed =>
      'Could not refresh. Check your connection and try again.';

  @override
  String get loginTitle => 'Log in to Spotify';

  @override
  String get loginSubtitle =>
      'Log in once on Spotify’s official page.\nThe remaining authorization steps finish automatically.';

  @override
  String get loginTermsNotice =>
      'Logging in as an official client does not comply with Spotify’s terms of service. Consider using a secondary account.';

  @override
  String get loginPasswordPrivate => 'Flutify does not access your password';

  @override
  String loginSignedInAs(String name) {
    return 'Logged in as $name';
  }

  @override
  String get loginChooseSubtitle =>
      'Pick one way to log in.\nTo switch, log out and pick the other';

  @override
  String get loginWebTitle => 'Web API';

  @override
  String get loginWebDescription =>
      'Logs in to the Spotify web player. Full tracks play on this device.';

  @override
  String get loginWebDescriptionNoDrm =>
      'Logs in to the Spotify web player. Library and Connect work, but this OS lacks Widevine so web mode cannot play encrypted tracks.';

  @override
  String get loginDesktopTitle => 'Desktop API';

  @override
  String get loginDesktopDescription =>
      'No web login needed. Library, playlists, queue, Connect, and native full-track playback via PlayPlay all work on this device.';

  @override
  String get loginDesktopBrowser => 'Browser';

  @override
  String get loginDesktopQr => 'QR code';

  @override
  String get loginDesktopWaitingTitle => 'Finish logging in in your browser';

  @override
  String get loginDesktopWaitingMessage =>
      'This page continues by itself once you’re done.';

  @override
  String get loginDesktopOpenAgain => 'Open the browser again';

  @override
  String get loginDesktopNotFinished =>
      'Login wasn’t finished. You can try again';

  @override
  String get tvBackAgain => 'Press Back again to leave';

  @override
  String get tvOpen => 'Open';

  @override
  String get tvMore => 'More';

  @override
  String get tvRefresh => 'Refresh';

  @override
  String get tvSaved => 'In Your Library';

  @override
  String get tvUnfollow => 'Unfollow';

  @override
  String get tvShufflePlay => 'Shuffle play';

  @override
  String get tvRemoveFromPlaylist => 'Remove from this playlist';

  @override
  String get tvHoldForMore => 'Hold OK on a song for more';

  @override
  String get tvShareHint => 'Scan it with your phone to open or share it there';

  @override
  String get tvDownloadSong => 'Download this song';

  @override
  String get tvDownloadLyrics => 'Download lyrics';

  @override
  String get tvMoveFirst => 'Move to the top';

  @override
  String get tvMoveUp => 'Move up';

  @override
  String get tvMoveDown => 'Move down';

  @override
  String get tvPlayWhole => 'Play the full song';

  @override
  String get tvLoginWebHere => 'Log in on this TV (web)';

  @override
  String get tvLoginDesktopHere => 'Log in on this TV (Desktop)';

  @override
  String get tvLoginNewCode => 'New code';

  @override
  String get tvPairStepScan =>
      'Scan this code with your phone, or open spotify.com/pair in a browser';

  @override
  String get tvPairStepConfirm =>
      'Log in to Spotify and check that the code matches this one';

  @override
  String get tvPairNote =>
      'The phone doesn’t need Flutify. The TV logs in by itself once you confirm.';

  @override
  String get tvLyricsSourceOrderSubtitle =>
      'Press OK on a source to move it; sources higher up are tried first. Original lyrics and Chinese translations are both looked up across the sources in this order.';

  @override
  String tvUpdateAvailable(String version) {
    return '$version is available under Settings → App info';
  }

  @override
  String get tvLowPerformance => 'Low performance mode';

  @override
  String get tvLowPerformanceSubtitle =>
      'Turns off animations, moving covers and word-by-word lyrics and uses smaller pictures, so the remote responds faster';

  @override
  String get tvLowPerformanceAutoOn => 'Automatic (on)';

  @override
  String get tvLowPerformanceAutoOff => 'Automatic (off)';

  @override
  String get tvLowPerformanceOn => 'On';

  @override
  String get tvLoginTitle => 'Log in with your phone';

  @override
  String get tvLoginDescription =>
      'Scan a code to bring the login from Flutify on your phone to the TV. No typing with the remote.';

  @override
  String get tvLoginAction => 'Scan a code';

  @override
  String get tvLoginDesktopPair => 'Pair with your phone';

  @override
  String get tvLoginStepScan =>
      'Connect the phone to the same Wi-Fi as the TV and scan this code with its camera';

  @override
  String get tvLoginStepOpen => 'Tap “Open Flutify” on the page that opens';

  @override
  String get tvLoginStepConfirm =>
      'When the phone shows the same number as here, tap “Log in the TV”';

  @override
  String get tvLoginNeeds =>
      'The phone needs Flutify for Android, logged in with Web API.';

  @override
  String get tvLoginNoNetwork =>
      'The TV is not connected to your home network yet. Connect it and try again.';

  @override
  String get tvLoginPageTitle => 'Log in to Flutify on the TV';

  @override
  String get tvLoginPageBody =>
      'Tap the button below to log in the TV with Flutify on this phone.';

  @override
  String get tvLoginPageOpen => 'Open Flutify';

  @override
  String get tvLoginPageOtherBrowser =>
      'If nothing happens, open the menu in the corner and choose to open this page in your browser.';

  @override
  String get tvLoginConfirmTitle => 'Log in the TV?';

  @override
  String tvLoginConfirmMessage(String code, String address) {
    return 'The TV should show $code. This sends the Spotify login of this phone to the TV ($address), which can then use your account.';
  }

  @override
  String get tvLoginConfirmAction => 'Log in the TV';

  @override
  String get tvLoginSent => 'Sent to the TV';

  @override
  String get tvLoginNotSent =>
      'Could not reach the TV. Check that the phone and the TV are on the same Wi-Fi and that the TV still shows the QR code.';

  @override
  String get tvLoginNeedsWeb =>
      'This phone is logged in with Desktop API, which can’t log in a TV. Switch to Web API and scan again.';

  @override
  String get accountModeWeb => 'Logged in with the Web API';

  @override
  String get accountModeDesktop => 'Logged in with the Desktop API';

  @override
  String get accountModeDesktopPlayback =>
      'Playback and your library use this login. Nothing else needs authorizing.';

  @override
  String get playbackErrorDesktopSession =>
      'With a Desktop API login, encrypted songs can’t play on this device. A Web login can play them';

  @override
  String get loginSwitchToWebMessage =>
      'Switching to a Web login logs you out of the Desktop API first.';

  @override
  String get loginPlaybackReady => 'Full-track playback is ready';

  @override
  String get loginBack => 'Back';

  @override
  String get loginFailed => 'Login failed';

  @override
  String get webLoginTitle => 'Full-track playback: Web login';

  @override
  String get webLoginCardTitle => 'Full-track playback (Web login)';

  @override
  String get webLoginReady => 'Ready to play full tracks';

  @override
  String get webLoginRequired => 'Log in once to enable full-track playback';

  @override
  String get webLoginConsentHint =>
      'If the page asks for confirmation, select Agree to finish authorization. The other steps have completed automatically.';

  @override
  String get webLoginPreparing => 'Preparing playback credentials…';

  @override
  String get webLoginAuthorizing => 'Completing account authorization…';

  @override
  String get webLoginFinishing => 'Finishing login…';

  @override
  String get webLoginBackgroundHint =>
      'You are logged in. The remaining steps will finish automatically.';

  @override
  String get webLoginSocialHint =>
      'Registered with Google or Apple? Log in here with your email and password. If you have no password, set one with “Forgot password” on Spotify’s website.';

  @override
  String webLoginOldWebViewHint(String version) {
    return 'The system WebView is old (Chrome $version), so login pages from Apple and other providers may not work. Set a Spotify password in your browser first (if you hid your email with Apple, use the address Apple created), then log in here with your email and password. Or update “Android System WebView” in your app store and try again.';
  }

  @override
  String get webLoginSignUp => 'Sign up for Spotify';

  @override
  String get webLoginBrowserFailed =>
      'Couldn’t open the Spotify page. Check your connection and try again.';

  @override
  String get webLoginSetPassword => 'Set password';

  @override
  String get manualLoginEntry => 'Manual login';

  @override
  String get manualLoginTitle => 'Manual login';

  @override
  String get manualLoginIntro =>
      'If the login page won\'t load or gets stuck (for example, a car head unit with an outdated WebView), log in to open.spotify.com in a browser that works, then copy the cookie named sp_dc here. A browser on a computer or a phone both work.';

  @override
  String get manualLoginSteps =>
      'Chrome / Edge on a computer: after signing in to open.spotify.com, press F12, open Application → Cookies → https://open.spotify.com, find sp_dc and copy its value. You can also paste the whole cookie string and sp_dc will be picked out.';

  @override
  String get manualLoginWarning =>
      'sp_dc is your signed-in session. Paste it only here and never send it to anyone. Signing out in that browser may invalidate it.';

  @override
  String get manualLoginSpDcLabel => 'sp_dc';

  @override
  String get manualLoginSpDcHint =>
      'Paste the sp_dc value or the whole cookie string';

  @override
  String get manualLoginUaLabel => 'User-Agent (optional)';

  @override
  String get manualLoginUaHint =>
      'Run navigator.userAgent in that browser\'s console and copy the result; leave empty to use the built-in one';

  @override
  String get manualLoginSubmit => 'Log in';

  @override
  String get manualLoginInvalidSpDc =>
      'No valid sp_dc found. Please check what you pasted.';

  @override
  String get manualLoginInvalidUa =>
      'The User-Agent must be a single line of ASCII text';

  @override
  String get manualLoginRejected =>
      'Spotify rejected this sp_dc. It may have expired or been signed out; please copy it again from the browser.';

  @override
  String manualLoginFailed(String detail) {
    return 'Login didn\'t finish: $detail';
  }

  @override
  String get webLoginPopupTitle => 'Log in';

  @override
  String get loginBrowserFallback =>
      'Could not open the browser. The login link was copied; paste it into your browser.';

  @override
  String get loginBrowserTitle => 'Finish logging in with your browser';

  @override
  String get loginBrowserSubtitle =>
      'This page will continue automatically after you log in and approve access.';

  @override
  String get loginReopen => 'Reopen';

  @override
  String get loginLinkCopied => 'Login link copied';

  @override
  String get loginCopyLink => 'Copy link';

  @override
  String get updatesTitle => 'Software updates';

  @override
  String get updatesChannel => 'Update channel';

  @override
  String get updatesChannelHint =>
      'You only ever move to a higher build number. Switching channels never downgrades.';

  @override
  String get updatesChannelRelease => 'Release (stable)';

  @override
  String get updatesChannelBeta => 'Beta';

  @override
  String get updatesChannelSelfTest => 'Self-test (developers only)';

  @override
  String get updatesSelfTestWarningTitle => 'Switch to self-test builds?';

  @override
  String get updatesSelfTestWarning =>
      'Self-test builds are generated automatically for every commit and are completely unverified. They may fail to start, lose data or corrupt settings, so don\'t use them day to day. Versions only move forward: after installing one, you can\'t return to a release until a release with a higher build number is published.';

  @override
  String get updatesSelfTestConfirm => 'I am a developer, switch anyway';

  @override
  String updatesBuild(int build) {
    return 'build $build';
  }

  @override
  String get updatesMode => 'Update preference';

  @override
  String get updatesManual => 'Manual update';

  @override
  String get updatesAutomatic => 'Download automatically';

  @override
  String get updatesDisabled => 'Do not check';

  @override
  String get updatesHint =>
      'Check for new versions automatically. Automatic mode downloads in the background and waits for your confirmation to install, without interrupting playback.';

  @override
  String get updatesCheck => 'Check for updates';

  @override
  String get updatesChecking => 'Checking for updates…';

  @override
  String get updatesCurrent => 'Current version';

  @override
  String get updatesUpToDate => 'You are up to date';

  @override
  String get updatesAvailable => 'New version available';

  @override
  String get updatesNotes => 'Release notes';

  @override
  String get updatesNoNotes => 'No release notes were provided.';

  @override
  String get updatesDownload => 'Download update';

  @override
  String get updatesDownloading => 'Downloading and verifying…';

  @override
  String get updatesReady => 'Update ready';

  @override
  String get updatesReadyHint =>
      'The update has been downloaded and verified. Installing closes the app; you can also continue later in Settings.';

  @override
  String get updatesAndroidHint =>
      'The APK has been downloaded and verified. Confirm to open the system installer.';

  @override
  String get updatesInstall => 'Restart and install';

  @override
  String get updatesInstallApk => 'Install APK';

  @override
  String get updatesInstalling => 'Preparing installation…';

  @override
  String get updatesSkip => 'Skip this version';

  @override
  String get updatesLater => 'Later';

  @override
  String get updatesPage => 'Manual update · Release page';

  @override
  String get updatesFailed => 'Update failed. Retry or visit the release page.';

  @override
  String get updatesPermission =>
      'Allow Flutify to install unknown apps, then return and tap “Install APK” again.';

  @override
  String get updatesUnsupported =>
      'In-app installation is unavailable on this platform. Use the release page to update manually.';

  @override
  String get updatesDetails => 'View update';

  @override
  String get webLoginRegionChecking => 'Checking network region…';

  @override
  String get webLoginRegionCheckingHint =>
      'Confirming where your network exits before the login page loads, so login doesn\'t fail in an unsupported region.';

  @override
  String get webLoginRegionBlockedTitle =>
      'Your network exits in mainland China';

  @override
  String get webLoginRegionBlockedBody =>
      'Spotify isn\'t available in mainland China, so logging in will likely fail or be restricted. Turn on a proxy, switch to an overseas node, then check again.';

  @override
  String get webLoginRegionRecheck => 'Check again';

  @override
  String get webLoginRegionForceSkip => 'Skip anyway';

  @override
  String get webLoginRegionSkipThisRun => 'Skip checks until next launch';

  @override
  String get settingsAnimDebugSection => 'Animation debugging (temporary)';

  @override
  String get settingsAnimDebugFooter =>
      'Applies to this run only and resets on restart. Use it to find what drops frames: turn items off one by one and see which makes it smooth.';

  @override
  String get settingsAnimDebugResetAll => 'Restore all';

  @override
  String get settingsAnimDebugAllMotion => 'Turn off all transition animations';

  @override
  String get settingsAnimDebugAllMotionSubtitle =>
      'Same as the system “remove animations”: UI transitions and the flowing background stop';

  @override
  String get settingsAnimDebugLyricsLine =>
      'Turn off lyric line focus animation';

  @override
  String get settingsAnimDebugLyricsLineSubtitle =>
      'Scale, blur and opacity changes switch instantly instead of easing';

  @override
  String get settingsAnimDebugLyricsScroll =>
      'Turn off lyric line-change scrolling';

  @override
  String get settingsAnimDebugLyricsScrollSubtitle =>
      'The list jumps straight to position when the line changes, with no movement transition';

  @override
  String get settingsAnimDebugLyricsMask => 'Turn off lyric edge fade mask';

  @override
  String get settingsAnimDebugLyricsMaskSubtitle =>
      'Removes the full-area offscreen mask used to fade the top and bottom edges';

  @override
  String get settingsAnimDebugGlass => 'Turn off glass background blur';

  @override
  String get settingsAnimDebugGlassSubtitle =>
      'Glass cards and buttons stop blurring what\'s behind them every frame';

  @override
  String get settingsAnimDebugBackground => 'Turn off flowing background';

  @override
  String get settingsAnimDebugBackgroundSubtitle =>
      'The lyrics background stays on a still frame';

  @override
  String get settingsExternalLyricsSection => 'Car & status bar lyrics';

  @override
  String get settingsEqualizer => 'Equalizer';

  @override
  String get settingsEqualizerSubtitle =>
      'Adjusts how loud each frequency range is. Only affects what this device plays.';

  @override
  String get settingsEqualizerPreset => 'Preset';

  @override
  String get settingsEqualizerReset => 'Reset to zero';

  @override
  String equalizerBand(int frequency) {
    return '$frequency hertz';
  }

  @override
  String get equalizerFlat => 'Flat';

  @override
  String get equalizerBassBoost => 'Bass booster';

  @override
  String get equalizerBassReducer => 'Bass reducer';

  @override
  String get equalizerTrebleBoost => 'Treble booster';

  @override
  String get equalizerTrebleReducer => 'Treble reducer';

  @override
  String get equalizerVocal => 'Vocal';

  @override
  String get equalizerPop => 'Pop';

  @override
  String get equalizerRock => 'Rock';

  @override
  String get equalizerHipHop => 'Hip-hop';

  @override
  String get equalizerElectronic => 'Electronic';

  @override
  String get equalizerJazz => 'Jazz';

  @override
  String get equalizerClassical => 'Classical';

  @override
  String get equalizerAcoustic => 'Acoustic';

  @override
  String get equalizerCustom => 'Custom';

  @override
  String get settingsBluetoothLyrics => 'Bluetooth lyrics';

  @override
  String get settingsBluetoothLyricsSubtitle =>
      'While a Bluetooth audio device is connected, the media title shows the current lyric line and artist/album show \"Song - Artist\", so car displays show lyrics line by line';

  @override
  String get bluetoothLyricsOff => 'Off';

  @override
  String get bluetoothLyricsCar => 'Car devices';

  @override
  String get bluetoothLyricsAll => 'All devices';

  @override
  String get settingsBluetoothLyricsTranslation => 'Include translation';

  @override
  String get settingsBluetoothLyricsTranslationSubtitle =>
      'When a translation exists, the title shows \"Original / Translation\"';

  @override
  String get settingsBluetoothPermission => 'Allow Bluetooth device detection';

  @override
  String get settingsBluetoothPermissionSubtitle =>
      'Detecting car devices needs the \"Nearby devices\" permission';

  @override
  String get settingsBluetoothPermissionGrant => 'Allow';

  @override
  String get settingsBluetoothDevices => 'Connected Bluetooth devices';

  @override
  String get settingsBluetoothDevicesEmpty =>
      'No Bluetooth audio device connected';

  @override
  String get bluetoothDeviceUnnamed => 'Unnamed device';

  @override
  String get bluetoothDeviceCar =>
      'Recognized as a car device; lyrics shown automatically';

  @override
  String get bluetoothDeviceAll =>
      'Lyrics shown automatically in all-devices mode';

  @override
  String get bluetoothDeviceManual => 'Also show lyrics on this device';

  @override
  String get settingsFlymeLyrics => 'Flyme status bar lyrics';

  @override
  String get settingsFlymeLyricsSubtitle =>
      'Show the current lyric line in the Meizu Flyme status bar while playing';

  @override
  String get settingsLiveLyrics => 'Live lyrics notification';

  @override
  String get settingsLiveLyricsSubtitle =>
      'Shows the line being sung in the status bar and on the lock screen while playing. Adds one more notification.';

  @override
  String get settingsLiveLyricsBlocked => 'Not allowed yet';

  @override
  String get settingsLiveLyricsBlockedSubtitle =>
      'Allow notifications and live notifications for Flutify in system settings.';

  @override
  String get settingsLockScreenLyricsSection => 'Lock Screen lyrics';

  @override
  String get settingsIslandLyrics => 'Lock Screen and Dynamic Island lyrics';

  @override
  String get settingsIslandLyricsSubtitle =>
      'Shows the line being sung on the Lock Screen and in the Dynamic Island. Start playing with the app open. If iOS stops taking updates after a long time in the background, only the song is shown.';

  @override
  String get settingsIslandLyricsBlockedSubtitle =>
      'Allow Live Activities for Flutify in Settings.';

  @override
  String get settingsIslandLyricsTransparent => 'Clear Lock Screen card';

  @override
  String get settingsIslandLyricsTransparentSubtitle =>
      'Lets the wallpaper through. Text can be hard to read on a bright or busy one.';

  @override
  String get settingsIslandLyricsProgress =>
      'Progress bar on the Lock Screen card';

  @override
  String get settingsIslandLyricsProgressSubtitle =>
      'Turning it off also hides it in the expanded Dynamic Island';

  @override
  String get liveLyricsChannel => 'Live lyrics';

  @override
  String get audioOutputTitle => 'Audio output on this device';

  @override
  String get audioOutputSystemDefault => 'System default';

  @override
  String get audioOutputSelected => 'Playing here';

  @override
  String get audioOutputSystemSwitcher => 'Choose output device';

  @override
  String get audioOutputSystemSwitcherSubtitle =>
      'Open the system output panel: phone speaker, Bluetooth, wired headphones';

  @override
  String get audioOutputSystemUnavailable =>
      'This system has no output switcher';

  @override
  String get audioOutputWebViewNote =>
      'Playing through the browser engine; switching is not supported yet, using the system default';

  @override
  String playbackEngineCurrent(String engine) {
    return 'Playback engine: $engine';
  }

  @override
  String get playbackEngineLocal => 'Local player';

  @override
  String get playbackEngineWebView => 'WebView (browser engine)';

  @override
  String get playbackEngineAndroid => 'Android native';

  @override
  String get backupTitle => 'Playlist backup';

  @override
  String get backupFooter =>
      'Browse each account\'s liked songs and playlists, and import any selection into this account.';

  @override
  String get backupUnsyncedTitle => 'Sync local playlists to Spotify';

  @override
  String backupUnsyncedSubtitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count playlists exist only on this device and are not in your account library yet',
      one:
          '1 playlist exists only on this device and is not in your account library yet',
    );
    return '$_temp0';
  }

  @override
  String get backupEnable => 'Enable playlist backup';

  @override
  String get backupEnableSubtitle =>
      'Back up this device\'s account automatically, or other accounts through a separate WebView';

  @override
  String get backupAutoCurrent => 'Auto-back up this account';

  @override
  String get backupAutoCurrentSubtitle =>
      'Save changes right away instead of waiting for the next scheduled backup';

  @override
  String get backupInterval => 'Backup frequency';

  @override
  String get backupIntervalSubtitle =>
      'At least 20 minutes, to avoid server rate limits';

  @override
  String backupIntervalMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String backupIntervalHours(int hours) {
    return '$hours h';
  }

  @override
  String backupIntervalDays(int days) {
    return '$days d';
  }

  @override
  String get backupAddAccount => 'Add an account to sync';

  @override
  String get backupAddAccountSubtitle =>
      'Log in to open.spotify.com in a separate WebView to read its saved playlists';

  @override
  String get backupSyncToAccount => 'Sync backed-up playlists to this account';

  @override
  String get backupSyncToAccountSubtitle =>
      'Merge liked songs from the checked accounts into this one and sync their playlists';

  @override
  String get backupNow => 'Back up all accounts now';

  @override
  String get backupNowSubtitle =>
      'Fetch the latest saved items from every account and store them locally';

  @override
  String backupAccountAdded(String title, String liked, String playlists) {
    return 'Backed up \"$title\" ($liked, $playlists)';
  }

  @override
  String backupAccountAddFailed(String error) {
    return 'Couldn\'t add the backup account: $error';
  }

  @override
  String backupSynced(String playlists, String liked) {
    return 'Synced $playlists and merged $liked';
  }

  @override
  String backupImporting(String playlists) {
    return 'Importing $playlists in the background…';
  }

  @override
  String backupImported(String playlists, String liked) {
    return 'Imported $playlists and merged $liked';
  }

  @override
  String get backupSavedAll => 'Saved playlists from all accounts';

  @override
  String backupSelectedHeader(int selected, int total) {
    return 'Saved playlists ($selected of $total selected)';
  }

  @override
  String backupImportSelected(int count) {
    return 'Import selected ($count)';
  }

  @override
  String get backupBadgePrevious => 'Previously logged in';

  @override
  String get backupBadgeExternal => 'External backup account';

  @override
  String get backupBadgeCurrent => 'This account';

  @override
  String get backupFromThisAccount => 'From this account';

  @override
  String get backupPublic => 'Public';

  @override
  String get backupNotPublic => 'Not public';

  @override
  String get backupPublicHint => 'Opens without logging in';

  @override
  String get backupNotPublicHint => 'Can\'t be opened without logging in';

  @override
  String backupTracksNotSaved(String songs) {
    return '$songs (not saved)';
  }

  @override
  String backupAccountTitle(String title, String badge) {
    return '$title ($badge)';
  }

  @override
  String backupAccountSubtitle(String liked, String playlists) {
    return '$liked · $playlists saved';
  }

  @override
  String get backupIncludeInSync => 'Include in sync';

  @override
  String get backupRemoveAccount => 'Remove this backup account';

  @override
  String get backupExitMultiSelect => 'Exit multi-select';

  @override
  String get backupPickTracksImport => 'Pick songs to import';

  @override
  String get backupPickTracks => 'Pick songs to save';

  @override
  String backupDialogImportTitle(String name) {
    return 'Pick songs to import · $name';
  }

  @override
  String backupDialogPickTitle(String name) {
    return 'Pick songs to save · $name';
  }

  @override
  String get backupDeselectAll => 'Deselect all';

  @override
  String backupSelectedCount(int selected, int total) {
    return '$selected of $total selected';
  }

  @override
  String backupImportedAsPlaylist(String songs, String name) {
    return 'Imported $songs as the playlist \"$name\"';
  }

  @override
  String backupImportAsPlaylist(int count) {
    return 'Import as playlist ($count)';
  }

  @override
  String get backupImportAsPlaylistShort => 'Import as playlist';

  @override
  String backupLikedMerged(String songs, int added) {
    return 'Merged $songs into Liked Songs ($added new)';
  }

  @override
  String backupLikedSaved(String songs, int added) {
    return 'Saved $songs ($added new)';
  }

  @override
  String backupMergeLiked(int count) {
    return 'Merge into Liked Songs ($count)';
  }

  @override
  String get backupMergeLikedShort => 'Merge into Liked Songs';

  @override
  String backupSaveSelected(int count) {
    return 'Save selected ($count)';
  }

  @override
  String get backupLoginTitle => 'Log in to the Spotify account to back up';

  @override
  String get playlistSyncTitle => 'Sync playlists to Spotify';

  @override
  String get playlistSyncIntro =>
      'In older versions, playlists you saved, created or imported from a backup stayed on this device, so the official app and web player could not see them. Selected playlists are written to your account: other people\'s playlists are added to your library, and your own are recreated under the same name.';

  @override
  String playlistSyncDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Done: $count playlists synced to your account.',
      one: 'Done: 1 playlist synced to your account.',
    );
    return '$_temp0';
  }

  @override
  String playlistSyncPartial(int done, int failed) {
    return 'Done: $done synced, $failed failed. You can retry the failed ones.';
  }

  @override
  String get playlistSyncAllDone =>
      'All playlists are already synced to Spotify.';

  @override
  String get playlistSyncRunning => 'Syncing — please keep this page open…';

  @override
  String playlistSyncSelected(int count) {
    return '$count selected';
  }

  @override
  String get playlistSyncStart => 'Start sync';

  @override
  String playlistSyncCreate(String songs) {
    return 'Create in your account ($songs)';
  }

  @override
  String get playlistSyncAdd => 'Add to library';

  @override
  String get playlistSyncStateRunning => 'Syncing…';

  @override
  String get playlistSyncStateDone => 'Synced';

  @override
  String playlistSyncStateFailed(String error) {
    return 'Failed: $error';
  }

  @override
  String playlistSyncPromptTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count playlists are not synced to Spotify',
      one: '1 playlist is not synced to Spotify',
    );
    return '$_temp0';
  }

  @override
  String get playlistSyncPromptBody =>
      'In older versions, playlists you saved, created or imported from a backup stayed on this device, so the official app and web player could not see them. Saving and unsaving now sync to your account, and you can sync the leftover playlists now.\n\nYou can also find this later in Settings → Storage & backup → Playlist backup.';

  @override
  String get playlistSyncPromptLater => 'Not now';

  @override
  String get playlistSyncPromptGo => 'Sync now';

  @override
  String get playerCanvasPlay => 'Play Canvas';

  @override
  String get playerCanvasStop => 'Stop Canvas';

  @override
  String playlistCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count playlists',
      one: '1 playlist',
    );
    return '$_temp0';
  }

  @override
  String likedSongCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count liked songs',
      one: '1 liked song',
    );
    return '$_temp0';
  }

  @override
  String get authErrorSessionInvalidated =>
      'Your login is no longer valid. Please log in again.';

  @override
  String get authErrorSessionExpired =>
      'Your login has expired. Please log in again.';

  @override
  String get authErrorNetwork =>
      'Can\'t reach Spotify. Check your network or proxy.';

  @override
  String authErrorFailed(String detail) {
    return 'Login failed: $detail';
  }

  @override
  String webLoginSaveSessionFailed(String detail) {
    return 'Couldn\'t save the web session: $detail';
  }

  @override
  String get webLoginSessionRejected =>
      'Spotify rejected this login (HTTP 401). Try again; if it keeps happening, your proxy or VPN exit is probably blocked.';

  @override
  String webLoginTlsIntercepted(String detail) {
    return 'TLS certificate verification failed, so Spotify can\'t be reached ($detail). If a proxy or security software is intercepting HTTPS, give it a public certificate or turn it off.';
  }

  @override
  String webLoginTokenPending(String detail) {
    return 'Couldn\'t get the web token yet ($detail). Retrying automatically.';
  }

  @override
  String get webLoginPageBlank =>
      'The login page didn\'t show up. Try again, or use “Manual login” in the top corner.';

  @override
  String get webLoginPreparationFailed =>
      'Couldn\'t clear WebView cookies. Please try again.';

  @override
  String get radioFailed => 'Couldn\'t start the song radio. Try again later.';

  @override
  String startupFailed(String stage) {
    return 'Startup failed: $stage';
  }

  @override
  String startupTimeout(String stage) {
    return '$stage is taking too long. The app keeps trying and will open on its own when it finishes.';
  }

  @override
  String get startupCopyHint =>
      'Copy the diagnostics and report them, then close and reopen the app.';

  @override
  String get startupCopyDiagnostics => 'Copy diagnostics';

  @override
  String get startupRestart => 'Restart';

  @override
  String get startupRestartHint =>
      'Tap Restart to try again. If it still fails, copy the diagnostics and report them.';

  @override
  String get hyperGlassPresetLarge => 'Large card';

  @override
  String get hyperGlassPresetPurple => 'Purple tint';

  @override
  String get hyperGlassPresetBlue => 'Blue tint';

  @override
  String get hyperGlassPresetBionic => 'Bionic glass';

  @override
  String hyperGlassPreviewHint(String name) {
    return '$name · Press and hold to feel the refraction highlight';
  }

  @override
  String get libraryErrorNotSignedIn =>
      'Not logged in, so nothing can be synced to your Spotify account.';

  @override
  String libraryErrorRead(String detail) {
    return 'Couldn\'t read your library: $detail';
  }

  @override
  String libraryErrorWrite(String detail) {
    return 'Sync failed: $detail';
  }

  @override
  String libraryErrorBadResponse(String detail) {
    return 'Spotify returned unexpected data: $detail';
  }

  @override
  String libraryErrorPartial(String detail) {
    return 'The playlist was created, but adding its songs failed: $detail';
  }

  @override
  String libraryErrorSaveToLibrary(String detail) {
    return 'Adding to your library failed: $detail';
  }

  @override
  String libraryErrorCreatePlaylist(String detail) {
    return 'Creating the playlist failed: $detail';
  }

  @override
  String libraryErrorAddNewToLibrary(String detail) {
    return 'The playlist was created, but adding it to your library failed: $detail';
  }

  @override
  String backupFailed(String detail) {
    return 'Backup failed: $detail';
  }

  @override
  String backupAccountFailed(String title, String detail) {
    return 'Couldn\'t back up \"$title\": $detail';
  }

  @override
  String get creditsFailed => 'Couldn\'t load the credits. Please try again.';

  @override
  String get lyricsShowTranslation => 'Translation';

  @override
  String get lyricsShowPronunciation => 'Pronunciation';

  @override
  String get lyricsOptions => 'Lyrics Options';

  @override
  String get lyricsSource => 'Lyrics Source';

  @override
  String get lyricsSourceAuto => 'Automatic';

  @override
  String get lyricsSourceAutoSubtitle => 'Follows the priority in Settings';

  @override
  String get lyricsSourceSyllable => 'Word-synced';

  @override
  String get lyricsSourceLine => 'Line-synced';

  @override
  String get lyricsSourceUnsynced => 'Not synced';

  @override
  String get lyricsSourceNone => 'No lyrics for this song';

  @override
  String get lyricsSourceFailed => 'Couldn’t check';

  @override
  String get lyricsSourceInUse => 'In use';

  @override
  String get lyricsRichFeatureTitle => 'Apple Music rich & progressive lyrics';

  @override
  String get lyricsRichFeatureSubtitle =>
      'Opt in to progressive syllable sweep, spring lift, duet alignment, background vocals, and multi-source rich lyrics; turn off for classic lyrics';

  @override
  String get lyricsKaraokeTitle => 'Word-by-word karaoke & rich motion';

  @override
  String get lyricsKaraokeSubtitle =>
      'Enable feathered syllable sweep, spring lift, duet alignment, and background vocals; turn off for line-by-line display';

  @override
  String get lyricsParticlesTitle => 'Word-by-word particles';

  @override
  String get lyricsParticlesSubtitle =>
      'Particles form the letters where the song is right now. Only for word-by-word lyrics';

  @override
  String get lyricsParticlesOff => 'Off';

  @override
  String get lyricsParticlesKind => 'Kind of particle';

  @override
  String get lyricsParticlesSpecks => 'Specks';

  @override
  String get lyricsParticlesSnow => 'Snow';

  @override
  String get lyricsParticlesStars => 'Stars';

  @override
  String get lyricsParticlesPetals => 'Petals';

  @override
  String get lyricsParticlesBubbles => 'Bubbles';

  @override
  String get lyricsParticlesEmbers => 'Sparks';

  @override
  String get lyricsParticlesSample => 'Sing it';

  @override
  String get lyricsPreferRichTitle => 'Prefer word-by-word rich lyrics';

  @override
  String get lyricsPreferRichSubtitle =>
      'When the first source only has line-synced lyrics, keep checking AMLL, QQ Music, NetEase, and LRCLIB for syllable timings and upgrade seamlessly';

  @override
  String get lyricsAutoPronunciationTitle => 'Show pronunciation automatically';

  @override
  String get lyricsAutoPronunciationSubtitle =>
      'Automatically display romaji or pinyin when available, and fetch missing pronunciation from QQ Music or NetEase';

  @override
  String get lyricsAmllMirrorTitle => 'AMLL TTML mirror URL';

  @override
  String get lyricsAmllMirrorHint =>
      'Default: third-party mirror amll-ttml-db.stevexmh.net, falling back to GitHub';

  @override
  String get lyricsAmllMirrorSubtitle =>
      'When empty, track IDs are sent to the third-party mirror amll-ttml-db.stevexmh.net (listed in the AMLL repository README, easier to reach from mainland China), falling back to the GitHub repository if it fails; or enter another mirror prefix or a template URL with a trackId placeholder';

  @override
  String get lyricsAmllMirrorInvalid =>
      'Enter a valid http:// or https:// URL, or leave empty to reset to default';

  @override
  String get lyricsAmllMirrorReset => 'Reset to default';

  @override
  String get settingsLyricsCacheTtl => 'Smart lyrics cache retention';

  @override
  String get settingsLyricsCacheTtlSubtitle =>
      'Cache lyrics for every song by default; delete songs not played within this period';

  @override
  String settingsLyricsCacheTtlSubtitleWithCount(int count) {
    return 'Cache lyrics per song and prune unplayed entries · $count cached';
  }

  @override
  String settingsLyricsCacheTtlDays(int days) {
    return '${days}d';
  }

  @override
  String get settingsLyricsCacheTtlNever => 'Never';

  @override
  String settingsClearLyricsCacheCount(int count) {
    return '$count cached songs — lyrics will be fetched again after clearing';
  }

  @override
  String get onboardingSkip => 'Skip';

  @override
  String get onboardingNext => 'Next';

  @override
  String get onboardingBack => 'Back';

  @override
  String get onboardingStart => 'Get started';

  @override
  String onboardingStepLabel(int current, int total) {
    return 'Step $current of $total';
  }

  @override
  String get onboardingAppearanceTitle => 'Pick a look you like';

  @override
  String get onboardingAppearanceBody =>
      'You can change the theme, material and accent colour in Settings any time. Soft-light glass is a HyperOS-style frosted glass and is still in beta.';

  @override
  String get onboardingConnectTitle => 'Spotify Connect';

  @override
  String get onboardingConnectBody =>
      'When it is on, your phones, computers and speakers on the same account can see Flutify, hand playback over and control each other.';

  @override
  String get onboardingConnectStatus => 'This device';

  @override
  String get onboardingConnectOnline =>
      'Showing in the device list on your other devices';

  @override
  String get onboardingConnectPending =>
      'Joining the device list, hang on a moment';

  @override
  String get onboardingConnectOffline =>
      'Can\'t reach Spotify right now. It will retry once you\'re online';

  @override
  String get onboardingConnectSignedOut =>
      'Once you log in, this device shows up in the device list on your other devices';

  @override
  String get onboardingConnectOff =>
      'Off. Your other devices can\'t see this one';

  @override
  String get onboardingPlaybackTitle => 'Playback';

  @override
  String get onboardingPlaybackBody =>
      'Choose the repeat mode Flutify starts with, and whether similar songs keep playing when a list ends.';

  @override
  String get onboardingLyricsTitle => 'Lyrics';

  @override
  String get onboardingLyricsBody =>
      'Apple Music rich lyrics add word-by-word highlighting and duet layouts. They are off by default, and you can turn them on here. You can also pick the lyrics alignment, size and source order.';

  @override
  String get onboardingDeviceTitle => 'On this device';

  @override
  String get onboardingDeviceBody =>
      'These are only available on this device. Skip ahead if you don\'t need them.';

  @override
  String get onboardingDoneTitle => 'You\'re all set';

  @override
  String get onboardingDoneBody =>
      'You can change any of this in Settings. To go through this guide again, open Settings, then Startup, then Getting started.';

  @override
  String get settingsOnboarding => 'Getting started';

  @override
  String get settingsOnboardingSubtitle =>
      'Go through the first-run setup guide again';

  @override
  String get superScreenTitle => 'Super lyrics';

  @override
  String get superScreenIntro =>
      'Lyrics fill the whole screen. Full screen on a computer, landscape on a phone.';

  @override
  String get superScreenOpen => 'Open super lyrics';

  @override
  String get superScreenExit => 'Close super lyrics';

  @override
  String get superScreenKeepOthers => 'Close here, keep the other displays';

  @override
  String get superScreenAdjust => 'Adjust';

  @override
  String get superScreenRotate => 'Turn your phone sideways';

  @override
  String get superScreenHelpExitRemote => 'Press back twice to leave';

  @override
  String get superScreenHelpPauseRemote => 'OK to pause';

  @override
  String get superScreenHelpSkipRemote => 'Left and right to change tracks';

  @override
  String get superScreenHelpAdjustRemote => 'Up or down to adjust';

  @override
  String get superScreenHelpExit => 'Long-press, or press back twice, to leave';

  @override
  String get superScreenHelpExitRear => 'Long-press to leave';

  @override
  String get superScreenHelpExitDesktop =>
      'Press Esc, right-click or long-press to leave';

  @override
  String get superScreenHelpPause => 'Double-tap to pause';

  @override
  String superScreenHelpPauseKeys(String keys) {
    return 'Double-click or $keys to pause';
  }

  @override
  String get superScreenHelpSkip => 'Swipe left for next, right for previous';

  @override
  String superScreenHelpSkipKeys(String keys) {
    return 'Swipe left for next, right for previous, or use $keys';
  }

  @override
  String get superScreenHelpAgain => 'Tap once to see this again in the corner';

  @override
  String get superScreenBackAgain => 'Press back again to leave';

  @override
  String get superScreenEnter => 'Start';

  @override
  String get superScreenGuideSkip => 'Don\'t show this again';

  @override
  String get superScreenReveal => 'Show words as they are sung';

  @override
  String get superScreenRevealSubtitle =>
      'Words that have not been sung yet stay hidden, and so does the next line. Only for word-by-word lyrics';

  @override
  String get superScreenShowGuide => 'Show the controls before opening';

  @override
  String get superScreenOpenApp =>
      'Play something in Flutify and the lyrics show up here';

  @override
  String get superScreenMinimal => 'Minimal';

  @override
  String get superScreenMinimalSubtitle =>
      'Only the current line, everything below is hidden';

  @override
  String get superScreenShowPrevious => 'Previous line';

  @override
  String get superScreenShowNext => 'Next line';

  @override
  String get superScreenShowTranslation => 'Translation';

  @override
  String get superScreenShowTranslationSubtitle =>
      'Turn on “Community lyric translations” in the lyrics settings first';

  @override
  String get superScreenShowCover => 'Cover';

  @override
  String get superScreenShowTitle => 'Title and artist';

  @override
  String get superScreenShowProgress => 'Progress bar';

  @override
  String get superScreenShowClock => 'Clock';

  @override
  String get superScreenFontScale => 'Text size';

  @override
  String get superScreenWeight => 'Text weight';

  @override
  String get superScreenWeightRegular => 'Regular';

  @override
  String get superScreenWeightBold => 'Bold';

  @override
  String get superScreenAlign => 'Alignment';

  @override
  String get superScreenAlignLeft => 'Left';

  @override
  String get superScreenAlignCenter => 'Center';

  @override
  String get superScreenAlignRight => 'Right';

  @override
  String get superScreenTextColor => 'Text color';

  @override
  String get superScreenTextColorWhite => 'White';

  @override
  String get superScreenTextColorCover => 'Cover';

  @override
  String get superScreenTextColorAccent => 'Accent';

  @override
  String get superScreenBackground => 'Background';

  @override
  String get superScreenBackgroundFlow => 'Flowing cover';

  @override
  String get superScreenBackgroundColor => 'Cover color';

  @override
  String get superScreenBackgroundBlack => 'Black';

  @override
  String get superScreenDim => 'Darken background';

  @override
  String get superScreenMargin => 'Margin';

  @override
  String get superScreenAnimation => 'Line change';

  @override
  String get superScreenAnimationSlide => 'Slide';

  @override
  String get superScreenAnimationScale => 'Zoom';

  @override
  String get superScreenAnimationFade => 'Fade';

  @override
  String get superScreenAnimationNone => 'None';

  @override
  String get superScreenLead => 'Lyrics timing';

  @override
  String get superScreenLeadSubtitle =>
      'Positive is earlier, negative is later';

  @override
  String get superScreenDisplays => 'Other displays';

  @override
  String get superScreenDisplaysSubtitle =>
      'Turn one on to show the lyrics there too';

  @override
  String get superScreenNoDisplays => 'No other display found';

  @override
  String superScreenDisplayNumber(int number) {
    return 'Display $number';
  }

  @override
  String get superScreenDisplayRear => 'Rear display';

  @override
  String get superScreenDisplayRefused =>
      'The system didn\'t allow this display';

  @override
  String get superScreenRearInset => 'Rear display left margin';

  @override
  String get superScreenRearInsetSubtitle => 'Keeps clear of the cameras';

  @override
  String get superScreenRearNote =>
      'Turn the rear display on before you lock the phone. If the system brings its clock back, opening Flutify shows the lyrics again.';

  @override
  String get superScreenReset => 'Reset to defaults';

  @override
  String get superScreenStop => 'Close super lyrics';

  @override
  String superScreenOnDisplay(String name) {
    return 'Super lyrics are on $name';
  }

  @override
  String get superScreenNewDisplayTitle =>
      'Start super lyrics on the new display?';

  @override
  String superScreenNewDisplayBody(String name) {
    return '$name was just connected. The lyrics fill that display, and this one stays free for other work.';
  }

  @override
  String get superScreenNewDisplayStart => 'Start';

  @override
  String get superScreenNewDisplayNever => 'Don\'t ask again';

  @override
  String get superScreenAskNewDisplay => 'Ask when a display is connected';

  @override
  String get superScreenAskNewDisplaySubtitle =>
      'Offers to start super lyrics on that display';

  @override
  String get superScreenDisplaysDesktop =>
      'The lyrics show only on the displays that are on, now and the next time, and this one stays free for other work. Leave with Esc, a right click or a long press there, or with the TV button here. Turn the switch off to use this display again.';

  @override
  String get settingsOhosSection => 'HarmonyOS only';

  @override
  String get settingsOhosFooter => 'Only what this device supports is listed.';

  @override
  String get ohosHoldingHand => 'Follow the holding hand';

  @override
  String get ohosHoldingHandSubtitle =>
      'Playback buttons move to the left when the phone is in your left hand';

  @override
  String get ohosDesktopLyrics => 'System floating lyrics';

  @override
  String get ohosDesktopLyricsSubtitle =>
      'Lyrics float above other apps. If you close them, turn this off and on again to bring them back';

  @override
  String get ohosControlCenterLyrics => 'Lyrics in the playback controls';

  @override
  String get ohosControlCenterLyricsSubtitle =>
      'Show lyrics in the system playback controls';

  @override
  String get ohosStandLyrics => 'Lyrics when stood up';

  @override
  String get ohosStandLyricsSubtitle =>
      'Stand the phone up while music plays to open super lyrics; pick it up to close them';

  @override
  String get ohosContinuation => 'Continue on another device';

  @override
  String get ohosContinuationSubtitle =>
      'Pick up from the same position on a tablet, computer or phone with the same Huawei account';

  @override
  String ohosContinued(String track) {
    return 'Continuing “$track”';
  }
}
