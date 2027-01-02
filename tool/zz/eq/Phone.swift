import SwiftUI
import UIKit
import AVFoundation
struct V: UIViewRepresentable { func makeUIView(context: Context) -> UIView { try? AVAudioSession.sharedInstance().setCategory(.playback); Probe.shared.start {}; return Probe.shared.web }; func updateUIView(_ v: UIView, context: Context) {} }
@main struct P: App { var body: some Scene { WindowGroup { V() } } }
