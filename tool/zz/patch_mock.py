# TEMPORARY: gives the offline self-test app the Android system features, with live lyrics on.
import re
p='lib/bootstrap/app_bootstrap.dart'
s=open(p,newline='').read().replace('\r\n','\n')
i=s.index('  return FlutifyApp(\n    mediaControls: superScreen == null')
s=s[:i]+'''  Future<String> art(String url) async {
    final file = File('${Directory.systemTemp.path}/art_${url.hashCode.abs()}.png');
    if (!file.existsSync()) {
      final r = await (await HttpClient().getUrl(Uri.parse(url))).close();
      await r.pipe(file.openWrite());
    }
    return file.path;
  }
  final zzSystem = Platform.isAndroid
      ? await SystemMediaControls.create(artworkFile: art)
      : null;
  final zzBridge = zzSystem == null
      ? null
      : LyricMetadataControls(zzSystem, MethodChannelLyricBridge());
'''+s[i:]
s=s.replace('''    mediaControls: superScreen == null
        ? null
        : MultiMediaControls([superScreen]),
''','''    mediaControls: superScreen == null ? zzBridge : MultiMediaControls([superScreen]),
    lyricBridge: zzBridge,
    widgetBridge: Platform.isAndroid ? WidgetBridge(artworkFile: art) : null,
    platformFeatures: PlatformFeatureServices.forPlatform(store: mock.storageService.preferences, artworkFile: art),
''',1)
open(p,'w').write(s)
p='lib/models/platform_features.dart'
s=open(p,newline='').read()
s=s.replace('this.liveLyrics = false','this.liveLyrics = true')
open(p,'w',newline='').write(s)

p='android/app/src/main/kotlin/com/flutify/music/flutify_app/LiveLyricsNotification.kt'
s=open(p).read()
s=s.replace('        if (!supported || args == null) {','        android.util.Log.i("ZZLIVE", "update $args can=${supported && canPost(manager)} on=${manager.areNotificationsEnabled()}")\n        if (!supported || args == null) {',1)
s=s.replace('        manager.notify(ID, build(context, args))','        val n = build(context, args); android.util.Log.i("ZZLIVE", "promotable=${n.hasPromotableCharacteristics()}"); manager.notify(ID, n)')
s=s.replace('    fun status(context: Context): String = when {','    fun status(context: Context): String = when {\n        android.util.Log.i("ZZLIVE", "status sdk=${Build.VERSION.SDK_INT} allowed=${allowed(context)}") == -99 -> ""',1)
open(p,'w').write(s)
p='android/app/src/main/kotlin/com/flutify/music/flutify_app/PlaybackTileService.kt'
s=open(p).read()
s=s.replace('        val tile = qsTile ?: return','        android.util.Log.i("ZZTILE", "show ${state.isPlaying} engine=${engineRunning()} tile=${qsTile != null}")\n        val tile = qsTile ?: return')
open(p,'w').write(s)
# iOS gets no launch arguments: always the offline app there
import sys
if 'ios' in sys.argv:
    p='lib/bootstrap/app_bootstrap.dart'
    s=open(p).read()
    s=s.replace('  if (launchArgs.mockMode) {','  if (true) {',1).replace("widgetBridge: Platform.isAndroid ?","widgetBridge: true ?")
    s=s.replace("final zzSystem = Platform.isAndroid","final zzSystem = !Platform.isLinux")
    open(p,'w').write(s)
    p='ios/Runner/PlatformFeatures.swift'
    s=open(p).read(); s=s.replace(', url.scheme == "flutify"',''); open(p,'w').write(s)
