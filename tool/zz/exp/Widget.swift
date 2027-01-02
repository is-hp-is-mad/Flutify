import ActivityKit
import SwiftUI
import WidgetKit
struct Gate: View {
  let font: String; let at: Date; let off: Bool
  var body: some View {
    Text(timerInterval: at.addingTimeInterval(-1)...at, countsDown: off)
      .font(.custom(font, fixedSize: 40)).multilineTextAlignment(.trailing).lineLimit(1)
      .environment(\.locale, Locale(identifier: "en_US_POSIX"))
  }
}
struct Row<M: View>: View {
  let name: String; @ViewBuilder let mask: () -> M
  var body: some View {
    HStack(spacing: 4) { Text(name).font(.system(size: 9)).frame(width: 14)
      Text("LINE\(name)").font(.system(size: 13, weight: .bold)).frame(width: 90, height: 18).mask { mask().frame(width: 90, height: 18, alignment: .trailing) }
    }
  }
}
struct Exp: View {
  let s: ExpAttributes.ContentState
  var body: some View {
    if s.kind == "a" {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Row(name: "A") { Gate(font: "ZZMaskA", at: s.at, off: false).fixedSize() }
          Row(name: "B") { Gate(font: "ZZMaskB", at: s.at, off: false).fixedSize() }
          Row(name: "C") { Gate(font: "ZZMaskA", at: s.at, off: false).frame(width: 400) }
          Row(name: "D") { Gate(font: "ZZMaskA", at: s.at, off: true).fixedSize() }
          Row(name: "E") { Gate(font: "ZZMaskA", at: s.at, off: true).frame(width: 400) }
          Row(name: "F") { ZStack { Rectangle(); Gate(font: "ZZMaskA", at: s.at, off: false).frame(width: 400).blendMode(.destinationOut) }.compositingGroup() }
        }
        VStack(alignment: .leading, spacing: 2) {
          Row(name: "G") { ProgressView(timerInterval: s.at.addingTimeInterval(-0.05)...s.at, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() }).scaleEffect(x: 1, y: 20) }
          Row(name: "H") { Gate(font: "ZZMaskA", at: s.at, off: false).frame(width: 400).opacity(0.999).clipped() }
          Gate(font: "ZZMaskA", at: s.at, off: false).frame(width: 90, height: 18, alignment: .trailing).clipped().border(.red)
          Text(timerInterval: s.at.addingTimeInterval(-30)...s.at.addingTimeInterval(60), countsDown: false).font(.system(size: 18).monospacedDigit())
          Text(timerInterval: s.at.addingTimeInterval(-1)...s.at, countsDown: true).font(.system(size: 14))
        }
      }.padding(10)
    } else {
      VStack { Text("背景 \(s.kind)").font(.headline); Text("Background secondary").foregroundStyle(.secondary); ProgressView(value: 0.4).tint(.primary) }.padding(16)
    }
  }
}
extension View {
  @ViewBuilder func bg(_ k: String) -> some View {
    switch k {
    case "clear": self.activityBackgroundTint(.clear)
    case "faint": self.activityBackgroundTint(.black.opacity(0.01))
    case "quarter": self.activityBackgroundTint(.black.opacity(0.25))
    case "glass": if #available(iOS 26, *) { self.activityBackgroundTint(.clear).glassEffect(.clear, in: .rect) } else { self }
    default: self
    }
  }
}
@main struct ExpBundle: WidgetBundle { var body: some Widget { ExpWidget() } }
struct ExpWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: ExpAttributes.self) { c in Exp(s: c.state).bg(c.state.kind) } dynamicIsland: { c in
      DynamicIsland { DynamicIslandExpandedRegion(.bottom) { Exp(s: c.state) } } compactLeading: {
        Text("ON").mask { Gate(font: "ZZMaskA", at: c.state.at, off: false).frame(width: 400).frame(width: 40, height: 20, alignment: .trailing) }
      } compactTrailing: {
        ZStack {
          Text("old").mask { Gate(font: "ZZMaskA", at: c.state.at, off: true).frame(width: 400).frame(width: 40, height: 20, alignment: .trailing) }
          Text("new").mask { Gate(font: "ZZMaskA", at: c.state.at, off: false).frame(width: 400).frame(width: 40, height: 20, alignment: .trailing) }
        }
      } minimal: { Text("m") }
    }
  }
}
