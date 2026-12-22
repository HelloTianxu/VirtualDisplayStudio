import Foundation
import AppKit
import CoreGraphics

@MainActor
public final class DisplayDiagnostics {
    public static let shared = DisplayDiagnostics()
    private init() {}

    public func captureAll() -> [LiveDisplayDiagnostics] {
        let online = SkyLightBridge.shared.onlineDisplays()
        let screensByID: [CGDirectDisplayID: NSScreen] = Dictionary(
            uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
                guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                    return nil
                }
                return (CGDirectDisplayID(num.uint32Value), screen)
            }
        )

        return online.map { id in
            let screen = screensByID[id]
            let mode = CGDisplayCopyDisplayMode(id)
            let bounds = CGDisplayBounds(id)
            let physSize = CGDisplayScreenSize(id)
            let lw = mode?.width ?? Int(bounds.width)
            let lh = mode?.height ?? Int(bounds.height)
            let pw = mode?.pixelWidth ?? CGDisplayPixelsWide(id)
            let ph = mode?.pixelHeight ?? CGDisplayPixelsHigh(id)
            let scale = lw > 0 ? Double(pw) / Double(lw) : 1.0
            let hz = mode?.refreshRate ?? 0
            let ppi = physSize.width > 0 ? Double(pw) / (physSize.width / 25.4) : 0

            let rawDict = SkyLightBridge.shared.coreDisplayInfo(id)
            let caName = (rawDict["CGDisplayCADeviceName"] as? String) ?? ""
            let isVirtualFlag = (rawDict["kCGDisplayIsVirtualDevice"] as? Int ?? 0) != 0
            let managedPID = VirtualDisplayEngine.shared.profileID(for: id)
            let isFallback = SkyLightBridge.shared.isSystemHeadlessFallback(id)

            let displayName: String = {
                if let n = screen?.localizedName, !n.isEmpty { return n }
                if let names = rawDict["DisplayProductName"] as? [String: String] {
                    if let zh = names["zh_CN"], !zh.isEmpty { return zh }
                    if let en = names["en_US"], !en.isEmpty { return en }
                }
                if isFallback { return "macOS 无头占位屏 (unkn/virt)" }
                return "Display \(id)"
            }()

            var flatInfo: [String: String] = [:]
            for (k, v) in rawDict {
                if k == "DisplayProductName" { continue }
                flatInfo[k] = "\(v)"
            }

            let modes = ResolutionController.shared.availableModes(for: id)

            return LiveDisplayDiagnostics(
                displayID: id,
                uuid: SkyLightBridge.shared.uuidString(for: id),
                name: displayName,
                caDeviceName: caName,
                vendorID: CGDisplayVendorNumber(id),
                productID: CGDisplayModelNumber(id),
                serialNumber: CGDisplaySerialNumber(id),
                isBuiltin: CGDisplayIsBuiltin(id) != 0,
                isMain: CGDisplayIsMain(id) != 0,
                isOnline: CGDisplayIsOnline(id) != 0,
                isActive: CGDisplayIsActive(id) != 0,
                isVirtualDevice: isVirtualFlag,
                isSystemHeadlessFallback: isFallback,
                isManagedVirtual: managedPID != nil || CGDisplayVendorNumber(id) == VirtualDisplayProfile.vendorID,
                managedProfileID: managedPID,
                mirrorSourceID: CGDisplayMirrorsDisplay(id),
                boundsX: bounds.origin.x,
                boundsY: bounds.origin.y,
                boundsWidth: bounds.width,
                boundsHeight: bounds.height,
                logicalWidth: lw,
                logicalHeight: lh,
                pixelWidth: pw,
                pixelHeight: ph,
                scaleFactor: scale,
                refreshRate: hz,
                rotation: CGDisplayRotation(id),
                physicalWidthMM: physSize.width,
                physicalHeightMM: physSize.height,
                ppi: ppi,
                bitsPerSample: SkyLightBridge.shared.bitsPerSample(id),
                bitsPerPixel: SkyLightBridge.shared.bitsPerPixel(id),
                isHDREnabled: SkyLightBridge.shared.isHDRModeEnabled(id),
                supportsHDR: SkyLightBridge.shared.supportsHDRMode(id),
                maxEDRHeadroom: Double(screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1.0),
                currentEDRHeadroom: Double(screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1.0),
                colorSpaceName: ColorProfileController.shared.currentColorSpaceName(for: id),
                iccProfilePath: ColorProfileController.shared.currentProfilePath(for: id),
                availableModeCount: modes.count,
                modes: modes,
                rawCoreDisplayInfo: flatInfo
            )
        }
    }

    public func formatTextReport() -> String {
        let items = captureAll()
        var lines: [String] = []
        lines.append("=== VirtualDisplayStudio Diagnostics ===")
        lines.append("Online Displays: \(items.count)")
        for d in items {
            let role = d.isMain ? "[MAIN]" : "[SUB]"
            let kind = d.isManagedVirtual ? "ManagedVirtual" : (d.isSystemHeadlessFallback ? "HeadlessFallback" : (d.isVirtualDevice ? "Virtual" : "Physical"))
            lines.append("")
            lines.append("\(role) Display #\(d.displayID) — \(d.name) (\(kind))")
            lines.append("  CA Device:    \(d.caDeviceName.isEmpty ? "-" : d.caDeviceName) | UUID: \(d.uuid)")
            lines.append("  IDs:          vendor=0x\(String(d.vendorID, radix: 16)) product=0x\(String(d.productID, radix: 16)) serial=\(d.serialNumber)")
            lines.append("  Resolution:   Logical \(d.logicalWidth)x\(d.logicalHeight) | Pixel \(d.pixelWidth)x\(d.pixelHeight) (\(String(format: "%.1fx", d.scaleFactor))\(d.scaleFactor > 1.1 ? " HiDPI" : "")) @ \(String(format: "%.2fHz", d.refreshRate))")
            lines.append("  Bounds/Rot:   (\(Int(d.boundsX)), \(Int(d.boundsY)), \(Int(d.boundsWidth))x\(Int(d.boundsHeight))) | Rotation: \(Int(d.rotation))°")
            lines.append("  Physical:     \(Int(d.physicalWidthMM))x\(Int(d.physicalHeightMM)) mm (\(String(format: "%.0f", d.ppi)) PPI)")
            lines.append("  Pipeline:     \(d.bitsPerSample) bpc / \(d.bitsPerPixel) bpp | HDR: \(d.isHDREnabled ? "ON" : "OFF") (supported=\(d.supportsHDR)) | EDR: \(String(format: "%.2f/%.2f", d.currentEDRHeadroom, d.maxEDRHeadroom))")
            lines.append("  ColorSync:    \(d.colorSpaceName) (\(d.iccProfilePath ?? "factory"))")
            lines.append("  Modes (\(d.availableModeCount)):")
            for m in d.modes.prefix(20) {
                let mark = m.isCurrent ? "*" : " "
                lines.append("    \(mark) [\(m.ioModeID)] \(m.label) [\(m.source)]")
            }
        }
        return lines.joined(separator: "\n")
    }
}
