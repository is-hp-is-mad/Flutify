import Cocoa
import SwiftUI

/// Small player in the menu bar: an icon that opens a popover with the cover,
/// progress and playback buttons. Turned on in Settings; off by default.
final class MenuBarPlayer: NSObject, NSPopoverDelegate {
  static let shared = MenuBarPlayer()

  struct Labels: Equatable {
    var play = ""
    var pause = ""
    var next = ""
    var previous = ""
    var open = ""
    var idle = ""
  }

  /// Brings the main window to the front.
  var onOpenWindow: (() -> Void)?

  private var statusItem: NSStatusItem?
  private var popover: NSPopover?
  private var labels = Labels()

  /// Clicks in other apps: a transient popover of an app in the background
  /// doesn't notice those by itself.
  private var outsideClicks: Any?

  func configure(enabled: Bool, labels: Labels) {
    if labels != self.labels {
      self.labels = labels
      popover?.close()
      popover = nil
    }
    if enabled {
      show()
    } else {
      hide()
    }
  }

  private func show() {
    if statusItem == nil {
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
      // Remembers where the user dragged it
      item.autosaveName = "FlutifyPlayer"
      item.button?.image = Self.icon
      item.button?.target = self
      item.button?.action = #selector(toggle)
      item.button?.setAccessibilityLabel("Flutify")
      statusItem = item
    }
    statusItem?.button?.toolTip = "Flutify"
  }

  private func hide() {
    popover?.close()
    popover = nil
    if let item = statusItem { NSStatusBar.system.removeStatusItem(item) }
    statusItem = nil
  }

  @objc private func toggle() {
    if let popover = popover, popover.isShown {
      popover.close()
      return
    }
    guard let button = statusItem?.button else { return }
    let popover = self.popover ?? makePopover()
    self.popover = popover
    popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    popover.contentViewController?.view.window?.makeKey()
    outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
      [weak self] _ in self?.popover?.close()
    }
  }

  private func makePopover() -> NSPopover {
    let popover = NSPopover()
    popover.behavior = .transient
    popover.delegate = self
    let view = MenuBarPlayerView(model: .shared, labels: labels) { [weak self] in
      self?.popover?.close()
      self?.onOpenWindow?()
    }
    let controller = NSHostingController(rootView: view)
    popover.contentViewController = controller
    popover.contentSize = controller.view.fittingSize
    return popover
  }

  func popoverDidClose(_ notification: Notification) {
    if let monitor = outsideClicks { NSEvent.removeMonitor(monitor) }
    outsideClicks = nil
  }

  /// The three bars of the Flutify logo, on whole points so they stay sharp on
  /// displays without Retina.
  static let icon: NSImage = {
    let image = NSImage(size: NSSize(width: 17, height: 16), flipped: false) { _ in
      NSColor.black.setFill()
      for (x, height) in [(2, 8), (7, 14), (12, 10)] {
        let bar = NSRect(x: x, y: (16 - height) / 2, width: 3, height: height)
        NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill()
      }
      return true
    }
    image.isTemplate = true
    return image
  }()
}

/// Content of the popover.
struct MenuBarPlayerView: View {
  @ObservedObject var model: NowPlayingModel
  let labels: MenuBarPlayer.Labels
  let openWindow: () -> Void

  static let width: CGFloat = 300
  private static let cover: CGFloat = 56

  /// Position under the pointer while the progress bar is being dragged.
  @State private var dragged: TimeInterval?

  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 12) {
        artwork
        VStack(alignment: .leading, spacing: 3) {
          Text(model.hasTrack ? model.title : labels.idle)
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(model.hasTrack ? 1 : 2)
          if !model.artist.isEmpty {
            Text(model.artist)
              .font(.system(size: 12))
              .foregroundColor(.secondary)
              .lineLimit(1)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        iconButton(
          "macwindow", size: 13, alignment: .trailing, label: labels.open, action: openWindow)
      }
      if model.hasTrack {
        progress
        HStack(spacing: 20) {
          iconButton("backward.fill", size: 15, label: labels.previous) { model.press("previous") }
            .disabled(!model.canPrevious)
          iconButton(
            model.playing ? "pause.fill" : "play.fill", size: 22,
            label: model.playing ? labels.pause : labels.play
          ) { model.press("toggle") }
          iconButton("forward.fill", size: 15, label: labels.next) { model.press("next") }
            .disabled(!model.canNext)
        }
      }
    }
    .padding(14)
    .frame(width: Self.width)
    .fixedSize()
  }

  private var artwork: some View {
    ZStack {
      Color.primary.opacity(0.08)
      if let image = model.artwork {
        Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
      } else {
        Image(systemName: "music.note")
          .font(.system(size: 22))
          .foregroundColor(.secondary)
      }
    }
    .frame(width: Self.cover, height: Self.cover)
    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    .accessibilityHidden(true)
  }

  private var progress: some View {
    TimelineView(.periodic(from: .now, by: model.playing ? 0.5 : 60)) { _ in
      let position = dragged ?? model.currentPosition
      VStack(spacing: 4) {
        GeometryReader { box in
          let fraction = model.duration > 0 ? min(1, max(0, position / model.duration)) : 0
          ZStack(alignment: .leading) {
            Capsule().fill(Color.primary.opacity(0.15))
            Capsule().fill(Color.primary.opacity(0.75))
              .frame(width: max(4, box.size.width * fraction))
          }
          .frame(height: 4)
          .frame(maxHeight: .infinity)
          // The bar is thin; the whole row reacts
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0)
              .onChanged { dragged = time(at: $0.location.x, width: box.size.width) }
              .onEnded {
                if let target = time(at: $0.location.x, width: box.size.width) {
                  model.seek(to: target)
                }
                dragged = nil
              }
          )
        }
        .frame(height: 12)
        HStack {
          Text(Self.clock(position))
          Spacer()
          Text(Self.clock(model.duration))
        }
        .font(.system(size: 10).monospacedDigit())
        .foregroundColor(.secondary)
      }
    }
  }

  private func time(at x: CGFloat, width: CGFloat) -> TimeInterval? {
    guard model.duration > 0, width > 0 else { return nil }
    return model.duration * Double(min(1, max(0, x / width)))
  }

  private func iconButton(
    _ symbol: String, size: CGFloat, alignment: Alignment = .center, label: String,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: size))
        // Play and pause differ in width; a fixed box keeps the row still
        .frame(width: 28, height: 28, alignment: alignment)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(label)
    .accessibilityLabel(label)
  }

  static func clock(_ seconds: TimeInterval) -> String {
    let total = Int(max(0, seconds))
    let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
    return h > 0
      ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
  }
}
