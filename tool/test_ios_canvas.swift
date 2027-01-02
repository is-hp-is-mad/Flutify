import AVFoundation

// Run from the repo root on macOS with ffmpeg on PATH. No iOS simulator needed.
// swiftc -parse-as-library -target "$(uname -m)-apple-macos14.0" \
//   ios/Runner/CanvasFrameReader.swift tool/test_ios_canvas.swift -o /tmp/test-ios-canvas
// /tmp/test-ios-canvas

private func checkLoop(_ url: URL) async throws {
  let reader = CanvasFrameReader(url: url)
  // Both fixtures have exactly 25 pictures over one second.
  for loop in 0..<3 {
    var count = 0
    for tick in 0..<30 {
      let time = Double(loop) + Double(tick) / 30
      let frame = try await reader.frame(at: time)
      if tick == 0 { precondition(frame != nil, "First frame must appear at the loop boundary") }
      if let frame {
        precondition(CVPixelBufferGetPixelFormatType(frame) == kCVPixelFormatType_32BGRA)
        count += 1
      }
    }
    precondition(count == 25, "Dropped or repeated pictures in loop \(loop): \(count)")
  }
}

@main
struct CanvasTest {
  static func main() async throws {
    try await checkLoop(URL(fileURLWithPath: "android/app/src/test/resources/motion-offset.mp4"))

    let files = FileManager.default
    let dir = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: dir) }

    // Put a longer audio track first. It must neither supply frames nor
    // extend the loop, even when it is marked as the default track.
    let clip = dir.appendingPathComponent("clip.mp4")
    let audio = dir.appendingPathComponent("audio.m4a")
    let generator = Process()
    generator.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    generator.arguments = [
      "ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "sine=duration=2",
      "-f", "lavfi", "-i", "testsrc2=size=64x96:rate=25:duration=1",
      "-map", "0:a", "-map", "1:v", "-c:a", "aac", "-c:v", "libx264", clip.path,
      "-map", "0:a", "-c:a", "aac", audio.path,
    ]
    try generator.run()
    generator.waitUntilExit()
    precondition(generator.terminationStatus == 0)
    try await checkLoop(clip)
    do {
      _ = try await CanvasFrameReader(url: audio).frame(at: 0)
      fatalError("Audio-only input should fall back to the cover")
    } catch CocoaError.fileReadCorruptFile {}
    print("Canvas video-only decoding and looping passed")
  }
}
