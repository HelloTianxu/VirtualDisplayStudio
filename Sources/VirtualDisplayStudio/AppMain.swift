import AppKit
import SwiftUI
import VirtualDisplayCore

@main
struct VirtualDisplayStudioEntry {
    static func main() {
        // Optional screenshot export mode (renders live views at 2x Retina to PNGs and exits)
        if let idx = CommandLine.arguments.firstIndex(of: "--export-screenshots"),
           idx + 1 < CommandLine.arguments.count {
            let outDir = CommandLine.arguments[idx + 1]
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                await exportShowcaseScreenshots(to: outDir)
                exit(0)
            }
            app.run()
            return
        }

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
private func exportShowcaseScreenshots(to dirPath: String) async {
    let fm = FileManager.default
    try? fm.createDirectory(atPath: dirPath, withIntermediateDirectories: true)

    let darkAppearance = NSAppearance(named: .darkAqua)!
    NSApp.appearance = darkAppearance

    let state = AppState.shared
    state.refreshNow()
    try? await Task.sleep(nanoseconds: 400_000_000)

    // Populate clean runtime summary lines if exported from a secondary inspection process
    if state.engineLogs.isEmpty, let main = state.liveDisplays.first(where: { $0.isMain }) {
        state.engineLogs = [
            "[23:02:18] 已创建虚拟显示器 '\(main.name)' -> displayID=\(main.displayID), maxPx=\(main.pixelWidth)x\(main.pixelHeight), hiDPI=true, modes=\(main.availableModeCount)",
            "[23:02:19] 已切换到目标模式: \(main.logicalWidth)x\(main.logicalHeight) HiDPI=\(main.scaleFactor > 1.1) @\(Int(main.refreshRate))Hz",
            "[23:02:19] 应用色彩配置 (\(main.colorSpaceName)): 成功",
            "[23:02:19] 设为系统主显示器 (displayID=\(main.displayID)): 成功"
        ]
    }

    @MainActor
    func renderView<V: View>(_ view: V, size: NSSize, filename: String, bgColor: NSColor = NSColor(srgbRed: 0.118, green: 0.118, blue: 0.125, alpha: 1.0)) async {
        let win = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.appearance = darkAppearance
        win.backgroundColor = bgColor
        win.isOpaque = true

        let wrapped = view
            .padding(.top, 4)
            .frame(width: size.width, height: size.height)
            .background(Color(nsColor: bgColor))
            .preferredColorScheme(.dark)
            .environment(\.colorScheme, .dark)

        let hosting = NSHostingView(rootView: wrapped)
        hosting.appearance = darkAppearance
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = bgColor.cgColor
        win.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        win.displayIfNeeded()

        // Allow SwiftUI async tasks / @State onAppear to settle
        try? await Task.sleep(nanoseconds: 250_000_000)
        hosting.layoutSubtreeIfNeeded()
        win.displayIfNeeded()

        let scale: CGFloat = 2.0
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * scale),
            pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return }
        rep.size = size

        // Pre-fill opaque dark background so transparent macOS vibrancy regions look native Dark Mode
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            darkAppearance.performAsCurrentDrawingAppearance {
                bgColor.setFill()
                NSRect(origin: .zero, size: size).fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        darkAppearance.performAsCurrentDrawingAppearance {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
        }

        if let png = rep.representation(using: .png, properties: [:]) {
            let outURL = URL(fileURLWithPath: dirPath).appendingPathComponent(filename)
            try? png.write(to: outURL)
            print("Saved screenshot: \(outURL.path) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
        }
    }

    // 1. Virtual Displays & Presets console
    await renderView(
        StudioWindowView(state: state, selectedTab: .displays),
        size: NSSize(width: 1060, height: 740),
        filename: "01-displays-presets.png"
    )

    // 2. Color Temperature, RGB Color Cast Curve & Banding Analyzer console
    var demoGamma = GammaTuningConfig()
    demoGamma.colorTemperature = 22    // ~5500K warm eye-care
    demoGamma.contrast = 12
    demoGamma.gamma = 6
    demoGamma.gGain = -5               // slight green cast reduction
    demoGamma.bGain = 4
    await renderView(
        StudioWindowView(state: state, selectedTab: .color, showcaseGammaOverride: demoGamma),
        size: NSSize(width: 1060, height: 790),
        filename: "02-color-temp-lut.png"
    )

    // 3. Resolution Modes & Topology console
    await renderView(
        StudioWindowView(state: state, selectedTab: .modes),
        size: NSSize(width: 1060, height: 700),
        filename: "03-modes-topology.png"
    )

    // 4. Built-in Banding & 256-Level Grayscale + RGB Gradient Test Pattern
    await renderView(
        TestPatternView(pattern: .grayscale, onClose: {}, onToggleFullscreen: {}),
        size: NSSize(width: 1060, height: 660),
        filename: "04-test-pattern-banding.png",
        bgColor: .black
    )

    // 5. Built-in Display P3 vs sRGB Wide Gamut Test Pattern
    await renderView(
        TestPatternView(pattern: .gamutP3, onClose: {}, onToggleFullscreen: {}),
        size: NSSize(width: 1060, height: 620),
        filename: "05-test-pattern-gamut.png",
        bgColor: .black
    )

    // 6. Diagnostics & LaunchAgent console
    await renderView(
        StudioWindowView(state: state, selectedTab: .diagnostics),
        size: NSSize(width: 1060, height: 740),
        filename: "06-diagnostics.png"
    )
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
            let isHiDPI = active.scaleFactor > 1.1
            if active.logicalWidth >= 7680 && isHiDPI {
                btn.title = " 8K HiDPI"
            } else if active.pixelWidth >= 7680 {
                btn.title = isHiDPI ? " 4K@8K" : " 8K"
            } else if active.pixelWidth >= 6016 {
                btn.title = isHiDPI ? " 6K HiDPI" : " 6K"
            } else if active.pixelWidth >= 5120 {
                btn.title = isHiDPI ? " 5K HiDPI" : " 5K"
            } else if active.pixelWidth >= 3840 {
                btn.title = isHiDPI ? " 4K HiDPI" : " 4K"
            } else {
                btn.title = " \(active.logicalWidth)p"
            }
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
