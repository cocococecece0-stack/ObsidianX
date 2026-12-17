import ActivityKit
import Foundation

struct LauncherActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var detail: String
        var progress: Double?
        var jit: String
    }
    let title: String
}
