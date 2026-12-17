import SwiftUI
import ActivityKit
import WidgetKit

@main
struct ObsidianLive: Widget {
    private let violet = Color(red: 0.78, green: 0.66, blue: 1)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LauncherActivity.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                Label(context.attributes.title, systemImage: "diamond.fill").font(.headline)
                Text(context.state.detail).font(.subheadline)
                if let value = context.state.progress { ProgressView(value: value).tint(violet) }
                Text("JIT · \(context.state.jit)").font(.caption).foregroundStyle(violet)
            }
            .padding().frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white).activityBackgroundTint(Color(white: 0.07))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("ObsidianX", systemImage: "diamond.fill").foregroundStyle(violet)
                }
                DynamicIslandExpandedRegion(.trailing) { percent(context.state) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.state.detail).lineLimit(2)
                        if let value = context.state.progress { ProgressView(value: value).tint(violet) }
                        Text("JIT · \(context.state.jit)").font(.caption).foregroundStyle(violet)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: "diamond.fill").foregroundStyle(violet)
            } compactTrailing: {
                percent(context.state)
            } minimal: {
                if let value = context.state.progress {
                    ProgressView(value: value).progressViewStyle(.circular).tint(violet)
                } else { Text("JIT").font(.caption2) }
            }
        }
    }

    private func percent(_ state: LauncherActivity.ContentState) -> some View {
        Text(state.progress.map { "\(Int($0 * 100))%" } ?? "JIT")
            .font(.caption.bold()).monospacedDigit()
    }
}
