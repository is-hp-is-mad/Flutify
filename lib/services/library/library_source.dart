import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/editable_playlist.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';

/// 媒体库（Your Library）的远端数据来源抽象。
///
/// LibraryProvider 只依赖它：真实实现按登录方式在桌面端内部接口（[DesktopLibrarySource]）
/// 与公开 Web API（[WebApiLibrarySource]）之间选择，测试用内存替身。
/// 四类数据独立读取，互不阻塞（某一类失败不影响其他类）。
abstract class LibrarySource {
  /// 当前是否已登录（未登录时各 fetch 方法返回空列表，不发请求）。
  bool get isSignedIn;

  /// 当前账号的用户名（canonical user id）；未登录为空。用来区分账号切换时的本地缓存。
  String get accountId;

  /// 已点赞的歌曲，最新点赞在前。
  Future<List<SpotifyTrack>> fetchLikedTracks();

  /// 用户歌单：自建 + 收藏（rootlist 顺序），不含「已点赞的歌曲」。
  Future<List<SpotifyPlaylist>> fetchPlaylists();

  /// 已收藏专辑，最新在前。
  Future<List<SpotifyAlbum>> fetchAlbums();

  /// 已关注艺人，最新在前。
  Future<List<SpotifyArtist>> fetchArtists();

  /// 点赞 / 取消点赞（写入失败抛 [LibrarySourceException]）。
  Future<void> setTrackLiked(SpotifyTrack track, bool liked);

  /// 收藏 / 取消收藏专辑。
  Future<void> setAlbumSaved(SpotifyAlbum album, bool saved);

  /// 关注 / 取消关注艺人。
  Future<void> setArtistFollowed(SpotifyArtist artist, bool followed);

  /// 账号里可以往里加 [track] 的歌单（自建 + 协作），并标出它是否已经在里面。
  Future<List<EditablePlaylist>> fetchEditablePlaylists(SpotifyTrack track);

  /// 把 [track] 加到账号歌单 [playlistUri] 的末尾（写入失败抛 [LibrarySourceException]）。
  Future<void> addTrackToPlaylist(String playlistUri, SpotifyTrack track);

  /// 把歌单加入 / 移出账号的音乐库（rootlist；与官方客户端「添加到音乐库」一致）。
  Future<void> setPlaylistSaved(SpotifyPlaylist playlist, bool saved);

  /// 在账号里新建歌单 [name]（放在音乐库最前）并按顺序写入 [tracks]，返回新歌单的 URI。
  /// 本地文件等没有 Spotify URI 的曲目会被跳过。
  Future<String> createPlaylist(String name, List<SpotifyTrack> tracks);
}

/// 媒体库读写失败（网络、鉴权或接口返回非 2xx）。
/// 媒体库读写失败的类别：界面按类别显示本地化提示。
enum LibraryErrorKind { notSignedIn, readFailed, writeFailed, badResponse, partialWrite }

/// 同步歌单到账号时出错的那一步：界面据此说清是哪一步失败。
enum LibraryWriteStep {
  /// 把别人的歌单加入音乐库（rootlist ADD）。
  saveToLibrary,

  /// 在账号里新建歌单。
  createPlaylist,

  /// 把刚建好的歌单加入音乐库。
  addNewToLibrary,

  /// 往新歌单写入曲目。
  addTracks,
}

class LibrarySourceException implements Exception {
  /// 中文兜底文案（日志 / 测试用）。
  final String message;
  final int? statusCode;
  final LibraryErrorKind kind;

  /// 底层异常说明（不翻译）；没有时界面用 HTTP 状态码。
  final String? detail;

  /// 出错的步骤（只有同步歌单的写入会带）。
  final LibraryWriteStep? step;

  const LibrarySourceException(
    this.message, [
    this.statusCode,
    this.kind = LibraryErrorKind.readFailed,
    this.detail,
    this.step,
  ]);

  @override
  String toString() => statusCode == null ? message : '$message（HTTP $statusCode）';
}
