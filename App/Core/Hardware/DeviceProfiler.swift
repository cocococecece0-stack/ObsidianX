import Foundation
import Darwin
import os

struct DeviceProfiler {
    let identifier: String
    let model: String
    let chip: String
    let physicalMiB: Int
    let availableMiB: Int

    static func current() -> Self {
        var system = utsname()
        uname(&system)
        let id = withUnsafeBytes(of: &system.machine) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        let entry = hardware[id]
        return Self(identifier: id, model: entry?.0 ?? id, chip: entry?.1 ?? "Не определён",
                    physicalMiB: Int(ProcessInfo.processInfo.physicalMemory / 1_048_576),
                    availableMiB: Int(os_proc_available_memory() / 1_048_576))
    }

    func plan(java: JavaMajor, profile: PowerProfile, heat: Heat, mode: ExecutionMode) -> LaunchPolicy? {
        LaunchPolicy.calculate(physical: physicalMiB, available: availableMiB, java: java,
                               profile: profile, heat: heat, mode: mode)
    }

    // hw.machine identifies a device, not a CPU. Never guess for future identifiers.
    private static let hardware: [String: (String, String)] = [
        "iPhone11,2": ("iPhone XS", "A12 Bionic"),
        "iPhone11,4": ("iPhone XS Max", "A12 Bionic"),
        "iPhone11,6": ("iPhone XS Max", "A12 Bionic"),
        "iPhone11,8": ("iPhone XR", "A12 Bionic"),
        "iPhone12,1": ("iPhone 11", "A13 Bionic"),
        "iPhone12,3": ("iPhone 11 Pro", "A13 Bionic"),
        "iPhone12,5": ("iPhone 11 Pro Max", "A13 Bionic"),
        "iPhone12,8": ("iPhone SE 2", "A13 Bionic"),
        "iPhone13,1": ("iPhone 12 mini", "A14 Bionic"),
        "iPhone13,2": ("iPhone 12", "A14 Bionic"),
        "iPhone13,3": ("iPhone 12 Pro", "A14 Bionic"),
        "iPhone13,4": ("iPhone 12 Pro Max", "A14 Bionic"),
        "iPhone14,2": ("iPhone 13 Pro", "A15 Bionic"),
        "iPhone14,3": ("iPhone 13 Pro Max", "A15 Bionic"),
        "iPhone14,4": ("iPhone 13 mini", "A15 Bionic"),
        "iPhone14,5": ("iPhone 13", "A15 Bionic"),
        "iPhone14,6": ("iPhone SE 3", "A15 Bionic"),
        "iPhone14,7": ("iPhone 14", "A15 Bionic"),
        "iPhone14,8": ("iPhone 14 Plus", "A15 Bionic"),
        "iPhone15,2": ("iPhone 14 Pro", "A16 Bionic"),
        "iPhone15,3": ("iPhone 14 Pro Max", "A16 Bionic"),
        "iPhone15,4": ("iPhone 15", "A16 Bionic"),
        "iPhone15,5": ("iPhone 15 Plus", "A16 Bionic"),
        "iPhone16,1": ("iPhone 15 Pro", "A17 Pro"),
        "iPhone16,2": ("iPhone 15 Pro Max", "A17 Pro"),
        "iPhone17,1": ("iPhone 16 Pro", "A18 Pro"),
        "iPhone17,2": ("iPhone 16 Pro Max", "A18 Pro"),
        "iPhone17,3": ("iPhone 16", "A18"),
        "iPhone17,4": ("iPhone 16 Plus", "A18"),
        "iPhone17,5": ("iPhone 16e", "A18"),
        "iPhone18,1": ("iPhone 17 Pro", "A19 Pro"),
        "iPhone18,2": ("iPhone 17 Pro Max", "A19 Pro"),
        "iPhone18,3": ("iPhone 17", "A19"),
        "iPhone18,4": ("iPhone Air", "A19 Pro"),
        "iPhone18,5": ("iPhone 17e", "A19")
    ]
}
