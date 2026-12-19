import ActivityKit
import Foundation

@available(iOS 16.2, *)
final class DownloadDisplay {
    static let shared = DownloadDisplay()
    private var last = -1
    private var installing = false
    private var observer: NSObjectProtocol?
    private init() {
        observer = NotificationCenter.default.addObserver(forName: Notification.Name("OXModStage"), object: nil, queue: .main) { [weak self] event in
            guard let self, let stage = event.object as? Int else { return }
            self.installing = stage >= 0
            let phases = [oxText("Finding version"), oxText("Downloading JAR"), oxText("Backup and installation")]
            let title = phases.indices.contains(stage) ? phases[stage] : ""
            if let done = event.userInfo?["done"] as? Int,let total = event.userInfo?["total"] as? Int,total>0,
               let rate = event.userInfo?["rate"] as? Double {
                self.refresh(["busy":true,"mod":"\(done) / \(total) · "+oxText("Mods")+String(format:" · %.1f MiB/s",rate),"progress":Double(done)/Double(total)])
            } else { self.refresh(["busy": self.installing, "mod": title, "progress": Double(stage)/3]) }
        }
    }
    private var active: Activity<LauncherActivity>?

    func refresh(_ data: NSDictionary) {
        if installing && data["mod"] == nil { return }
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
        let state = LauncherActivity.ContentState(detail: data["mod"] as? String ?? oxText("Downloading files"), progress: fraction,
                                                  jit: data["jit"] as? String ?? "—")
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(180))
        if let active {
            Task { await active.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            active = try? Activity.request(attributes: LauncherActivity(title: "ObsidianX"), content: content)
        }
    }
}
