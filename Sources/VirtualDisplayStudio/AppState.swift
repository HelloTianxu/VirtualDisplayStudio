import Foundation
import AppKit
import CoreGraphics
import Combine
import VirtualDisplayCore

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var config: AppConfiguration
    @Published var liveDisplays: [LiveDisplayDiagnostics] = []
    @Published var selectedProfileID: UUID?
    @Published var selectedDisplayID: CGDirectDisplayID?
    @Published var availableICCProfiles: [ICCProfileItem] = []
    @Published var launchAtLogin: Bool = false
    @Published var statusBanner: String?
    @Published var isBusy: Bool = false
    @Published var engineLogs: [String] = []

    var onOpenMainWindow: (() -> Void)?
    var onOpenTestPattern: ((CGDirectDisplayID?) -> Void)?
    var onMenuNeedsRebuild: (() -> Void)?

    private var ipcServer: ControlSocketServer?
    private var refreshDebounceTask: Task<Void, Never>?

    private init() {
        let loaded = ConfigStore.shared.load()
        self.config = loaded
        self.selectedProfileID = loaded.profiles.first?.id
        self.launchAtLogin = ConfigStore.shared.isLaunchAtLoginEnabled

        VirtualDisplayEngine.shared.onDisplayTopologyChanged = { [weak self] in
            self?.scheduleRefresh()
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.scheduleRefresh()
            }
        }
    }

    func bootstrap() {
        refreshNow()
        startIPCServer()

        // Auto-connect configured virtual displays after brief settle
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            for profile in self.config.profiles where profile.autoConnect {
                if !VirtualDisplayEngine.shared.isActive(profile.id) {
                    _ = await VirtualDisplayEngine.shared.createOrRecreate(profile: profile)
                }
            }
            self.refreshNow()
        }
    }

    func shutdown() {
        ipcServer?.stop()
        VirtualDisplayEngine.shared.destroyAll()
        GammaLUTController.shared.resetAllDisplays()
    }

    // MARK: - Refresh & Diagnostics

    func scheduleRefresh() {
        refreshDebounceTask?.cancel()
        refreshDebounceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self.refreshNow()
        }
    }

    func refreshNow() {
        liveDisplays = DisplayDiagnostics.shared.captureAll()
        engineLogs = VirtualDisplayEngine.shared.lastLogMessages
        launchAtLogin = ConfigStore.shared.isLaunchAtLoginEnabled

        if let curID = selectedDisplayID, !liveDisplays.contains(where: { $0.displayID == curID }) {
            selectedDisplayID = nil
        }
        if selectedDisplayID == nil {
            selectedDisplayID = liveDisplays.first(where: { $0.isManagedVirtual })?.displayID
                ?? liveDisplays.first(where: { $0.isMain })?.displayID
                ?? liveDisplays.first?.displayID
        }
        if let selID = selectedDisplayID, let diag = liveDisplays.first(where: { $0.displayID == selID }) {
            let uuid = diag.uuid
            DispatchQueue.global(qos: .userInitiated).async {
                let profiles = ColorProfileController.shared.enumerateSafeProfiles(for: uuid)
                DispatchQueue.main.async {
                    self.availableICCProfiles = profiles
                }
            }
        }
        onMenuNeedsRebuild?()
    }

    func setBanner(_ msg: String) {
        statusBanner = msg
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if self.statusBanner == msg {
                self.statusBanner = nil
            }
        }
    }

    // MARK: - Profile Accessors

    var selectedProfile: VirtualDisplayProfile? {
        guard let id = selectedProfileID else { return config.profiles.first }
        return config.profiles.first(where: { $0.id == id }) ?? config.profiles.first
    }

    var selectedLiveDisplay: LiveDisplayDiagnostics? {
        guard let id = selectedDisplayID else { return liveDisplays.first }
        return liveDisplays.first(where: { $0.displayID == id }) ?? liveDisplays.first
    }

    func isProfileActive(_ id: UUID) -> Bool {
        if VirtualDisplayEngine.shared.isActive(id) { return true }
        guard let profile = config.profiles.first(where: { $0.id == id }) else { return false }
        return liveDisplays.contains {
            $0.vendorID == VirtualDisplayProfile.vendorID &&
            $0.productID == profile.productID &&
            $0.serialNumber == profile.serialNumber
        }
    }

    func activeDisplayID(for profileID: UUID) -> CGDirectDisplayID? {
        if let id = VirtualDisplayEngine.shared.displayID(for: profileID) { return id }
        guard let profile = config.profiles.first(where: { $0.id == profileID }) else { return nil }
        return liveDisplays.first {
            $0.vendorID == VirtualDisplayProfile.vendorID &&
            $0.productID == profile.productID &&
            $0.serialNumber == profile.serialNumber
        }?.displayID
    }

    // MARK: - Profile Actions

    func saveConfig() {
        ConfigStore.shared.save(config)
        onMenuNeedsRebuild?()
    }

    func addProfile(from preset: VirtualDisplayPresetKind) {
        let baseName = preset.makeProfile().name
        let suffix = config.profiles.isEmpty ? "" : " #\(config.profiles.count + 1)"
        let profile = preset.makeProfile(name: baseName + suffix)
        config.profiles.append(profile)
        selectedProfileID = profile.id
        saveConfig()
        Task {
            await connectProfile(profile.id)
        }
    }

    func applyPresetToSelected(_ preset: VirtualDisplayPresetKind) async {
        guard let current = selectedProfile else {
            addProfile(from: preset)
            return
        }
        var updated = preset.makeProfile(id: current.id, name: current.name)
        updated.autoConnect = current.autoConnect
        updated.autoSetMain = current.autoSetMain
        updated.hideHeadlessFallback = current.hideHeadlessFallback
        await updateAndApplyProfile(updated)
        setBanner("已应用预设: \(preset.title)")
    }

    func deleteProfile(_ id: UUID) async {
        isBusy = true
        defer { isBusy = false }
        _ = await VirtualDisplayEngine.shared.destroy(profileID: id)
        config.profiles.removeAll { $0.id == id }
        if config.profiles.isEmpty {
            config.profiles.append(VirtualDisplayPresetKind.uhd8KStudio.makeProfile(name: "Virtual 8K Studio"))
        }
        selectedProfileID = config.profiles.first?.id
        saveConfig()
        refreshNow()
        setBanner("已删除虚拟显示器配置")
    }

    func connectProfile(_ id: UUID) async {
        guard let profile = config.profiles.first(where: { $0.id == id }) else { return }
        isBusy = true
        defer { isBusy = false }
        let ok = await VirtualDisplayEngine.shared.createOrRecreate(profile: profile)
        refreshNow()
        if let did = VirtualDisplayEngine.shared.displayID(for: id) {
            selectedDisplayID = did
        }
        setBanner(ok ? "虚拟显示器 '\(profile.name)' 已上线" : "创建虚拟显示器失败，请查看诊断日志")
    }

    func disconnectProfile(_ id: UUID) async {
        isBusy = true
        defer { isBusy = false }
        let ok = await VirtualDisplayEngine.shared.destroy(profileID: id)
        refreshNow()
        setBanner(ok ? "已断开虚拟显示器" : "虚拟显示器当前未连接")
    }

    func updateAndApplyProfile(_ updated: VirtualDisplayProfile) async {
        guard let idx = config.profiles.firstIndex(where: { $0.id == updated.id }) else { return }
        let prev = config.profiles[idx]
        config.profiles[idx] = updated
        saveConfig()

        if VirtualDisplayEngine.shared.isActive(updated.id) {
            isBusy = true
            defer { isBusy = false }
            let ok = await VirtualDisplayEngine.shared.applyUpdatedProfile(updated, previous: prev)
            refreshNow()
            setBanner(ok ? "已更新并应用配置" : "应用配置失败，请查看日志")
        } else {
            refreshNow()
            setBanner("已保存配置（开启虚拟屏后生效）")
        }
    }

    /// Live-only Gamma LUT update without recreating the virtual display (instant & flicker-free).
    func updateGammaLive(_ tuning: GammaTuningConfig, for profileID: UUID) {
        guard let idx = config.profiles.firstIndex(where: { $0.id == profileID }) else { return }
        config.profiles[idx].gammaTuning = tuning
        saveConfig()
        if let did = VirtualDisplayEngine.shared.displayID(for: profileID) {
            let pqComp = config.profiles[idx].transferFunction == .pq16Bit && config.profiles[idx].applyPQCompensationLUT
            GammaLUTController.shared.apply(tuning, pqCompensation: pqComp, to: did)
        }
    }

    func applyICCProfile(_ path: String, to displayID: CGDirectDisplayID) {
        let ok = ColorProfileController.shared.setProfile(atPath: path, for: displayID)
        if let pid = VirtualDisplayEngine.shared.profileID(for: displayID),
           let idx = config.profiles.firstIndex(where: { $0.id == pid }) {
            config.profiles[idx].preferredICCProfilePath = path
            saveConfig()
        }
        refreshNow()
        setBanner(ok ? "已切换 ColorSync 配置文件" : "切换 ICC 失败（非安全 RGB 显示配置文件）")
    }

    func switchMode(_ mode: DisplayModeSnapshot, on displayID: CGDirectDisplayID) {
        let ok = ResolutionController.shared.setMode(ioModeID: mode.ioModeID, on: displayID)
        if ok, let pid = VirtualDisplayEngine.shared.profileID(for: displayID),
           let idx = config.profiles.firstIndex(where: { $0.id == pid }) {
            config.profiles[idx].preferredLogicalWidth = mode.logicalWidth
            config.profiles[idx].preferredLogicalHeight = mode.logicalHeight
            config.profiles[idx].preferredHiDPI = mode.isHiDPI
            if mode.refreshRate > 0 {
                config.profiles[idx].preferredRefreshRate = mode.refreshRate
            }
            saveConfig()
        }
        refreshNow()
        setBanner(ok ? "已切换分辨率: \(mode.label)" : "切换分辨率失败")
    }

    func promoteToMain(_ displayID: CGDirectDisplayID) {
        let ok = ResolutionController.shared.setAsMainDisplay(displayID)
        refreshNow()
        setBanner(ok ? "已将 Display #\(displayID) 设为主显示器" : "设置主显示器失败")
    }

    func setRotation(_ degrees: Int, on displayID: CGDirectDisplayID) {
        let ok = ResolutionController.shared.setRotation(degrees, on: displayID)
        if ok, let pid = VirtualDisplayEngine.shared.profileID(for: displayID),
           let idx = config.profiles.firstIndex(where: { $0.id == pid }) {
            config.profiles[idx].rotation = degrees
            saveConfig()
        }
        refreshNow()
        setBanner(ok ? "已旋转 \(degrees)°" : "旋转失败")
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        let ok = ConfigStore.shared.setLaunchAtLogin(enabled)
        launchAtLogin = ConfigStore.shared.isLaunchAtLoginEnabled
        setBanner(ok ? (enabled ? "已开启开机自启 (LaunchAgent)" : "已关闭开机自启") : "修改开机自启失败")
        onMenuNeedsRebuild?()
    }

    // MARK: - Local Unix Socket IPC (for `vdctl`)

    private func startIPCServer() {
        let server = ControlSocketServer { [weak self] req in
            guard let self else {
                return ControlResponse(ok: false, message: "服务不可用")
            }
            return await self.handleIPCRequest(req)
        }
        server.start()
        self.ipcServer = server
    }

    private func handleIPCRequest(_ req: ControlRequest) async -> ControlResponse {
        switch req.command {
        case "ping":
            return ControlResponse(ok: true, message: "pong")

        case "open-ui":
            onOpenMainWindow?()
            return ControlResponse(ok: true, message: "已打开调试控制台窗口")

        case "test-pattern":
            let did = req.args["display_id"].flatMap(UInt32.init) ?? selectedDisplayID
            onOpenTestPattern?(did)
            return ControlResponse(ok: true, message: "已打开画质调试测试图")

        case "status":
            refreshNow()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            let json = (try? encoder.encode(liveDisplays)).flatMap { String(data: $0, encoding: .utf8) }
            return ControlResponse(ok: true, message: "在线显示器: \(liveDisplays.count)", dataJSON: json)

        case "diag":
            refreshNow()
            return ControlResponse(ok: true, message: DisplayDiagnostics.shared.formatTextReport())

        case "modes":
            refreshNow()
            let targetID = resolveTargetDisplayID(from: req.args)
            guard let did = targetID else {
                return ControlResponse(ok: false, message: "未找到目标显示器")
            }
            let modes = ResolutionController.shared.availableModes(for: did)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            let json = (try? encoder.encode(modes)).flatMap { String(data: $0, encoding: .utf8) }
            return ControlResponse(ok: true, message: "Display #\(did) 共有 \(modes.count) 个模式", dataJSON: json)

        case "preset":
            guard let presetStr = req.args["name"], let preset = VirtualDisplayPresetKind(rawValue: presetStr) else {
                let valid = VirtualDisplayPresetKind.allCases.map(\.rawValue).joined(separator: ", ")
                return ControlResponse(ok: false, message: "未知预设。可用预设: \(valid)")
            }
            await applyPresetToSelected(preset)
            return ControlResponse(ok: true, message: "已应用预设 \(preset.rawValue) (\(preset.title))")

        case "set-mode":
            guard let did = resolveTargetDisplayID(from: req.args) else {
                return ControlResponse(ok: false, message: "未找到目标虚拟显示器")
            }
            if let idStr = req.args["mode_id"], let modeID = Int32(idStr) {
                let ok = ResolutionController.shared.setMode(ioModeID: modeID, on: did)
                refreshNow()
                return ControlResponse(ok: ok, message: ok ? "已切换到 modeID=\(modeID)" : "切换失败")
            }
            guard let w = req.args["width"].flatMap(Int.init),
                  let h = req.args["height"].flatMap(Int.init) else {
                return ControlResponse(ok: false, message: "缺少 width/height 或 mode_id 参数")
            }
            let hiDPI = (req.args["hidpi"] ?? "true").lowercased() != "false"
            let hz = req.args["hz"].flatMap(Double.init)
            let ok = ResolutionController.shared.setMode(logicalWidth: w, logicalHeight: h, hiDPI: hiDPI, refreshRate: hz, on: did)
            if ok, let pid = VirtualDisplayEngine.shared.profileID(for: did),
               let idx = config.profiles.firstIndex(where: { $0.id == pid }) {
                config.profiles[idx].preferredLogicalWidth = w
                config.profiles[idx].preferredLogicalHeight = h
                config.profiles[idx].preferredHiDPI = hiDPI
                if let hz { config.profiles[idx].preferredRefreshRate = hz }
                saveConfig()
            }
            refreshNow()
            return ControlResponse(ok: ok, message: ok ? "已切换模式 \(w)x\(h) HiDPI=\(hiDPI)" : "未找到匹配模式 \(w)x\(h) HiDPI=\(hiDPI)")

        case "connect":
            guard let profile = selectedProfile else {
                return ControlResponse(ok: false, message: "没有可用配置")
            }
            await connectProfile(profile.id)
            return ControlResponse(ok: isProfileActive(profile.id), message: "已尝试连接 '\(profile.name)'")

        case "disconnect":
            guard let profile = selectedProfile else {
                return ControlResponse(ok: false, message: "没有可用配置")
            }
            await disconnectProfile(profile.id)
            return ControlResponse(ok: true, message: "已断开 '\(profile.name)'")

        case "set-main":
            guard let did = resolveTargetDisplayID(from: req.args) else {
                return ControlResponse(ok: false, message: "未找到目标显示器")
            }
            let ok = ResolutionController.shared.setAsMainDisplay(did)
            refreshNow()
            return ControlResponse(ok: ok, message: ok ? "已将 Display #\(did) 设为主屏" : "设置失败")

        case "rotate":
            guard let did = resolveTargetDisplayID(from: req.args),
                  let deg = req.args["degrees"].flatMap(Int.init) else {
                return ControlResponse(ok: false, message: "需要 degrees 参数 (0/90/180/270)")
            }
            setRotation(deg, on: did)
            return ControlResponse(ok: true, message: "已设置旋转 \(deg)°")

        case "gamut":
            guard let gStr = req.args["preset"], let preset = ColorGamutPreset(rawValue: gStr),
                  var profile = selectedProfile else {
                let valid = ColorGamutPreset.allCases.map(\.rawValue).joined(separator: ", ")
                return ControlResponse(ok: false, message: "无效色域。可用: \(valid)")
            }
            profile.colorPrimaries.enabled = true
            profile.colorPrimaries.applyPreset(preset)
            profile.preferredICCProfilePath = ColorProfileController.shared.systemICCPath(for: preset)
            await updateAndApplyProfile(profile)
            return ControlResponse(ok: true, message: "已切换色域为 \(preset.displayName)")

        case "gamma":
            guard let profile = selectedProfile else {
                return ControlResponse(ok: false, message: "没有虚拟屏配置")
            }
            var g = profile.gammaTuning
            if req.args["reset"] == "true" {
                g = GammaTuningConfig()
            } else {
                if let v = req.args["gain"].flatMap(Double.init) { g.gain = v }
                if let v = req.args["contrast"].flatMap(Double.init) { g.contrast = v }
                if let v = req.args["gamma"].flatMap(Double.init) { g.gamma = v }
                if let v = req.args["temp"].flatMap(Double.init) { g.colorTemperature = v }
                if let p = req.args["paused"] { g.isPaused = (p == "true") }
            }
            updateGammaLive(g, for: profile.id)
            return ControlResponse(ok: true, message: "已应用实时 Gamma/色彩 LUT (色温≈\(g.approximateKelvin)K)")

        case "hide-fallback":
            guard let did = resolveTargetDisplayID(from: req.args) else {
                return ControlResponse(ok: false, message: "需先有活跃的虚拟显示器")
            }
            VirtualDisplayEngine.shared.hideHeadlessFallbackDisplays(keeping: did)
            refreshNow()
            return ControlResponse(ok: true, message: "已尝试隐藏系统 1080p 无头占位屏")

        case "show-fallback":
            VirtualDisplayEngine.shared.restoreHeadlessFallbackIfNeeded(onlyIfLastVirtual: false)
            refreshNow()
            return ControlResponse(ok: true, message: "已恢复系统默认无头占位屏")

        default:
            return ControlResponse(ok: false, message: "未知命令: \(req.command)")
        }
    }

    private func resolveTargetDisplayID(from args: [String: String]) -> CGDirectDisplayID? {
        if let idStr = args["display_id"], let id = UInt32(idStr) {
            return id
        }
        if let pid = selectedProfileID, let did = VirtualDisplayEngine.shared.displayID(for: pid) {
            return did
        }
        return VirtualDisplayEngine.shared.activeDisplayIDs().first ?? CGMainDisplayID()
    }
}
