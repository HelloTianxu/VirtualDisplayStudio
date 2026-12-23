import Foundation
import CoreGraphics
@preconcurrency import CPrivateAPI

/// Manages creation, configuration, live updates, headless fallback handling,
/// and safe teardown of `CGVirtualDisplay` instances.
@MainActor
public final class VirtualDisplayEngine {
    public static let shared = VirtualDisplayEngine()

    private var activeDisplays: [UUID: CGVirtualDisplay] = [:]
    private var hiddenFallbackDisplayIDs: Set<CGDirectDisplayID> = []
    private let vdQueue = DispatchQueue(label: "com.local.virtualdisplaystudio.vd", qos: .userInteractive)

    public private(set) var lastLogMessages: [String] = []
    public var onDisplayTopologyChanged: (() -> Void)?

    private init() {}

    public func log(_ message: String) {
        let ts = Self.timeFormatter.string(from: Date())
        let line = "[\(ts)] \(message)"
        lastLogMessages.append(line)
        if lastLogMessages.count > 200 {
            lastLogMessages.removeFirst(lastLogMessages.count - 200)
        }
        fputs("\(line)\n", stderr)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    // MARK: - Queries

    public func isActive(_ profileID: UUID) -> Bool {
        activeDisplays[profileID] != nil
    }

    public func displayID(for profileID: UUID) -> CGDirectDisplayID? {
        guard let vd = activeDisplays[profileID] else { return nil }
        return CGDirectDisplayID(vd.displayID)
    }

    public func profileID(for displayID: CGDirectDisplayID) -> UUID? {
        for (pid, vd) in activeDisplays where CGDirectDisplayID(vd.displayID) == displayID {
            return pid
        }
        return nil
    }

    public func activeProfileIDs() -> Set<UUID> {
        Set(activeDisplays.keys)
    }

    public func activeDisplayIDs() -> [CGDirectDisplayID] {
        activeDisplays.values.map { CGDirectDisplayID($0.displayID) }
    }

    // MARK: - Create / Apply / Destroy

    @discardableResult
    public func createOrRecreate(profile: VirtualDisplayProfile) async -> Bool {
        if let existing = activeDisplays[profile.id] {
            let oldID = CGDirectDisplayID(existing.displayID)
            log("重建虚拟显示器 '\(profile.name)' (旧 ID=\(oldID))...")
            restoreHeadlessFallbackIfNeeded(onlyIfLastVirtual: activeDisplays.count == 1)
            GammaLUTController.shared.reset(displayID: oldID)
            activeDisplays.removeValue(forKey: profile.id)
            await waitUntilOffline(oldID, timeout: 1.5)
            // Let WindowServer finish releasing the previous backing store & identity before recreating
            try? await Task.sleep(nanoseconds: 400_000_000)
        }

        // Try requested canvas first; if a >8K backing canvas (e.g. 15360x8640 for 8K 2x HiDPI)
        // is rejected by WindowServer on lower-tier hardware, automatically fall back to 7680x4320.
        if await attemptCreate(profile: profile) {
            return true
        }
        if profile.maxPixelsWide > 7680 || profile.maxPixelsHigh > 4320 {
            log("提示: 当前硬件/系统未能上线 \(profile.maxPixelsWide)x\(profile.maxPixelsHigh) 超大画布，自动降级至 7680x4320 (8K 画布 / 4K HiDPI) 重试…")
            var fallback = profile
            fallback.maxPixelsWide = min(profile.maxPixelsWide, 7680)
            fallback.maxPixelsHigh = min(profile.maxPixelsHigh, 4320)
            if fallback.preferredLogicalWidth > 3840 && fallback.preferredHiDPI {
                fallback.preferredLogicalWidth = 3840
                fallback.preferredLogicalHeight = 2160
            }
            return await attemptCreate(profile: fallback)
        }
        return false
    }

    private func attemptCreate(profile: VirtualDisplayProfile) async -> Bool {
        let maxW = UInt32(max(640, min(15360, profile.maxPixelsWide)))
        let maxH = UInt32(max(480, min(8640, profile.maxPixelsHigh)))

        let descriptor = CGVirtualDisplayDescriptor()
        descriptor.vendorID = VirtualDisplayProfile.vendorID
        descriptor.productID = profile.productID
        descriptor.serialNumber = profile.serialNumber
        descriptor.serialNum = profile.serialNumber
        descriptor.name = profile.name.isEmpty ? "Virtual 8K Studio" : profile.name
        descriptor.maxPixelsWide = maxW
        descriptor.maxPixelsHigh = maxH
        descriptor.sizeInMillimeters = CGSize(
            width: max(100, profile.physicalWidthMM),
            height: max(60, profile.physicalHeightMM)
        )
        descriptor.queue = vdQueue
        descriptor.terminationHandler = { [weak self] _, _ in
            Task { @MainActor in
                self?.log("WindowServer 通知虚拟显示器 '\(profile.name)' 已终止")
                self?.activeDisplays.removeValue(forKey: profile.id)
                self?.onDisplayTopologyChanged?()
            }
        }

        if profile.colorPrimaries.enabled {
            descriptor.redPrimary = profile.colorPrimaries.red.cgPoint
            descriptor.greenPrimary = profile.colorPrimaries.green.cgPoint
            descriptor.bluePrimary = profile.colorPrimaries.blue.cgPoint
            descriptor.whitePoint = profile.colorPrimaries.white.cgPoint
        }

        guard let vd = CGVirtualDisplay(descriptor: descriptor) else {
            log("错误: CGVirtualDisplay(descriptor:) 返回 nil（检查 maxPixels=\(maxW)x\(maxH) 是否超出当前芯片限制）")
            return false
        }

        let settings = buildSettings(for: profile)
        let applied = await applySettingsAsync(vd, settings: settings)
        guard applied, vd.displayID != kCGNullDirectDisplay else {
            log("错误: applySettings 失败或 displayID 无效")
            return false
        }

        let newID = CGDirectDisplayID(vd.displayID)
        activeDisplays[profile.id] = vd
        log("已创建虚拟显示器 '\(profile.name)' -> displayID=\(newID), maxPx=\(maxW)x\(maxH), hiDPI=\(profile.hiDPI), modes=\(settings.modes.count)")

        // Wait briefly for WindowServer to register the display online
        let online = await waitUntilOnline(newID, timeout: 3.0)
        if !online {
            log("警告: displayID=\(newID) 在 3 秒内未出现在在线列表，放弃本次实例")
            activeDisplays.removeValue(forKey: profile.id)
            await waitUntilOffline(newID, timeout: 1.0)
            return false
        }

        // Wait a short settle window for WindowServer mode list population
        try? await Task.sleep(nanoseconds: 250_000_000)

        let exposedModes = ResolutionController.shared.availableModes(for: newID)
        if exposedModes.isEmpty {
            log("警告: displayID=\(newID) 可用模式数为 0（可能超出当前 GPU 管线像素上限），释放重试")
            activeDisplays.removeValue(forKey: profile.id)
            await waitUntilOffline(newID, timeout: 1.0)
            return false
        }

        // Apply preferred resolution / HiDPI mode (with brief retry as WindowServer settles)
        var modeOK = false
        for attempt in 1...4 {
            modeOK = ResolutionController.shared.setMode(
                logicalWidth: profile.preferredLogicalWidth,
                logicalHeight: profile.preferredLogicalHeight,
                hiDPI: profile.preferredHiDPI,
                refreshRate: profile.preferredRefreshRate,
                on: newID
            )
            if modeOK { break }
            if attempt < 4 {
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        if modeOK {
            log("已切换到目标模式: \(profile.preferredLogicalWidth)x\(profile.preferredLogicalHeight) HiDPI=\(profile.preferredHiDPI) @\(Int(profile.preferredRefreshRate))Hz")
        } else {
            log("提示: 未找到精确匹配的首选模式，保留系统默认模式")
        }

        // Apply rotation if non-zero
        if profile.rotation != 0 {
            _ = ResolutionController.shared.setRotation(profile.rotation, on: newID)
        }

        // Apply ICC / ColorSpace
        if let iccPath = profile.preferredICCProfilePath, !iccPath.isEmpty {
            let ok = ColorProfileController.shared.setProfile(atPath: iccPath, for: newID)
            log("应用自定义 ICC (\(URL(fileURLWithPath: iccPath).lastPathComponent)): \(ok ? "成功" : "跳过")")
        } else if profile.colorPrimaries.enabled {
            if let sysICC = ColorProfileController.shared.systemICCPath(for: profile.colorPrimaries.preset) {
                _ = ColorProfileController.shared.setProfile(atPath: sysICC, for: newID)
            } else {
                _ = ColorProfileController.shared.setNamedColorSpace(profile.colorPrimaries.preset, for: newID)
            }
        }

        // Apply Gamma / ColorTemp / PQ compensation LUT
        let pqComp = profile.transferFunction == .pq16Bit && profile.applyPQCompensationLUT
        if !profile.gammaTuning.isNeutral || pqComp {
            GammaLUTController.shared.apply(profile.gammaTuning, pqCompensation: pqComp, to: newID)
        }

        // Promote to Main Display if requested
        if profile.autoSetMain {
            let mainOK = ResolutionController.shared.setAsMainDisplay(newID)
            log("设为系统主显示器 (displayID=\(newID)): \(mainOK ? "成功" : "已为主屏/跳过")")
        }

        // Optionally hide macOS headless fallback (unkn/virt) if it remained online
        if profile.hideHeadlessFallback {
            hideHeadlessFallbackDisplays(keeping: newID)
        }

        onDisplayTopologyChanged?()
        return true
    }

    @discardableResult
    public func destroy(profileID: UUID) async -> Bool {
        guard let vd = activeDisplays[profileID] else { return false }
        let oldID = CGDirectDisplayID(vd.displayID)

        // Safety: if this is our last virtual display and we hid the headless fallback, restore fallback FIRST!
        if activeDisplays.count == 1 {
            restoreHeadlessFallbackIfNeeded(onlyIfLastVirtual: true)
        }

        GammaLUTController.shared.reset(displayID: oldID)
        activeDisplays.removeValue(forKey: profileID)
        log("已断开虚拟显示器 displayID=\(oldID)")
        await waitUntilOffline(oldID, timeout: 1.5)
        onDisplayTopologyChanged?()
        return true
    }

    public func destroyAll() {
        restoreHeadlessFallbackIfNeeded(onlyIfLastVirtual: true)
        for (_, vd) in activeDisplays {
            GammaLUTController.shared.reset(displayID: CGDirectDisplayID(vd.displayID))
        }
        activeDisplays.removeAll()
        onDisplayTopologyChanged?()
    }

    /// Dynamically updates settings (modes / hiDPI / rotation / reference) without tearing down the display,
    /// or recreates if descriptor-level fields (maxPixels, primaries, physical size, name) changed.
    @discardableResult
    public func applyUpdatedProfile(_ updated: VirtualDisplayProfile, previous: VirtualDisplayProfile?) async -> Bool {
        guard let vd = activeDisplays[updated.id] else {
            return false
        }
        let did = CGDirectDisplayID(vd.displayID)

        let descriptorChanged: Bool
        if let prev = previous {
            descriptorChanged =
                prev.name != updated.name ||
                prev.maxPixelsWide != updated.maxPixelsWide ||
                prev.maxPixelsHigh != updated.maxPixelsHigh ||
                abs(prev.physicalWidthMM - updated.physicalWidthMM) > 0.5 ||
                abs(prev.physicalHeightMM - updated.physicalHeightMM) > 0.5 ||
                prev.colorPrimaries != updated.colorPrimaries
        } else {
            descriptorChanged = true
        }

        if descriptorChanged {
            return await createOrRecreate(profile: updated)
        }

        let settingsChanged: Bool
        if let prev = previous {
            settingsChanged =
                prev.hiDPI != updated.hiDPI ||
                prev.modes != updated.modes ||
                prev.rotation != updated.rotation ||
                prev.transferFunction != updated.transferFunction ||
                prev.isReference != updated.isReference
        } else {
            settingsChanged = true
        }

        if settingsChanged {
            let settings = buildSettings(for: updated)
            let ok = await applySettingsAsync(vd, settings: settings)
            log("热更新虚拟显示器设置 (ID=\(did)): \(ok ? "成功" : "失败")")
            try? await Task.sleep(nanoseconds: 200_000_000)
            _ = ResolutionController.shared.setMode(
                logicalWidth: updated.preferredLogicalWidth,
                logicalHeight: updated.preferredLogicalHeight,
                hiDPI: updated.preferredHiDPI,
                refreshRate: updated.preferredRefreshRate,
                on: did
            )
            if updated.rotation != (previous?.rotation ?? 0) {
                _ = ResolutionController.shared.setRotation(updated.rotation, on: did)
            }
        }

        // Update ICC if changed
        if previous?.preferredICCProfilePath != updated.preferredICCProfilePath,
           let iccPath = updated.preferredICCProfilePath, !iccPath.isEmpty {
            _ = ColorProfileController.shared.setProfile(atPath: iccPath, for: did)
        }

        // Update live LUT
        let pqComp = updated.transferFunction == .pq16Bit && updated.applyPQCompensationLUT
        GammaLUTController.shared.apply(updated.gammaTuning, pqCompensation: pqComp, to: did)

        // Update headless fallback visibility
        if updated.hideHeadlessFallback {
            hideHeadlessFallbackDisplays(keeping: did)
        } else if previous?.hideHeadlessFallback == true {
            restoreHeadlessFallbackIfNeeded(onlyIfLastVirtual: false)
        }

        if updated.autoSetMain {
            _ = ResolutionController.shared.setAsMainDisplay(did)
        }

        onDisplayTopologyChanged?()
        return true
    }

    // MARK: - Headless Fallback Display Management

    public func hideHeadlessFallbackDisplays(keeping keepID: CGDirectDisplayID) {
        let online = SkyLightBridge.shared.onlineDisplays()
        guard online.contains(keepID) else { return }

        for id in online where id != keepID && SkyLightBridge.shared.isSystemHeadlessFallback(id) {
            if SkyLightBridge.shared.setDisplayEnabled(id, enabled: false) {
                hiddenFallbackDisplayIDs.insert(id)
                log("已隐藏系统默认 1080p 无头占位屏 (displayID=\(id))")
            } else {
                log("提示: 系统无头占位屏 (displayID=\(id)) 已被自动接管或无需隐藏")
            }
        }
    }

    public func restoreHeadlessFallbackIfNeeded(onlyIfLastVirtual: Bool) {
        guard !hiddenFallbackDisplayIDs.isEmpty else { return }
        if onlyIfLastVirtual && activeDisplays.count > 1 { return }

        let allKnown = Set(SkyLightBridge.shared.allDisplaysIncludingDisabled())
        for id in hiddenFallbackDisplayIDs where allKnown.contains(id) {
            let ok = SkyLightBridge.shared.setDisplayEnabled(id, enabled: true)
            log("恢复系统默认无头占位屏 (displayID=\(id)): \(ok ? "成功" : "跳过")")
        }
        hiddenFallbackDisplayIDs.removeAll()
    }

    // MARK: - Settings Builder

    private func buildSettings(for profile: VirtualDisplayProfile) -> CGVirtualDisplaySettings {
        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = profile.hiDPI ? 1 : 0
        settings.rotation = UInt32([0, 90, 180, 270].contains(profile.rotation) ? profile.rotation : 0)
        settings.isReference = profile.isReference

        var seen = Set<String>()
        var cgModes: [CGVirtualDisplayMode] = []

        func appendMode(w: Int, h: Int, hz: Double) {
            guard w >= 320, h >= 240, w <= profile.maxPixelsWide, h <= profile.maxPixelsHigh else { return }
            // CRITICAL Apple Silicon / WindowServer constraint verified on macOS 27.2:
            // When hiDPI == 1, WindowServer attempts 2x backing allocation (2*w x 2*h) for modes
            // registered in CGVirtualDisplaySettings. Any mode with 2*w > 16384 (i.e. w > 8192)
            // exceeds Metal's max 2D texture dimension and causes the entire display to fail with 0 modes.
            // Passing (7680, 4320) under maxPixels=15360x8640 automatically exposes BOTH:
            //   - 15360x8640 (1x)
            //   - 7680x4320 (2x HiDPI, 15360x8640px)
            //   - 7680x4320 (1x)
            if profile.hiDPI && (w > 7680 || h > 4320) {
                return
            }
            let rate = max(24.0, min(240.0, hz))
            let key = "\(w)x\(h)@\(Int((rate * 100).rounded()))"
            guard !seen.contains(key) else { return }
            seen.insert(key)

            let mode: CGVirtualDisplayMode
            if profile.transferFunction == .pq16Bit {
                mode = CGVirtualDisplayMode(
                    width: UInt32(w),
                    height: UInt32(h),
                    refreshRate: rate,
                    transferFunction: profile.transferFunction.rawValue
                )
            } else {
                mode = CGVirtualDisplayMode(
                    width: UInt32(w),
                    height: UInt32(h),
                    refreshRate: rate
                )
            }
            cgModes.append(mode)
        }

        // User-specified modes first
        for spec in profile.modes {
            appendMode(w: spec.width, h: spec.height, hz: spec.refreshRate)
        }

        // Guarantee preferred logical mode & top HiDPI / native mode exist
        appendMode(w: profile.preferredLogicalWidth, h: profile.preferredLogicalHeight, hz: profile.preferredRefreshRate)
        if profile.hiDPI {
            appendMode(w: profile.maxPixelsWide / 2, h: profile.maxPixelsHigh / 2, hz: profile.preferredRefreshRate)
            if profile.maxPixelsWide <= 7680 && profile.maxPixelsHigh <= 4320 {
                appendMode(w: profile.maxPixelsWide, h: profile.maxPixelsHigh, hz: profile.preferredRefreshRate)
            }
        } else {
            appendMode(w: profile.maxPixelsWide, h: profile.maxPixelsHigh, hz: profile.preferredRefreshRate)
        }

        settings.modes = cgModes
        return settings
    }

    private func applySettingsAsync(_ vd: CGVirtualDisplay, settings: CGVirtualDisplaySettings) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInteractive).async {
                let ok = vd.apply(settings)
                continuation.resume(returning: ok)
            }
        }
    }

    private func waitUntilOnline(_ displayID: CGDirectDisplayID, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if CGDisplayIsOnline(displayID) != 0 { return true }
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
        return CGDisplayIsOnline(displayID) != 0
    }

    private func waitUntilOffline(_ displayID: CGDirectDisplayID, timeout: TimeInterval) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if CGDisplayIsOnline(displayID) == 0 { return }
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
    }
}
