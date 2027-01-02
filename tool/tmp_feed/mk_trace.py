# The runner has no PipeWire server, and libpipewire can hang when mpv probes it
import glob, os
c = os.path.expanduser(os.environ.get('PUB_CACHE', '~/.pub-cache'))
p = glob.glob(c + '/hosted/pub.dev/media_kit-1*/lib/src/player/native/player/real.dart')[0]
s = open(p).read()
a = "        'idle': 'yes',\n"
assert a in s
open(p, 'w').write(s.replace(a, a + "        'ao': 'pulse',\n", 1))
