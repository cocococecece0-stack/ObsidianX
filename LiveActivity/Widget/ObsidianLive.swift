import SwiftUI
import ActivityKit
import WidgetKit

import AppIntents

@main
struct ObsidianWidgets: WidgetBundle {
    var body: some Widget {
        LaunchWidget()
        ObsidianLive()
    }
}

@available(iOS 17.0, *)
struct ToggleWidgetDetails: AppIntent {
    static let title: LocalizedStringResource = "Сменить вид виджета ObsidianX"
    func perform() async throws -> some IntentResult {
        let prefs = UserDefaults.standard
        prefs.set(!prefs.bool(forKey: "minimal"), forKey: "minimal")
        WidgetCenter.shared.reloadTimelines(ofKind: "OXHome")
        return .result()
    }
}

struct LaunchEntry: TimelineEntry {
    var date = Date()
    var minimal = UserDefaults.standard.bool(forKey: "minimal")
}

struct LaunchProvider: TimelineProvider {
    func placeholder(in context: Context) -> LaunchEntry { LaunchEntry() }
    func getSnapshot(in context: Context, completion: @escaping (LaunchEntry) -> Void) { completion(LaunchEntry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LaunchEntry>) -> Void) {
        completion(Timeline(entries: [LaunchEntry()], policy: .never))
    }
}

struct LaunchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OXHome", provider: LaunchProvider()) { entry in
            let face = VStack(alignment: .leading, spacing: 9) {
                Image(systemName: "cube.fill").font(.title).foregroundStyle(.purple)
                Text("ObsidianX").bold()
                if !entry.minimal { Text("Java Edition").font(.caption) }
                if #available(iOS 17.0, *) {
                    Button(intent: ToggleWidgetDetails()) { Image(systemName: "ellipsis") }
                }
            }.widgetURL(URL(string: "obsidianxplay://home"))
            if #available(iOS 17.0, *) {
                face.containerBackground(.background, for: .widget)
            } else { face.padding() }
        }.configurationDisplayName("ObsidianX").description("Открыть лаунчер").supportedFamilies([.systemSmall])
    }
}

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
