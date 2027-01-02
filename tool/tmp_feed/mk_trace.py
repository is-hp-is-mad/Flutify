p='packages/just_audio_media_kit/lib/mediakit_player.dart'
s=open(p).read()
def r(a,b):
    global s
    assert a in s, a
    s=s.replace(a,b,1)
t="DateTime.now().millisecondsSinceEpoch % 100000"
r("_player.stream.duration.listen((duration) {","_player.stream.duration.listen((duration) {\n print('MK ${%s} duration $duration opened=$_mediaOpened $_processingState');"%t)
r("_player.stream.buffering.listen((isBuffering) {","_player.stream.buffering.listen((isBuffering) {\n print('MK ${%s} buffering $isBuffering opened=$_mediaOpened $_processingState');"%t)
r("    _mediaOpened = false;\n    _loadCompleter","    print('MK ${%s} load');\n    _mediaOpened = false;\n    _loadCompleter"%t)
r("    _mediaOpened = true;\n","    _mediaOpened = true;\n    print('MK ${%s} opened buffering=${_player.state.buffering} duration=${_player.state.duration}');\n"%t)
open(p,'w').write(s)
