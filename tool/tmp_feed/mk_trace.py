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

import glob,os,re
p='packages/just_audio_media_kit/lib/just_audio_media_kit.dart'
s=open(p).read()
r("    final player = MediaKitPlayer(request.id);","    print('MK init');\n    final player = MediaKitPlayer(request.id);")
r("    await player.ready();","    await player.ready();\n    print('MK ready');")
open(p,'w').write(s)
p='packages/just_audio_media_kit/lib/mediakit_player.dart'
s=open(p).read()
r("  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) {","  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) {\n print('MK setVolume');")
r("  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) {","  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) {\n print('MK setSpeed');")
s=re.sub(r"(Future<SetLoopModeResponse> setLoopMode\(.*?\{)",r"\1 print('MK setLoopMode');",s,count=1,flags=re.S)
open(p,'w').write(s)
c=os.path.expanduser(os.environ.get('PUB_CACHE','~/.pub-cache'))
p=glob.glob(c+'/hosted/pub.dev/media_kit-1*/lib/src/player/native/player/real.dart')[0]
s=open(p).read()
i=s.index('  Future<void> _create() {'); j=s.index('\n  }\n',i)
body=s[i:j]; n=[0]
def f(m):
    n[0]+=1
    return m.group(0) if m.group(1)=='' else "%sprint('MK create %d');\n%s"%(m.group(1),n[0],m.group(0))
body=re.sub(r"^( +)(?=(await |ctx = await ))",f,body,flags=re.M)
s=s[:i]+body+s[j:]
open(p,'w').write(s)
print(body)
