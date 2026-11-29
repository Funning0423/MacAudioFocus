import AppKit
import SwiftUI
import Combine
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let arbitrator = AudioFocusArbitrator()
    private let store = AppStateStore.shared
    private let launchManager = LaunchAtLoginManager.shared
    private let hotKeyManager = GlobalHotKeyManager.shared

    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private let rightClickMenu = NSMenu()
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var signalSources: [DispatchSourceSignal] = []

    private let launchedSilentlyAtLogin: Bool

    init(launchedSilentlyAtLogin: Bool) {
        self.launchedSilentlyAtLogin = launchedSilentlyAtLogin
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installSignalHandlers()
        installReopenNotificationObserver()

        let initKey = "HasConfiguredAutoStartV3"
        if !UserDefaults.standard.bool(forKey: initKey) {
            launchManager.setEnabled(true)
            UserDefaults.standard.set(true, forKey: initKey)
        } else {
            store.launchAtLogin = launchManager.isEnabled
        }

        configureGlobalHotKey()
        configurePopover()
        setupMenuBarIfNeeded()
        observeStoreChanges()
        UpdateManager.shared.configureAutoCheck(enabled: store.autoCheckUpdates)
        arbitrator.start()
        refreshMenuBarIcon()

        if CommandLine.arguments.contains("--open-settings") || (!launchedSilentlyAtLogin && !store.showMenuBarIcon) {
            showSettingsWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettingsWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager.unregister()
        arbitrator.stop()
        DaemonLogger.shared.log("MacAudioFocus 已正常退出")
    }

    private func configureGlobalHotKey() {
        hotKeyManager.onTrigger = { [weak self] in
            guard let self = self else { return }
            self.store.masterEnabled.toggle()
            self.refreshMenuBarIcon()
        }
        hotKeyManager.updateRegistration(enabled: store.globalHotkeyEnabled)
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        let rootView = MenuBarPopoverView(
            onOpenMainWindow: { [weak self] in
                self?.popover.performClose(nil)
                self?.showSettingsWindow()
            },
            onQuitApp: { [weak self] in
                self?.quitApp()
            }
        )
        popover.contentViewController = NSHostingController(rootView: rootView)
    }

    private func setupMenuBarIfNeeded() {
        if store.showMenuBarIcon {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.isVisible = true
            if let btn = item.button {
                btn.target = self
                btn.action = #selector(handleStatusBarButtonClick(_:))
                btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
            }
            buildRightClickMenu()
            statusItem = item
            refreshMenuBarIcon()
        } else {
            popover.performClose(nil)
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }
    }

    @objc private func handleStatusBarButtonClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            popover.performClose(nil)
            statusItem?.menu = rightClickMenu
            sender.performClick(nil)
            statusItem?.menu = nil
            return
        }

        if popover.isShown {
            popover.performClose(sender)
        } else {
            store.launchAtLogin = launchManager.isEnabled
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func buildRightClickMenu() {
        let l10n = store.l10n
        rightClickMenu.removeAllItems()
        let openStudio = NSMenuItem(title: l10n.openSettingsMenu, action: #selector(showSettingsWindow), keyEquivalent: ",")
        openStudio.target = self
        rightClickMenu.addItem(openStudio)

        let toggleMasterItem = NSMenuItem(title: l10n.toggleGuardMenu(), action: #selector(toggleMaster), keyEquivalent: "")
        toggleMasterItem.target = self
        rightClickMenu.addItem(toggleMasterItem)

        let checkUpdItem = NSMenuItem(title: l10n.checkUpdateButton, action: #selector(triggerManualUpdateCheck), keyEquivalent: "")
        checkUpdItem.target = self
        rightClickMenu.addItem(checkUpdItem)

        rightClickMenu.addItem(.separator())

        let quit = NSMenuItem(title: l10n.quitAppButton, action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        rightClickMenu.addItem(quit)
    }

    @objc private func triggerManualUpdateCheck() {
        showSettingsWindow()
        UpdateManager.shared.checkForUpdates(isManual: true)
    }

    private func observeStoreChanges() {
        store.onLanguageChanged = { [weak self] in
            self?.buildRightClickMenu()
            self?.settingsWindow?.title = self?.store.l10n.appTitle ?? "Audio Focus"
        }
        store.onMenuBarVisibilityChanged = { [weak self] in
            self?.setupMenuBarIfNeeded()
        }
        store.onHotkeySettingChanged = { [weak self] in
            guard let self = self else { return }
            self.hotKeyManager.updateRegistration(enabled: self.store.globalHotkeyEnabled)
        }
        store.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.refreshMenuBarIcon()
                }
            }
            .store(in: &cancellables)
    }

    private func refreshMenuBarIcon() {
        guard let button = statusItem?.button else { return }
        let symbolName: String
        if !store.masterEnabled {
            symbolName = "waveform.slash"
        } else if store.isMicInterrupting {
            symbolName = "mic.circle.fill"
        } else {
            symbolName = "waveform.badge.mic"
        }

        let config = NSImage.SymbolConfiguration(pointSize: 14.5, weight: .medium)
        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "音频焦点助手")?.withSymbolConfiguration(config) {
            img.isTemplate = true
            button.image = img
            button.title = ""
        } else {
            button.title = store.masterEnabled ? "🎙" : "⚪️"
        }
    }

    @objc func showSettingsWindow() {
        store.launchAtLogin = launchManager.isEnabled

        if settingsWindow == nil {
            let rootView = SettingsView(
                onToggleLaunchAtLogin: { [weak self] enabled in
                    self?.launchManager.setEnabled(enabled)
                },
                onQuitApp: { [weak self] in
                    self?.quitApp()
                }
            )
            let hostingController = NSHostingController(rootView: rootView)
            let win = NSWindow(contentViewController: hostingController)
            win.title = "音频焦点助手"
            win.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            win.isMovableByWindowBackground = true
            win.isReleasedWhenClosed = false
            win.delegate = self
            win.center()
            settingsWindow = win
        }

        statusItem?.isVisible = store.showMenuBarIcon
        settingsWindow?.level = .floating
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.settingsWindow?.level = .normal
        }
    }

    func windowWillClose(_ notification: Notification) {
        statusItem?.isVisible = store.showMenuBarIcon
    }

    @objc private func toggleMaster() {
        store.masterEnabled.toggle()
        refreshMenuBarIcon()
    }

    @objc private func quitApp() {
        popover.performClose(nil)
        hotKeyManager.unregister()
        arbitrator.stop()
        NSApp.terminate(nil)
    }

    private func installReopenNotificationObserver() {
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleExternalOpenSettingsNotification(_:)),
            name: Notification.Name("com.shineanl.mac-audio-focus.openSettings"),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
    }

    @objc private func handleExternalOpenSettingsNotification(_ note: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.showSettingsWindow()
        }
    }

    private func installSignalHandlers() {
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                self?.hotKeyManager.unregister()
                self?.arbitrator.stop()
                exit(0)
            }
            src.resume()
            signalSources.append(src)
        }
    }
}
