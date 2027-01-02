p='lib/services/watchfeed/watch_feed_service.dart'
s=open(p,encoding='utf-8',newline='').read()
nl='\r\n' if '\r\n' in s else '\n'; s=s.replace('\r\n','\n')
a="""  }) async {
    try {
      final data = await _pathfinder.query(
        PathfinderOperation.watchFeedEntity,"""
assert s.count(a)==1
s=s.replace(a,"""  }) async {
    if (feedUri.isNotEmpty) return _zzMock();
    try {
      final data = await _pathfinder.query(
        PathfinderOperation.watchFeedEntity,""")
s="import 'dart:io';\nimport '../../self_test/mock_cover_server.dart';\nimport 'dart:math' as zzmath;\n"+s+"""
Future<WatchFeedEntityPage> _zzMock() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final wav = _zzWav();
  server.listen((r) async {
    final audio = r.uri.path.contains('clip');
    final body = audio
        ? wav
        : MockCoverServer.generatePng(r.uri.path);
    final range = r.headers.value('range');
    var from = 0;
    var to = body.length - 1;
    if (range != null) {
      final m = RegExp(r'bytes=(\\d+)-(\\d*)').firstMatch(range)!;
      from = int.parse(m[1]!);
      if (m[2]!.isNotEmpty) to = int.parse(m[2]!);
      r.response.statusCode = 206;
      r.response.headers.set('content-range', 'bytes $from-$to/${body.length}');
    }
    r.response.headers.set('accept-ranges', 'bytes');
    r.response.headers.contentType = audio
        ? ContentType('audio', 'wav')
        : ContentType('image', 'png');
    r.response.contentLength = to - from + 1;
    r.response.add(body.sublist(from, to + 1));
    await r.response.close();
  });
  final base = 'http://127.0.0.1:${server.port}';
  return WatchFeedEntityPage(
    totalCount: 4,
    items: [
      for (var i = 1; i <= 4; i++)
        WatchFeedItem(
          id: 'zz$i',
          uri: 'spotify:track:zz$i',
          visual: WatchFeedVisual(
            kind: WatchFeedVisualKind.trackPreview,
            imageUrl: '$base/cover$i.png',
          ),
          backgroundColor: 0xFF303840,
          audio: WatchFeedAudio(url: '$base/clip$i.wav', fadeIn: i == 2),
          creator: const WatchFeedCreator(
            uri: 'spotify:artist:0k17h0D3J5VfsdmQ1iZtE9',
            name: 'Feed Artist',
          ),
          entityRow: WatchFeedEntityRow(
            title: 'Feed Clip $i',
            imageUrl: '$base/cover$i.png',
            playUri: 'spotify:track:zz$i',
          ),
        ),
    ],
  );
}

Uint8List _zzWav() {
  const rate = 16000, seconds = 30;
  final data = ByteData(44 + rate * seconds * 2);
  void text(int at, String t) {
    for (var i = 0; i < t.length; i++) {
      data.setUint8(at + i, t.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, data.lengthInBytes - 8, Endian.little);
  text(8, 'WAVEfmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, data.lengthInBytes - 44, Endian.little);
  for (var i = 0; i < rate * seconds; i++) {
    data.setInt16(
      44 + i * 2,
      (zzmath.sin(i / rate * 440 * 2 * zzmath.pi) * 8000).round(),
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}
"""
open(p,'w',encoding='utf-8',newline='').write(s.replace('\n',nl))
p='lib/bootstrap/app_bootstrap.dart'
s=open(p,encoding='utf-8',newline='').read()
a="""    mediaControls: superScreen == null
        ? null
"""
n=a.replace('\n','\r\n') if '\r\n' in s else a
assert s.count(n)==1
s=s.replace(n,n.replace('? null','? await SystemMediaControls.create()'))
open(p,'w',encoding='utf-8',newline='').write(s)
