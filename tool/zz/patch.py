# TEMPORARY: lets the CI tour choose the appearance and start arguments.
p='lib/self_test/mock_services.dart'; s=open(p,encoding='utf-8',newline='').read()
a="      'sp_auth_method': 'desktop',"
assert a in s
s=s.replace(a,a+"\n      'ui_appearance': Platform.isIOS ? File('/tmp/zz.json').readAsStringSync() : (Platform.environment['ZZ_APPEARANCE'] ?? ''),",1); open(p,'w',encoding='utf-8',newline='').write(s)
p='lib/main.dart'; s=open(p,encoding='utf-8',newline='').read()
s=s.replace("LaunchArgs.parse(args)","LaunchArgs.parse([...args, ...?Platform.environment['ZZ_ARGS']?.split(' '), if (Platform.isIOS) '--mock'])")
s=s.replace("import 'package:flutter/material.dart';","import 'dart:io';\nimport 'package:flutter/material.dart';",1); open(p,'w',encoding='utf-8',newline='').write(s)

import sys
if sys.platform=='darwin':
    p='lib/ui/shell/desktop/desktop_window.dart'; s=open(p,encoding='utf-8',newline='').read()
    assert 'const Size(1360, 860)' in s
    s=s.replace('const Size(1360, 860)','const Size(980, 640)'); open(p,'w',encoding='utf-8',newline='').write(s)
