import ActivityKit
import SwiftUI
import WidgetKit

private extension TransferAttributes.ContentState {
  var symbol: String {
    if incoming == count { return "arrow.down.circle.fill" }
    return incoming == 0 ? "arrow.up.circle.fill" : "arrow.up.arrow.down.circle.fill"
  }

  var title: String {
    if count > 1 { return "\(count) transfers" }
    return incoming == 1 ? "Receiving" : "Sending"
  }

  var fraction: Double? { total > 0 ? min(done / total, 1) : nil }
  var percent: String { fraction.map { "\(Int($0 * 100))%" } ?? "…" }
  var speed: String {
    ByteCountFormatter.string(fromByteCount: Int64(min(bytesPerSecond, 1e18)), countStyle: .file) + "/s"
  }
}

@main
struct FerryActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TransferAttributes.self) { context in
      let state = context.state
      VStack(spacing: 10) {
        HStack {
          Label("RustyFerry · \(state.title)", systemImage: state.symbol).font(.headline)
          Spacer()
          Text(context.isStale ? "Last update" : state.speed)
        }
        HStack {
          ProgressView(value: state.fraction).tint(.cyan)
          Text(state.percent)
        }
      }
      .monospacedDigit().padding()
      .activityBackgroundTint(Color(red: 0.04, green: 0.10, blue: 0.16))
      .foregroundStyle(.white)
    } dynamicIsland: { context in
      let state = context.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label(state.title, systemImage: state.symbol)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(context.isStale ? "Last update" : state.speed).monospacedDigit()
        }
        DynamicIslandExpandedRegion(.bottom) {
          HStack {
            ProgressView(value: state.fraction).tint(.cyan)
            Text(state.percent).monospacedDigit()
          }
        }
      } compactLeading: {
        Image(systemName: state.symbol).foregroundStyle(.cyan)
      } compactTrailing: {
        Text(state.percent).monospacedDigit()
      } minimal: {
        Image(systemName: state.symbol).foregroundStyle(.cyan)
      }
    }
  }
}
