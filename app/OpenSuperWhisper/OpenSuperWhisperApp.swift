//
//  OpenSuperWhisperApp.swift
//  OpenSuperWhisper
//
//  Created by user on 05.02.2025.
//

import AVFoundation
import SwiftUI
import AppKit
import Combine
import UniformTypeIdentifiers

@main
struct OpenSuperWhisperApp: App {
    @StateObject private var appState = AppState()
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("Speak to Paste") {
            Group {
                if !appState.hasCompletedOnboarding {
                    OnboardingView()
                } else {
                    ContentView()
                        .overlay(alignment: .top) {
                            Text("Speak to Paste")
                                .font(.headline)
                                .foregroundColor(.secondary)
                                .frame(height: 32)
                                .ignoresSafeArea(.container, edges: .top)
                                .allowsHitTesting(false)
                        }
                }
            }
            .frame(width: 450)
            .frame(minHeight: 400, maxHeight: 900)
            .environmentObject(appState)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 450, height: 650)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                Button("Settings...") {
                    if let delegate = NSApplication.shared.delegate as? AppDelegate {
                        delegate.showMainWindow()
                    }
                    NotificationCenter.default.post(name: .openSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
        .handlesExternalEvents(matching: Set(arrayLiteral: "openMainWindow"))
    }

    init() {
        _ = ShortcutManager.shared
        _ = MicrophoneService.shared
        WhisperModelManager.shared.ensureDefaultModelPresent()
    }
}

extension OpenSuperWhisperApp {
    static func startTranscriptionQueue() {
        Task { @MainActor in
            TranscriptionQueue.shared.startProcessingQueue()
        }
    }
}

class AppState: ObservableObject {
    @Published var hasCompletedOnboarding: Bool {
        didSet {
            AppPreferences.shared.hasCompletedOnboarding = hasCompletedOnboarding
        }
    }

    init() {
        var onboarding = AppPreferences.shared.hasCompletedOnboarding
        #if DEBUG
        if let force = DevConfig.shared.forceShowOnboarding {
            onboarding = !force
        }
        #endif
        self.hasCompletedOnboarding = onboarding
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    private var statusItem: NSStatusItem?
    private var mainWindow: NSWindow?
    private var languageMenuItem: NSMenuItem?
    private var languageSubmenu: NSMenu?
    private var languageItems: [NSMenuItem] = []
    private var copyLastItem: NSMenuItem?
    private var alwaysCopyItem: NSMenuItem?
    private var lastRouteItem: NSMenuItem?
    private var updateItem: NSMenuItem?
    private var updateSeparator: NSMenuItem?
    private var checkForUpdatesItem: NSMenuItem?
    private static let quickLanguages = ["auto", "he", "en"]
    private static let quickLanguageTitles = ["auto": "Auto (Hebrew + English)", "he": "Hebrew", "en": "English"]
    private static let quickLanguageIcons = ["auto": "wand.and.stars", "he": "character.he", "en": "character"]

    /// An SF Symbol for a status bar menu row.
    private static func menuIcon(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    private static func languageMenuTitle(for languageCode: String) -> String {
        let label: String
        if languageCode == "auto" {
            label = "Auto (He + En)"
        } else {
            label = quickLanguageTitles[languageCode] ?? LanguageUtil.languageNames[languageCode] ?? languageCode
        }
        return "Language: \(label)"
    }
    private var microphoneService = MicrophoneService.shared
    private var microphoneObservers = Set<AnyCancellable>()
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
        setupStatusBarItem()
        
        if let window = NSApplication.shared.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) }) ?? NSApplication.shared.windows.first {
            self.mainWindow = window
            window.delegate = self
            
            window.minSize = NSSize(width: 450, height: 400)
            window.maxSize = NSSize(width: 450, height: 900)
        }
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(languagePreferenceChanged),
            name: .appPreferencesLanguageChanged,
            object: nil
        )
        
        OpenSuperWhisperApp.startTranscriptionQueue()
        observeMicrophoneChanges()
        Updater.shared.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        let url = URL(fileURLWithPath: filename)
        guard isAudioFile(url) else {
            return false
        }

        queueAudioURLs([url])
        return true
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let audioURLs = filenames
            .map { URL(fileURLWithPath: $0) }
            .filter { isAudioFile($0) }

        sender.reply(toOpenOrPrint: audioURLs.isEmpty ? .failure : .success)
        queueAudioURLs(audioURLs)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let audioURLs = urls.filter { isAudioFile($0) }
        queueAudioURLs(audioURLs)
    }

    private func queueAudioURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }

        Task { @MainActor in
            showMainWindow()

            for url in urls {
                await TranscriptionQueue.shared.addFileToQueue(url: url)
            }
        }
    }

    private func isAudioFile(_ url: URL) -> Bool {
        if let contentType = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType {
            return contentType.conforms(to: .audio)
        }
        return UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) ?? false
    }
    
    private func observeMicrophoneChanges() {
        microphoneService.$availableMicrophones
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusBarMenu()
            }
            .store(in: &microphoneObservers)
        microphoneService.$currentMicrophone
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusBarMenu()
            }
            .store(in: &microphoneObservers)
    }
    
    private func setupStatusBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        
        if let button = statusItem?.button {
            if let iconImage = NSImage(named: "tray_icon") {
                iconImage.size = NSSize(width: 18, height: 18)
                iconImage.isTemplate = true
                button.image = iconImage
            } else {
                button.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Speak to Paste")
            }
        }
        
        updateStatusBarMenu()
    }
    
    private func updateStatusBarMenu() {
        let menu = NSMenu()
        
        menu.autoenablesItems = false
        let update = NSMenuItem(title: "", action: #selector(updateApp), keyEquivalent: "")
        update.target = self
        update.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        update.isHidden = true
        menu.addItem(update)
        updateItem = update
        let separator = NSMenuItem.separator()
        separator.isHidden = true
        menu.addItem(separator)
        updateSeparator = separator
        let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Speak to Paste"
        let openItem = NSMenuItem(title: appName, action: #selector(openApp), keyEquivalent: "o")
        // The app's own icon at menu size, for the row that opens the app.
        if let appIcon = NSApp.applicationIconImage?.copy() as? NSImage {
            appIcon.size = NSSize(width: 16, height: 16)
            openItem.image = appIcon
        }
        menu.addItem(openItem)

        menu.addItem(NSMenuItem.separator())
        let copyItem = NSMenuItem(title: "Copy Last Transcription", action: #selector(copyLastTranscription), keyEquivalent: "")
        copyItem.target = self
        copyItem.image = Self.menuIcon("doc.on.clipboard")
        menu.addItem(copyItem)
        copyLastItem = copyItem
        let alwaysCopy = NSMenuItem(title: "Always Copy to Clipboard", action: #selector(toggleAlwaysCopyToClipboard), keyEquivalent: "")
        alwaysCopy.target = self
        alwaysCopy.state = AppPreferences.shared.alwaysCopyToClipboard ? .on : .off
        alwaysCopy.toolTip = "Keep every transcription in the clipboard after pasting, instead of restoring your previous clipboard."
        alwaysCopy.image = Self.menuIcon("clipboard")
        menu.addItem(alwaysCopy)
        alwaysCopyItem = alwaysCopy
        let routeItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        routeItem.isEnabled = false
        routeItem.isHidden = true
        routeItem.image = Self.menuIcon("info.circle")
        menu.addItem(routeItem)
        lastRouteItem = routeItem

        menu.addItem(NSMenuItem.separator())
        let langMenuItem = NSMenuItem(
            title: Self.languageMenuTitle(for: AppPreferences.shared.whisperLanguage),
            action: nil,
            keyEquivalent: ""
        )
        langMenuItem.image = Self.menuIcon("globe")
        let langSubmenu = NSMenu()
        languageItems = []
        for languageCode in Self.quickLanguages {
            let item = makeLanguageItem(languageCode, title: Self.quickLanguageTitles[languageCode] ?? languageCode)
            item.image = Self.quickLanguageIcons[languageCode].flatMap { Self.menuIcon($0) }
            langSubmenu.addItem(item)
        }
        langMenuItem.submenu = langSubmenu
        menu.addItem(langMenuItem)
        languageMenuItem = langMenuItem
        languageSubmenu = langSubmenu
        
        menu.addItem(NSMenuItem.separator())
        
        let microphoneMenu = NSMenuItem(title: "Microphone", action: nil, keyEquivalent: "")
        microphoneMenu.image = Self.menuIcon("mic")
        let submenu = NSMenu()
        
        let microphones = microphoneService.availableMicrophones
        let currentMic = microphoneService.currentMicrophone
        
        if microphones.isEmpty {
            let noDeviceItem = NSMenuItem(title: "No microphones available", action: nil, keyEquivalent: "")
            noDeviceItem.isEnabled = false
            submenu.addItem(noDeviceItem)
        } else {
            let builtInMicrophones = microphones.filter { $0.isBuiltIn }
            let externalMicrophones = microphones.filter { !$0.isBuiltIn }
            
            for microphone in builtInMicrophones {
                let item = NSMenuItem(
                    title: microphone.displayName,
                    action: #selector(selectMicrophone(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = microphone
                
                if let current = currentMic, current.id == microphone.id {
                    item.state = .on
                }
                
                submenu.addItem(item)
            }
            
            if !builtInMicrophones.isEmpty && !externalMicrophones.isEmpty {
                submenu.addItem(NSMenuItem.separator())
            }
            
            for microphone in externalMicrophones {
                let item = NSMenuItem(
                    title: microphone.displayName,
                    action: #selector(selectMicrophone(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = microphone
                
                if let current = currentMic, current.id == microphone.id {
                    item.state = .on
                }
                
                submenu.addItem(item)
            }
        }
        
        microphoneMenu.submenu = submenu
        menu.addItem(microphoneMenu)
        
        menu.addItem(NSMenuItem.separator())
        let checkItem = NSMenuItem(title: "Check for Updates", action: #selector(toggleUpdateCheck), keyEquivalent: "")
        checkItem.target = self
        checkItem.image = Self.menuIcon("arrow.triangle.2.circlepath")
        menu.addItem(checkItem)
        checkForUpdatesItem = checkItem
        let quitItem = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.image = Self.menuIcon("power")
        menu.addItem(quitItem)
        
        menu.delegate = self
        statusItem?.menu = menu
    }

    @objc private func selectMicrophone(_ sender: NSMenuItem) {
        guard let device = sender.representedObject as? MicrophoneService.AudioDevice else { return }
        microphoneService.selectMicrophone(device)
        updateStatusBarMenu()
    }
    
    @objc private func openApp() {
        showMainWindow()
    }
    
    @MainActor @objc private func updateApp() {
        Updater.shared.confirmAndUpdate()
    }

    @MainActor @objc private func toggleUpdateCheck() {
        Updater.shared.enabled.toggle()
    }

    @MainActor private func refreshUpdateItems() {
        let updater = Updater.shared
        checkForUpdatesItem?.state = updater.enabled ? .on : .off
        guard let version = updater.available else {
            updateItem?.isHidden = true
            updateSeparator?.isHidden = true
            return
        }
        let activity = updater.activity
        updateItem?.title = UpdatePolicy.menuTitle(version: version, updating: updater.updating, activity: activity)
        updateItem?.isEnabled = UpdatePolicy.canStartUpdate(available: version, updating: updater.updating, activity: activity)
        updateItem?.isHidden = false
        updateSeparator?.isHidden = false
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
    
    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let languageCode = sender.representedObject as? String else { return }
        AppPreferences.shared.whisperLanguage = languageCode
        NotificationCenter.default.post(name: .appPreferencesLanguageChanged, object: nil)
    }
    
    @objc private func languagePreferenceChanged() {
        updateLanguageMenuSelection()
    }
    
    private func updateLanguageMenuSelection() {
        let currentLanguage = AppPreferences.shared.whisperLanguage
        languageMenuItem?.title = Self.languageMenuTitle(for: currentLanguage)
        for item in languageItems {
            if let languageCode = item.representedObject as? String {
                item.state = (languageCode == currentLanguage) ? .on : .off
            }
        }
    }

    private func makeLanguageItem(_ languageCode: String, title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(selectLanguage(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = languageCode
        item.state = AppPreferences.shared.whisperLanguage == languageCode ? .on : .off
        languageItems.append(item)
        return item
    }

    @MainActor @objc private func copyLastTranscription() {
        guard let text = RecordingStore.shared.latestCompletedRecording()?.transcription else { return }
        ClipboardUtil.copyToClipboard(text)
    }

    @objc private func toggleAlwaysCopyToClipboard() {
        let newValue = !AppPreferences.shared.alwaysCopyToClipboard
        AppPreferences.shared.alwaysCopyToClipboard = newValue
        alwaysCopyItem?.state = newValue ? .on : .off
        NotificationCenter.default.post(name: .appPreferencesAlwaysCopyChanged, object: nil)
    }
    
    func showMainWindow() {
        if let window = mainWindow {
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            NSApplication.shared.activate(ignoringOtherApps: true)
        } else {
            let url = URL(string: "openSuperWhisper://openMainWindow")!
            NSWorkspace.shared.open(url)
        }
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
    }
    
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        return NSSize(width: 450, height: frameSize.height)
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        MainActor.assumeIsolated { refreshUpdateItems() }
        updateLanguageMenuSelection()
        alwaysCopyItem?.state = AppPreferences.shared.alwaysCopyToClipboard ? .on : .off
        let latest = RecordingStore.shared.latestCompletedRecording()
        copyLastItem?.isEnabled = latest != nil
        if let label = latest?.routeLabel {
            lastRouteItem?.title = "Last: \(label)"
            lastRouteItem?.isHidden = false
        } else {
            lastRouteItem?.isHidden = true
        }
    }
}
