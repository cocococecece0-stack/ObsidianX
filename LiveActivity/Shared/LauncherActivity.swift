import ActivityKit
import Foundation

@available(iOS 16.1, *)
struct LauncherActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var detail: String
        var progress: Double?
        var jit: String
    }
    let title: String
}
