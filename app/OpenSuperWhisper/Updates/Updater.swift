// Update check and one-click update.
// When it opens and once a day, Speak to Paste reads the version that the install command would install
// (APP_VERSION in install.sh on GitHub) and compares it with its own. That request is the only one it sends, and
// "Check for Updates" in the menu turns it off. "Update" runs that same install command: the app closes once no
// dictation is in progress, the installer replaces it (settings and models stay) and opens it again.

import AppKit
import Foundation
import UserNotifications

@MainActor
final class Updater {
    static let shared = Updater()

    static let installScript = URL(string: "https://raw.githubusercontent.com/shacharPash/speak-to-paste/main/install.sh")!
    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    static let checkEvery: TimeInterval = 24 * 3600
    /// The installer's exit code for "the app stayed busy with a dictation, try again later".
    static let installerBusyCode: Int32 = 75

    private static let dataDir: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return support.appendingPathComponent(Bundle.main.bundleIdentifier ?? "io.github.shacharpash.opensuperwhisper-he-en")
    }()
    /// Left by the installer: close at the next idle moment so it can replace the app.
    static let quitRequestFlag = dataDir.appendingPathComponent("quit-request")
    /// Left by the installer when an update it started from the app failed after closing it.
    static let updateFailedFlag = dataDir.appendingPathComponent("update-failed")
    static let log = dataDir.appendingPathComponent("update.log")

    private(set) var available: String?
    private(set) var updating = false
    private var quitting = false
    private var started = false
    private let defaults = UserDefaults.standard

    var enabled: Bool {
        get { defaults.object(forKey: "checkForUpdates") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "checkForUpdates")
            if newValue { check() } else { available = nil }
        }
    }

    /// To try a release before it is published, point these at local copies:
    /// `defaults write io.github.shacharpash.opensuperwhisper-he-en updateScript file:///…/install.sh` and
    /// `defaults write io.github.shacharpash.opensuperwhisper-he-en updateZipURL file:///…/Speak-to-Paste-….zip`.
    private var script: URL { defaults.string(forKey: "updateScript").flatMap(URL.init(string:)) ?? Self.installScript }

    private init() {}

    var activity: AppActivity {
        let recorder = AudioRecorder.shared
        return AppActivity(
            recording: recorder.isRecording || recorder.isConnecting,
            dictating: IndicatorWindowManager.shared.viewModel != nil,
            transcribing: TranscriptionService.shared.isTranscribing || TranscriptionQueue.shared.isProcessing
        )
    }

    func start() {
        guard !started, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        started = true
        try? FileManager.default.removeItem(at: Self.quitRequestFlag)
        announceUpdate()
        if FileManager.default.fileExists(atPath: Self.updateFailedFlag.path) {
            try? FileManager.default.removeItem(at: Self.updateFailedFlag)
            Self.notify("Speak to Paste was not updated",
                        "The update did not finish, so Speak to Paste opened as it was. The details are in \(Self.log.path).")
        }
        if enabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.check() }
        }
        // .common: keeps running while the menu is open, so the installer's close request is not held up by it.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private var ticks = 0

    private func tick() {
        let requested = FileManager.default.fileExists(atPath: Self.quitRequestFlag.path)
        if !quitting && UpdatePolicy.shouldQuitForUpdate(requested: requested, activity: activity) {
            quitting = true
            NSApp.terminate(nil)
            return
        }
        ticks += 1
        guard ticks % 60 == 0 else { return }
        let last = defaults.double(forKey: "lastUpdateCheck")
        if enabled && Date().timeIntervalSince1970 - last >= Self.checkEvery { check() }
        notifyIfDue()
    }

    func check() {
        guard enabled else { return }
        // Until it answers, the next try is in an hour (offline, GitHub down), not in a day.
        defaults.set(Date().timeIntervalSince1970 - Self.checkEvery + 3600, forKey: "lastUpdateCheck")
        Task {
            guard let text = await fetchScript(), let version = UpdatePolicy.pinnedVersion(inInstallScript: text),
                  enabled else { return }
            defaults.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
            available = UpdatePolicy.isNewer(version, than: Self.current) ? version : nil
            notifyIfDue()
        }
    }

    private func fetchScript() async -> String? {
        let request = URLRequest(url: script, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func notifyIfDue() {
        let notified = defaults.string(forKey: "notifiedUpdateVersion")
        guard UpdatePolicy.shouldNotify(available: available, notified: notified, activity: activity),
              let version = available else { return }
        defaults.set(version, forKey: "notifiedUpdateVersion")
        Self.notify("Speak to Paste \(version) is available",
                    "Choose Update in the Speak to Paste menu (the parrot in the menu bar). It takes under a minute.")
    }

    /// The first launch after an update says so.
    private func announceUpdate() {
        let last = defaults.string(forKey: "lastRunVersion")
        defaults.set(Self.current, forKey: "lastRunVersion")
        guard let last, UpdatePolicy.isNewer(Self.current, than: last) else { return }
        Self.notify("Speak to Paste updated to \(Self.current)",
                    "Your settings and your Microphone and Accessibility permissions stay as they were.")
    }

    static func notify(_ title: String, _ body: String) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    func confirmAndUpdate() {
        guard let version = available,
              UpdatePolicy.canStartUpdate(available: available, updating: updating, activity: activity) else { return }
        let alert = NSAlert()
        alert.messageText = "Update Speak to Paste to \(version)?"
        alert.informativeText = "Speak to Paste closes, updates and opens again by itself, in under a minute. "
            + "Your settings, models and Microphone and Accessibility permissions stay as they are."
        alert.addButton(withTitle: "Update")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        // A dictation can start while the dialog is open.
        guard alert.runModal() == .alertFirstButtonReturn,
              UpdatePolicy.canStartUpdate(available: available, updating: updating, activity: activity) else { return }
        updating = true
        Task { await run() }
    }

    private func run() async {
        guard let text = await fetchScript(), UpdatePolicy.pinnedVersion(inInstallScript: text) != nil else {
            return fail("Could not download the update. Check your internet connection and try again.")
        }
        let dir = Self.dataDir.appendingPathComponent("update")
        let file = dir.appendingPathComponent("install.sh")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        } catch {
            return fail("Could not save the update: \(error.localizedDescription)")
        }
        let process = Process()
        // nohup: the installer keeps going after it closes the app.
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        process.arguments = ["/bin/bash", file.path]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        env["SPEAK_TO_PASTE_FROM_APP"] = "1"
        if let zip = defaults.string(forKey: "updateZipURL") { env["SPEAK_TO_PASTE_APP_ZIP_URL"] = zip }
        process.environment = env
        FileManager.default.createFile(atPath: Self.log.path, contents: nil)
        let out = try? FileHandle(forWritingTo: Self.log)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = out
        // Reaching this means the app is still open: the installer stopped before it closed it. When it stopped
        // because a dictation kept the app busy, the Update item simply stays for another try.
        process.terminationHandler = { proc in
            let status = proc.terminationStatus
            Task { @MainActor in
                self.updating = false
                if status != 0 && status != Self.installerBusyCode {
                    self.fail("The update did not finish. The details are in \(Self.log.path).")
                }
            }
        }
        do {
            try process.run()
        } catch {
            fail("Could not start the update: \(error.localizedDescription)")
        }
    }

    private func fail(_ message: String) {
        updating = false
        let alert = NSAlert()
        alert.messageText = "Speak to Paste was not updated"
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
