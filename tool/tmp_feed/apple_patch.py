import sys
p = 'macos/Runner/AppDelegate.swift' if sys.argv[1] == 'macos' else 'ios/Runner/AppDelegate.swift'
s = open(p).read()
timer = '''
final class NowPlayingLog {
  static func start() {
    let t = Timer(timeInterval: 0.5, repeats: true) { _ in
      let i = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
      let c = MPRemoteCommandCenter.shared()
      let line = "\\(i[MPNowPlayingInfoPropertyPlaybackRate] ?? "-") | \\(i[MPMediaItemPropertyTitle] ?? "-") | \\(i[MPMediaItemPropertyArtist] ?? "-") | at \\(i[MPNowPlayingInfoPropertyElapsedPlaybackTime] ?? "-") of \\(i[MPMediaItemPropertyPlaybackDuration] ?? "-") | cover \\(i[MPMediaItemPropertyArtwork] != nil) | next \\(c.nextTrackCommand.isEnabled) prev \\(c.previousTrackCommand.isEnabled) STATE"
      try? line.write(toFile: NSTemporaryDirectory() + "np.txt", atomically: true, encoding: .utf8)
    }
    RunLoop.main.add(t, forMode: .common)
  }
}
'''
if sys.argv[1] == 'macos':
    timer = timer.replace('STATE', '| state \\(MPNowPlayingInfoCenter.default().playbackState.rawValue)')
    anchor = '    super.init()\n'
else:
    timer = timer.replace(' STATE', '')
    anchor = '    PlatformFeatures.shared.takeIntents()\n'
assert s.count(anchor) == 1
s = s.replace(anchor, anchor + '    NowPlayingLog.start()\n')
assert 'NowPlayingLog.start' in s
open(p, 'w').write('import MediaPlayer\n' + s + timer)
