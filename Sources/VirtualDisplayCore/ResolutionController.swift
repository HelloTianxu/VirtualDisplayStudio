import Foundation
import CoreGraphics
import CPrivateAPI

public final class ResolutionController: @unchecked Sendable {
    public static let shared = ResolutionController()
    private init() {}

    /// Enumerates all available display modes (both public CG modes including HiDPI duplicates
    /// and private CGS hidden modes when present), sorted nicely from highest logical resolution down.
    public func availableModes(for displayID: CGDirectDisplayID) -> [DisplayModeSnapshot] {
        let currentMode = CGDisplayCopyDisplayMode(displayID)
        let currentModeID = currentMode?.ioDisplayModeID ?? -1

        let options: CFDictionary = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        var seenKeys = Set<String>()
        var results: [DisplayModeSnapshot] = []

        if let rawModes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode] {
            for m in rawModes {
                let isHiDPI = m.pixelWidth > m.width
                let key = "\(m.width)x\(m.height)-\(m.pixelWidth)x\(m.pixelHeight)-\(Int((m.refreshRate * 10).rounded()))"
                if seenKeys.contains(key) { continue }
                seenKeys.insert(key)

                results.append(DisplayModeSnapshot(
                    ioModeID: m.ioDisplayModeID,
                    logicalWidth: m.width,
                    logicalHeight: m.height,
                    pixelWidth: m.pixelWidth,
                    pixelHeight: m.pixelHeight,
                    refreshRate: m.refreshRate,
                    isHiDPI: isHiDPI,
                    isUsableForDesktopGUI: m.isUsableForDesktopGUI(),
                    isCurrent: m.ioDisplayModeID == currentModeID,
                    source: "CG"
                ))
            }
        }

        // Also pull CGS hidden modes (if any) that CGDisplayCopyAllDisplayModes omits
        let cgsList = SkyLightBridge.shared.cgsModes(for: displayID)
        for desc in cgsList {
            let unusable = (desc.flags & 0x4000_0000) != 0
            if unusable { continue }
            let scale = desc.density >= 1.5 ? 2 : 1
            let lw = Int(desc.width)
            let lh = Int(desc.height)
            let pw = lw * scale
            let ph = lh * scale
            let hz = Double(desc.freq)
            let key = "\(lw)x\(lh)-\(pw)x\(ph)-\(Int((hz * 10).rounded()))"
            if seenKeys.contains(key) { continue }
            seenKeys.insert(key)

            let modeNum = Int32(bitPattern: desc.modeNumber)
            results.append(DisplayModeSnapshot(
                ioModeID: modeNum,
                logicalWidth: lw,
                logicalHeight: lh,
                pixelWidth: pw,
                pixelHeight: ph,
                refreshRate: hz,
                isHiDPI: scale > 1,
                isUsableForDesktopGUI: true,
                isCurrent: modeNum == currentModeID,
                source: "CGS"
            ))
        }

        return results.sorted { a, b in
            if a.logicalWidth != b.logicalWidth { return a.logicalWidth > b.logicalWidth }
            if a.logicalHeight != b.logicalHeight { return a.logicalHeight > b.logicalHeight }
            if a.isHiDPI != b.isHiDPI { return a.isHiDPI && !b.isHiDPI }
            return a.refreshRate > b.refreshRate
        }
    }

    /// Switches display to a specific `ioModeID` (tries public `CGConfigureDisplayWithDisplayMode` first,
    /// then falls back to `CGSConfigureDisplayMode`).
    @discardableResult
    public func setMode(ioModeID: Int32, on displayID: CGDirectDisplayID, permanent: Bool = false) -> Bool {
        let scope: CGConfigureOption = permanent ? .permanently : .forSession
        let options: CFDictionary = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary

        if let rawModes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode],
           let target = rawModes.first(where: { $0.ioDisplayModeID == ioModeID }) {
            var cfg: CGDisplayConfigRef?
            if CGBeginDisplayConfiguration(&cfg) == .success, let config = cfg {
                if CGConfigureDisplayWithDisplayMode(config, displayID, target, nil) == .success,
                   CGCompleteDisplayConfiguration(config, scope) == .success {
                    return true
                }
                CGCancelDisplayConfiguration(config)
            }
        }

        return SkyLightBridge.shared.configureDisplayModeByCGS(displayID, modeNumber: ioModeID, scope: scope)
    }

    /// Switches display to a mode matching logical width, height, HiDPI preference, and optional refresh rate.
    @discardableResult
    public func setMode(
        logicalWidth: Int,
        logicalHeight: Int,
        hiDPI: Bool,
        refreshRate: Double? = nil,
        on displayID: CGDirectDisplayID
    ) -> Bool {
        let modes = availableModes(for: displayID)

        let matchesRefresh: (DisplayModeSnapshot) -> Bool = { m in
            guard let targetHz = refreshRate, targetHz > 0 else { return true }
            if m.refreshRate <= 0 { return true }
            return abs(m.refreshRate - targetHz) < 1.0
        }

        if let exact = modes.first(where: {
            $0.logicalWidth == logicalWidth &&
            $0.logicalHeight == logicalHeight &&
            $0.isHiDPI == hiDPI &&
            matchesRefresh($0)
        }) {
            return setMode(ioModeID: exact.ioModeID, on: displayID)
        }

        // Relax refresh rate if exact rate isn't exposed
        if let relaxedHz = modes.first(where: {
            $0.logicalWidth == logicalWidth &&
            $0.logicalHeight == logicalHeight &&
            $0.isHiDPI == hiDPI
        }) {
            return setMode(ioModeID: relaxedHz.ioModeID, on: displayID)
        }

        // Relax HiDPI if only 1x or 2x exists for that logical size
        if let relaxedDPI = modes.first(where: {
            $0.logicalWidth == logicalWidth &&
            $0.logicalHeight == logicalHeight
        }) {
            return setMode(ioModeID: relaxedDPI.ioModeID, on: displayID)
        }

        return false
    }

    /// Promotes `targetID` to Main Display by atomically shifting every online display's origin
    /// so `targetID` sits at (0, 0). Adapted from didriksg/Crisp ArrangementService (MIT).
    @discardableResult
    public func setAsMainDisplay(_ targetID: CGDirectDisplayID) -> Bool {
        let online = SkyLightBridge.shared.onlineDisplays()
        guard online.contains(targetID) else { return false }
        if CGMainDisplayID() == targetID { return true }

        let targetBounds = CGDisplayBounds(targetID)
        let dx = Int32(targetBounds.origin.x.rounded())
        let dy = Int32(targetBounds.origin.y.rounded())

        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success, let config = cfg else { return false }
        for id in online {
            let b = CGDisplayBounds(id)
            let nx = Int32(b.origin.x.rounded()) - dx
            let ny = Int32(b.origin.y.rounded()) - dy
            CGConfigureDisplayOrigin(config, id, nx, ny)
        }
        let result = CGCompleteDisplayConfiguration(config, .permanently)
        if result != .success {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return true
    }

    @discardableResult
    public func setRotation(_ degrees: Int, on displayID: CGDirectDisplayID) -> Bool {
        let valid = [0, 90, 180, 270].contains(degrees) ? degrees : 0
        return SkyLightBridge.shared.setDisplayRotation(displayID, degrees: valid)
    }
}
