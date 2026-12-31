# TEMPORARY: the offline self-test app with the widget bridge, always, as iOS gets no launch arguments.
p='lib/bootstrap/app_bootstrap.dart'
s=open(p,newline='').read().replace('\r\n','\n')
def r(a,b):
    global s
    assert a in s,a
    s=s.replace(a,b,1)
r('  if (launchArgs.mockMode) {','  if (true) {')
r('''  return FlutifyApp(
    mediaControls: superScreen == null
        ? null
        : MultiMediaControls([superScreen]),
''','''  Future<String> art(String url) async {
    final file = File('${Directory.systemTemp.path}/art_${url.hashCode.abs()}.png');
    if (!file.existsSync()) {
      final r = await (await HttpClient().getUrl(Uri.parse(url))).close();
      final part = File('${file.path}.${DateTime.now().microsecondsSinceEpoch}');
      await r.pipe(part.openWrite());
      await part.rename(file.path);
    }
    return file.path;
  }
  final zzSystem = await SystemMediaControls.create(artworkFile: art);
  return FlutifyApp(
    mediaControls: zzSystem,
    widgetBridge: WidgetBridge(artworkFile: art, canPin: false),
''')
open(p,'w',newline='').write(s)
# The next start finds the session of this one
p='lib/self_test/mock_services.dart'
s=open(p,newline='').read()
r("Directory.systemTemp.createTemp('flutify_mock_')","Directory('${Directory.systemTemp.path}/flutify_mock').create(recursive: true)")
open(p,'w',newline='').write(s)
