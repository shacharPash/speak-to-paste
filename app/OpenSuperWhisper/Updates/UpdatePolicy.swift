import Foundation

/// What the app is doing right now, as far as an update is concerned.
struct AppActivity: Equatable {
    /// The microphone is recording, or connecting to start.
    var recording = false
    /// The dictation indicator is on screen: recording, transcribing or pasting.
    var dictating = false
    /// A transcription runs: a dictation, a dropped file or a recording transcribed again.
    var transcribing = false

    static let idle = AppActivity()

    var isIdle: Bool { !recording && !dictating && !transcribing }
}

/// The rules of the in-app update, kept free of AppKit so they can be tested on their own.
enum UpdatePolicy {
    /// The version the install command would install: the `APP_VERSION="…"` line of install.sh.
    static func pinnedVersion(inInstallScript script: String) -> String? {
        guard script.hasPrefix("#!/bin/bash"),
              let match = script.range(of: #"(?m)^APP_VERSION="[0-9]+(\.[0-9]+)*"$"#, options: .regularExpression)
        else { return nil }
        return String(script[match].dropFirst("APP_VERSION=\"".count).dropLast())
    }

    /// Compares dotted versions part by part; a missing part counts as 0, so 0.1.0 equals 0.1.0.0.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    private static func parts(_ version: String) -> [Int] {
        version.split(separator: ".").map { part in Int(part.prefix { $0.isNumber }) ?? 0 }
    }

    /// One notification per new version, and only once the app is idle: never while you dictate.
    static func shouldNotify(available: String?, notified: String?, activity: AppActivity) -> Bool {
        guard let available else { return false }
        return available != notified && activity.isIdle
    }

    /// The Update item starts an update only while idle, and only one at a time.
    static func canStartUpdate(available: String?, updating: Bool, activity: AppActivity) -> Bool {
        available != nil && !updating && activity.isIdle
    }

    /// The installer asks the app to close by leaving a file. A dictation in progress finishes first; the app
    /// closes at the first idle moment while the request is still there. The installer removes the request when
    /// it gives up waiting, and the app then stays open.
    static func shouldQuitForUpdate(requested: Bool, activity: AppActivity) -> Bool {
        requested && activity.isIdle
    }

    static func menuTitle(version: String, updating: Bool, activity: AppActivity) -> String {
        if updating { return "Updating Speak to Paste…" }
        if !activity.isIdle { return "Update to Speak to Paste \(version) (after this dictation)" }
        return "Update to Speak to Paste \(version)…"
    }
}
