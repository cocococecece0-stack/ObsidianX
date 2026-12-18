import ActivityKit
import Foundation

@available(iOS 16.2, *)
final class DownloadDisplay {
    static let shared = DownloadDisplay()
    private var last = -1
    private var active: Activity<LauncherActivity>?

    func refresh(_ data: NSDictionary) {
        guard let busy = data["busy"] as? Bool else { return }
        let allowed = UserDefaults.standard.object(forKey: "ox.live") as? Bool ?? true
        guard busy && allowed else {
            if let old = active {
                active = nil
                last = -1
                Task { await old.end(nil, dismissalPolicy: .immediate) }
            }
            return
        }
        let value = (data["progress"] as? NSNumber)?.doubleValue ?? 0
        guard value.isFinite else { return }
        let fraction = min(1,max(0,value))
        let percent = Int(fraction * 100)
        guard percent != last else { return }
        last = percent
        let state = LauncherActivity.ContentState(detail: "Загрузка файлов", progress: fraction,
                                                  jit: data["jit"] as? String ?? "—")
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(180))
        if let active {
            Task { await active.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            active = try? Activity.request(attributes: LauncherActivity(title: "ObsidianX"), content: content)
        }
    }
}
