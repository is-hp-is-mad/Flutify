/// GraphQL Pathfinder persisted queries.
///
/// The server matches the query document by sha256Hash; the client only sends
/// the operation name, variables and hash.
/// Hashes are taken from xpui.spa of official desktop 1.3.1.234 (full list:
/// SpotifyApi/analysis-data/desktop/gql_ops_1.3.1.234.txt); if the server
/// returns PersistedQueryNotFound after a desktop update, they need to be
/// re-extracted from the new version.
class PathfinderOperation {
  final String name;
  final String sha256Hash;

  const PathfinderOperation(this.name, this.sha256Hash);

  static const canvas = PathfinderOperation(
    'canvas',
    '575138ab27cd5c1b3e54da54d0a7cc8d85485402de26340c2145f0f6bb5e7a9f',
  );

  static const home = PathfinderOperation(
    'home',
    '76243c78b0e20ecdbe41b794dec8cbe73f75e585b0a7201b8d2e84578412847a',
  );
  static const browseAll = PathfinderOperation(
    'browseAll',
    'dbd8b55e09a58afc52eab438bc228ba28fd72ac2f2148c6c26354980e4579001',
  );
  static const browsePage = PathfinderOperation(
    'browsePage',
    'f5c4e6d668f5716464a231c1cc8b22c1cbf6ad68b09929fd7de813a30581298b',
  );
  static const getAlbum = PathfinderOperation(
    'getAlbum',
    '6a74b456cd1735c9193d9e8ec8cc5184cad7ce13572210315229db3975964361',
  );
  static const queryArtistOverview = PathfinderOperation(
    'queryArtistOverview',
    '7bdc7185c219898c7a2b659cfff2f8ce066dd2d9a97f8b7c4bde92ccfec28310',
  );
  static const queryArtistDiscographyAll = PathfinderOperation(
    'queryArtistDiscographyAll',
    '5e07d323febb57b4a56a42abbf781490e58764aa45feb6e3dc0591564fc56599',
  );
  static const searchDesktop = PathfinderOperation(
    'searchDesktop',
    'db61238974d27839a136c9dc02bfdbe3fab7635f21cf85976ebff9a1ee281345',
  );
  static const decorateContextTracks = PathfinderOperation(
    'decorateContextTracks',
    '383de00240775c39a6afe0b1055dc562b2a3930894201f9762f3fc32a74971c7',
  );

  /// Playlists offered by "Add to playlist": playlists and folders the current
  /// account can edit, marking whether the given track is already in each.
  /// These two hashes come from open.spotify.com's web-player.632a438d.js
  /// (these requests use the web player identity).
  static const editablePlaylists = PathfinderOperation(
    'editablePlaylists',
    'd5c4b8096437dcc2ac9528c91dfcd299e35b747cda2f8f75d28f41f49c5092ba',
  );

  /// Adds tracks to a playlist (mutation; same document as removeFromPlaylist /
  /// moveItemsInPlaylist).
  static const addToPlaylist = PathfinderOperation(
    'addToPlaylist',
    'b907ad6b088d5bf7680fa81198996d58398c2d55dfcdf59fcc959e0be98a418a',
  );

  /// "Show credits" dialog: contributors grouped by role plus copyright sources
  /// (from open.spotify.com xpui-root-dialogs).
  static const queryTrackCreditsGroupedModal = PathfinderOperation(
    'queryTrackCreditsGroupedModal',
    '5c109593bca8ea4cb28104e178820ff035418fb4694d34d10c89cc755fe64694',
  );

  /// "Liked Songs" paging (same query as open.spotify.com; doesn't depend on
  /// username).
  static const fetchLibraryTracks = PathfinderOperation(
    'fetchLibraryTracks',
    '087278b20b743578a6262c2b0b4bcd20d879c503cc359a2285baf083ef944240',
  );

  /// Current account profile and username (same query as open.spotify.com;
  /// doesn't depend on the AP or /v1/me).
  static const profileAttributes = PathfinderOperation(
    'profileAttributes',
    '08ffb4730af3746e04a8301396f20875dbbce10c75243803091a9274eacc8ac0',
  );

  /// Adds to the library (like tracks / save albums / follow artists; same
  /// mutation as open.spotify.com).
  static const addToLibrary = PathfinderOperation(
    'addToLibrary',
    '896ebcb47815681340860d121cb5d494e157e2a78d3950385cd54e0393c67148',
  );

  /// Removes from the library (unlike / unsave / unfollow; same mutation as
  /// open.spotify.com).
  static const removeFromLibrary = PathfinderOperation(
    'removeFromLibrary',
    '896ebcb47815681340860d121cb5d494e157e2a78d3950385cd54e0393c67148',
  );

  /// Entity vertical video feed (the "Watch" entry on artist / album / playlist
  /// pages, captured from desktop web 1.3.9): variables watchFeedUri =
  /// `spotify:watch-feed:{artist|album|playlist}:<id>`, offset, limit.
  /// Only entity feeds are accepted; `discovery-feed` (#tags) is rejected by
  /// the server as the wrong type.
  static const watchFeedEntity = PathfinderOperation(
    'watchFeedEntity',
    'd1a805f815ee0c20281330317d8c00c8fce9026686a86c38bc700ccaefb9ac5c',
  );

  /// Discovery feed (the "Discover something new" #tag vertical feed, from
  /// open.spotify.com dwp-watch-feed-view-container).
  static const watchFeedView = PathfinderOperation(
    'watchFeedView',
    'ce10864fccc53ca77c422143ee027bacf220f9d714e27ec592905334079ad743',
  );
}

/// End-user integration type the desktop client declares in home / browse
/// queries (IntegrationDesktop in xpui).
const String kDesktopEndUserIntegration = 'INTEGRATION_DESKTOP';
