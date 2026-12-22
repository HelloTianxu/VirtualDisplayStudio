import AppKit
import SwiftUI
import VirtualDisplayCore

@main
struct VirtualDisplayStudioEntry {
    static func main() {
        // Single-instance check: if another instance is already listening on control.sock,
        // ask it to show its UI window and exit cleanly.
        if let pong = ControlSocketClient.send(ControlRequest(command: "ping")), pong.ok {
            if !CommandLine.arguments.contains("--background") {
                _ = ControlSocketClient.send(ControlRequest(command: "open-ui"))
            }
            return
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // Menu bar app (no Dock clutter; shows cleanly when console opens)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var studioWindow: NSWindow?
    private var testPatternWindow: NSWindow?
    private let state = AppState.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()

        state.onOpenMainWindow = { [weak self] in
            self?.openStudioWindow()
        }
        state.onOpenTestPattern = { [weak self] displayID in
            self?.openTestPatternWindow(targetDisplayID: displayID)
        }
        state.onMenuNeedsRebuild = { [weak self] in
            self?.updateStatusButtonTitle()
        }

        state.bootstrap()

        // If launched interactively with `--open-ui`, open the tuning console right away
        if CommandLine.arguments.contains("--open-ui") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.openStudioWindow()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        state.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Menu Bar Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            let image = NSImage(systemSymbolName: "display.2", accessibilityDescription: "VirtualDisplay Studio")
            image?.isTemplate = true
            btn.image = image
            btn.imagePosition = .imageLeading
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateStatusButtonTitle()
    }

    private func updateStatusButtonTitle() {
        guard let btn = statusItem?.button else { return }
        if state.config.showMenuBarResolution,
           let active = state.liveDisplays.first(where: { $0.isManagedVirtual }) ?? state.liveDisplays.first(where: { $0.isMain }) {
            let tag = active.pixelWidth >= 5120 ? "5K" : (active.pixelWidth >= 3840 ? "4K" : "\(active.pixelWidth)p")
            let dpi = active.scaleFactor > 1.1 ? " HiDPI" : ""
            btn.title = " \(tag)\(dpi)"
        } else {
            btn.title = ""
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        state.refreshNow()

        // Header summary
        if let main = state.liveDisplays.first(where: { $0.isMain }) {
            let hiTag = main.scaleFactor > 1.1 ? "HiDPI" : "1x"
            let title = "主屏: \(main.name) (\(main.logicalWidth)×\(main.logicalHeight) \(hiTag) · \(main.pixelWidth)×\(main.pixelHeight)px)"
            let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
        }

        menu.addItem(.separator())

        // Virtual display profile toggles
        for profile in state.config.profiles {
            let active = state.isProfileActive(profile.id)
            let item = NSMenuItem(
                title: "\(active ? "● " : "○ ")\(profile.name) (\(profile.maxPixelsWide)×\(profile.maxPixelsHigh))",
                action: #selector(toggleProfileFromMenu(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = profile.id
            item.state = active ? .on : .off
            menu.addItem(item)
        }

        // Quick Resolution Switcher for active managed virtual display
        if let managed = state.liveDisplays.first(where: { $0.isManagedVirtual }) {
            let modesItem = NSMenuItem(title: "快速切换分辨率", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for mode in managed.modes.prefix(16) {
                let mi = NSMenuItem(title: mode.label, action: #selector(switchModeFromMenu(_:)), keyEquivalent: "")
                mi.target = self
                mi.state = mode.isCurrent ? .on : .off
                mi.representedObject = (managed.displayID, mode)
                sub.addItem(mi)
            }
            modesItem.submenu = sub
            menu.addItem(modesItem)
        }

        // Quick Presets submenu
        let presetsItem = NSMenuItem(title: "一键应用画质预设", action: nil, keyEquivalent: "")
        let presetSub = NSMenu()
        for preset in VirtualDisplayPresetKind.allCases {
            let pi = NSMenuItem(title: preset.title, action: #selector(applyPresetFromMenu(_:)), keyEquivalent: "")
            pi.target = self
            pi.representedObject = preset
            presetSub.addItem(pi)
        }
        presetsItem.submenu = presetSub
        menu.addItem(presetsItem)

        menu.addItem(.separator())

        let openItem = NSMenuItem(title: "打开完整调试控制台…", action: #selector(openStudioWindow), keyEquivalent: ",")
        openItem.target = self
        menu.addItem(openItem)

        let patternItem = NSMenuItem(title: "打开画质与清晰度测试图", action: #selector(openTestPatternMenuAction), keyEquivalent: "t")
        patternItem.target = self
        menu.addItem(patternItem)

        let loginItem = NSMenuItem(title: "登录时自动启动", action: #selector(toggleLaunchAtLoginFromMenu), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = state.launchAtLogin ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 VirtualDisplay Studio", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func toggleProfileFromMenu(_ sender: NSMenuItem) {
        guard let pid = sender.representedObject as? UUID else { return }
        Task {
            if state.isProfileActive(pid) {
                await state.disconnectProfile(pid)
            } else {
                await state.connectProfile(pid)
            }
        }
    }

    @objc private func switchModeFromMenu(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? (CGDirectDisplayID, DisplayModeSnapshot) else { return }
        state.switchMode(pair.1, on: pair.0)
    }

    @objc private func applyPresetFromMenu(_ sender: NSMenuItem) {
        guard let preset = sender.representedObject as? VirtualDisplayPresetKind else { return }
        Task {
            await state.applyPresetToSelected(preset)
        }
    }

    @objc private func toggleLaunchAtLoginFromMenu() {
        state.toggleLaunchAtLogin(!state.launchAtLogin)
    }

    @objc private func openTestPatternMenuAction() {
        openTestPatternWindow(targetDisplayID: state.selectedDisplayID)
    }

    @objc func openStudioWindow() {
        if let existing = studioWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = StudioWindowView(state: state)
        let hosting = NSHostingController(rootView: rootView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "VirtualDisplay Studio — 虚拟显示器调试控制台"
        win.setContentSize(NSSize(width: 960, height: 680))
        win.minSize = NSSize(width: 820, height: 580)
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self

        studioWindow = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func openTestPatternWindow(targetDisplayID: CGDirectDisplayID?) {
        let targetScreen: NSScreen? = {
            if let did = targetDisplayID {
                return NSScreen.screens.first { s in
                    (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == did
                }
            }
            return NSScreen.main ?? NSScreen.screens.first
        }()

        if let existing = testPatternWindow {
            if let frame = targetScreen?.visibleFrame {
                existing.setFrame(frame.insetBy(dx: 40, dy: 40), display: true)
            }
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let view = TestPatternView(onClose: { [weak self] in
            self?.testPatternWindow?.close()
        }, onToggleFullscreen: { [weak self] in
            self?.testPatternWindow?.toggleFullScreen(nil)
        })
        let hosting = NSHostingController(rootView: view)
        let win = NSWindow(contentViewController: hosting)
        win.title = "VirtualDisplay Studio — 画质与清晰度测试图"
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        if let frame = targetScreen?.visibleFrame {
            win.setFrame(frame.insetBy(dx: 40, dy: 40), display: true)
        } else {
            win.setContentSize(NSSize(width: 1280, height: 720))
            win.center()
        }
        win.isReleasedWhenClosed = false
        testPatternWindow = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
