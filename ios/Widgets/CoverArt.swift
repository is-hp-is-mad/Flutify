import CoreGraphics
import SwiftUI

/// What the colored widgets take from a cover, worked out much as on Android
/// (`WidgetArtwork.kt`): a dark main color that white text stays readable on,
/// a soft background, and the cover itself with room for text at the bottom.
struct CoverArt {
  let tint: Color
  /// The blurred cover under the main color. Small, it is stretched.
  let backdrop: CGImage
  /// The square cover, fading into the main color at the bottom.
  let faded: CGImage

  init?(_ cover: CGImage) {
    let side = min(cover.width, cover.height)
    guard
      let square = cover.cropping(
        to: CGRect(
          x: (cover.width - side) / 2, y: (cover.height - side) / 2, width: side, height: side)),
      let sample = Self.bitmap(48, drawing: square), let pixels = sample.data,
      let soft = Self.bitmap(64, drawing: square), let fading = Self.bitmap(side, drawing: square)
    else { return nil }
    let bytes = Array(
      UnsafeRawBufferPointer(start: pixels, count: sample.bytesPerRow * sample.height))
    let color = CoverColor.main(of: bytes)
    let main = CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    tint = Color(.sRGB, red: color.red, green: color.green, blue: color.blue)

    Self.blur(soft)
    // A light cover needs more of the color for white text to stay readable
    let light = CGFloat(bytes.reduce(0) { $0 + Int($1) }) / CGFloat(max(bytes.count, 1) * 255)
    soft.setFillColor(main.copy(alpha: 0.6 + 0.28 * light * light)!)
    soft.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    // A bit darker at the bottom, under the buttons
    Self.fade(soft, to: main) { $0 * 0.47 }
    // Clear for the top third, then smoothly down to the color, which is
    // nearly full where the text starts
    Self.fade(fading, to: main) {
      let t = min(max(0, ($0 - 0.33) / 0.5), 1)
      return t * t * (3 - 2 * t) * 0.92
    }
    guard let backdrop = soft.makeImage(), let faded = fading.makeImage() else { return nil }
    self.backdrop = backdrop
    self.faded = faded
  }

  /// A drawn cover for the list of widgets.
  static var sampleCover: CGImage? {
    guard let context = bitmap(300) else { return nil }
    let colors = [
      CGColor(srgbRed: 0.98, green: 0.35, blue: 0.4, alpha: 1),
      CGColor(srgbRed: 0.35, green: 0.2, blue: 0.7, alpha: 1),
    ]
    if let gradient = CGGradient(
      colorsSpace: colors[0].colorSpace, colors: colors as CFArray, locations: nil)
    {
      context.drawLinearGradient(
        gradient, start: CGPoint(x: 220, y: 300), end: CGPoint(x: 80, y: 0), options: [])
    }
    context.setFillColor(CGColor(srgbRed: 1, green: 0.8, blue: 0.5, alpha: 1))
    context.fillEllipse(in: CGRect(x: 105, y: 115, width: 90, height: 90))
    return context.makeImage()
  }

  private static func bitmap(_ side: Int, drawing image: CGImage? = nil) -> CGContext? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.interpolationQuality = .high
    if let image {
      context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    return context
  }

  /// Three passes of a box blur, across and down, come close to a smooth blur.
  private static func blur(_ context: CGContext, radius: Int = 4) {
    guard let data = context.data else { return }
    let side = context.width
    let stride = context.bytesPerRow
    let pixels = data.bindMemory(to: UInt8.self, capacity: stride * side)
    var line = [Int](repeating: 0, count: side)
    func pass(start: Int, step: Int) {
      for i in 0..<side { line[i] = Int(pixels[start + i * step]) }
      var sum = 0
      for i in -radius...radius { sum += line[min(max(i, 0), side - 1)] }
      for i in 0..<side {
        pixels[start + i * step] = UInt8(sum / (2 * radius + 1))
        sum += line[min(i + radius + 1, side - 1)] - line[max(i - radius, 0)]
      }
    }
    for _ in 0..<3 {
      for channel in 0..<3 {
        for i in 0..<side { pass(start: i * stride + channel, step: 4) }
        for i in 0..<side { pass(start: i * 4 + channel, step: stride) }
      }
    }
  }

  /// Covers the picture with `color`, as strongly as `opacity` says for each
  /// height from 0 (top) to 1 (bottom).
  private static func fade(
    _ context: CGContext, to color: CGColor, opacity: (CGFloat) -> CGFloat
  ) {
    let steps = 16
    let stops = (0...steps).map { CGFloat($0) / CGFloat(steps) }
    guard
      let gradient = CGGradient(
        colorsSpace: color.colorSpace,
        colors: stops.map { color.copy(alpha: opacity($0))! } as CFArray, locations: stops)
    else { return }
    context.drawLinearGradient(
      gradient, start: CGPoint(x: 0, y: context.height), end: .zero, options: [])
  }
}

/// Finds the main color of a picture.
struct CoverColor: Equatable {
  var red: Double
  var green: Double
  var blue: Double

  /// The picture's most vivid color, or else its most common one, made dark
  /// enough for white text. `pixels` holds four bytes each: red, green, blue
  /// and one that isn't used.
  static func main(of pixels: [UInt8]) -> CoverColor {
    struct Group {
      var count = 0.0
      var red = 0.0
      var green = 0.0
      var blue = 0.0
    }
    // Similar colors go together: eight steps for each part
    var groups = [Int: Group]()
    for i in stride(from: 0, to: pixels.count - 3, by: 4) {
      let (r, g, b) = (pixels[i], pixels[i + 1], pixels[i + 2])
      let key = Int(r >> 5) << 6 | Int(g >> 5) << 3 | Int(b >> 5)
      groups[key, default: Group()].count += 1
      groups[key]!.red += Double(r) / 255
      groups[key]!.green += Double(g) / 255
      groups[key]!.blue += Double(b) / 255
    }
    let most = groups.values.map(\.count).max() ?? 1
    let total = Double(max(pixels.count / 4, 1))
    var best = (score: -1.0, hue: 0.0, saturation: 0.0, lightness: 0.27)
    for group in groups.values {
      let color = CoverColor(
        red: group.red / group.count, green: group.green / group.count,
        blue: group.blue / group.count)
      let (hue, saturation, lightness) = color.hsl
      let share = group.count / most
      var score = share * 0.1
      // Specks don't count, however vivid
      if saturation >= 0.35, (0.2...0.75).contains(lightness), group.count >= total * 0.01 {
        score = 1 + saturation * 0.24 + (1 - abs(lightness - 0.5)) * 0.52 + share * 0.24
      }
      if score > best.score { best = (score, hue, saturation, lightness) }
    }
    return CoverColor(
      hue: best.hue, saturation: min(best.saturation, 0.62),
      lightness: min(max(best.lightness, 0.16), 0.26))
  }

  /// Hue, saturation and lightness, each from 0 to 1.
  var hsl: (Double, Double, Double) {
    let high = max(red, green, blue)
    let low = min(red, green, blue)
    let range = high - low
    let lightness = (high + low) / 2
    guard range > 0.0001 else { return (0, 0, lightness) }
    let hue: Double
    if high == red {
      hue = (green - blue) / range + (green < blue ? 6 : 0)
    } else if high == green {
      hue = (blue - red) / range + 2
    } else {
      hue = (red - green) / range + 4
    }
    return (hue / 6, range / (1 - abs(2 * lightness - 1)), lightness)
  }
}

extension CoverColor {
  init(hue: Double, saturation: Double, lightness: Double) {
    let strength = saturation * min(lightness, 1 - lightness)
    func part(_ offset: Double) -> Double {
      let k = (offset + hue * 12).truncatingRemainder(dividingBy: 12)
      return lightness - strength * max(-1, min(k - 3, 9 - k, 1))
    }
    self.init(red: part(0), green: part(8), blue: part(4))
  }
}

private struct CoverTintKey: EnvironmentKey {
  static let defaultValue: Color? = nil
}

extension EnvironmentValues {
  /// The cover's main color, in a widget that has it as its background.
  var coverTint: Color? {
    get { self[CoverTintKey.self] }
    set { self[CoverTintKey.self] = newValue }
  }
}

extension View {
  /// White text and buttons for a background made from the cover. Without a
  /// cover, the widget keeps the colors of the system.
  @ViewBuilder func colored(by art: CoverArt?) -> some View {
    if let art {
      foregroundStyle(.white, .white.opacity(0.77), .white.opacity(0.35))
        .environment(\.colorScheme, .dark)
        .environment(\.coverTint, art.tint)
    } else {
      self
    }
  }
}

struct CoverBackdrop: View {
  let art: CoverArt?

  var body: some View {
    if let art {
      Image(decorative: art.backdrop, scale: 1).resizable().interpolation(.high)
    } else {
      Rectangle().fill(.background)
    }
  }
}
