import Foundation
import CoreGraphics
@preconcurrency import ColorSync

public struct ICCProfileItem: Identifiable, Equatable, Codable, Hashable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let colorSpaceType: String
    public let deviceClass: String

    /// Safe to assign as a display's ColorSync profile: only RGB monitor ("mntr") or
    /// working-space ("spac") profiles. Printer/CMYK/LUT profiles can crash WindowServer.
    /// Adapted from didriksg/Crisp (MIT).
    public var isSafeDisplayProfile: Bool {
        colorSpaceType == "RGB" && (deviceClass == "mntr" || deviceClass == "spac")
    }
}

public final class ColorProfileController: @unchecked Sendable {
    public static let shared = ColorProfileController()
    private init() {}

    public func enumerateSafeProfiles(for displayUUID: String) -> [ICCProfileItem] {
        var profiles: [ICCProfileItem] = []
        let searchDirs = [
            "/System/Library/ColorSync/Profiles",
            "/Library/ColorSync/Profiles",
            (NSHomeDirectory() as NSString).appendingPathComponent("Library/ColorSync/Profiles")
        ]

        var seen = Set<String>()
        let fm = FileManager.default

        for dir in searchDirs {
            let dirURL = URL(fileURLWithPath: dir)
            guard let enumerator = fm.enumerator(
                at: dirURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            while let url = enumerator.nextObject() as? URL {
                let path = url.path
                guard !seen.contains(path) else { continue }
                let ext = url.pathExtension.lowercased()
                guard ext == "icc" || ext == "icm" else { continue }
                seen.insert(path)
                if let item = parseProfile(at: url), item.isSafeDisplayProfile {
                    if path.contains("/ColorSync/Profiles/Displays/") &&
                        path.range(of: displayUUID, options: .caseInsensitive) == nil {
                        continue
                    }
                    profiles.append(item)
                }
            }
        }

        return profiles.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func parseProfile(at url: URL) -> ICCProfileItem? {
        guard let rawProfile = ColorSyncProfileCreateWithURL(url as CFURL, nil) else { return nil }
        let profile = rawProfile.takeRetainedValue()
        let name: String
        if let rawDesc = ColorSyncProfileCopyDescriptionString(profile) {
            name = rawDesc.takeRetainedValue() as String
        } else {
            name = url.deletingPathExtension().lastPathComponent
        }
        let sigs = headerSignatures(from: profile)
        return ICCProfileItem(
            name: name,
            path: url.path,
            colorSpaceType: friendlyColorSpace(sigs.colorSpace),
            deviceClass: sigs.deviceClass
        )
    }

    private func headerSignatures(from profile: ColorSyncProfile) -> (deviceClass: String, colorSpace: String) {
        guard let rawHeader = ColorSyncProfileCopyHeader(profile) else { return ("", "") }
        let data = rawHeader.takeRetainedValue() as Data
        guard data.count >= 20 else { return ("", "") }
        func sig(_ range: Range<Int>) -> String {
            // ColorSyncProfileCopyHeader returns 4CC fields in host-endian order (reversed on arm64/x86_64)
            let bytes = Array([UInt8](data[range]).reversed())
            guard bytes.allSatisfy({ $0 >= 0x20 && $0 <= 0x7E }),
                  let s = String(bytes: bytes, encoding: .ascii) else { return "" }
            return s.trimmingCharacters(in: .whitespaces)
        }
        return (sig(12..<16), sig(16..<20))
    }

    private func friendlyColorSpace(_ sig: String) -> String {
        switch sig {
        case "RGB": return "RGB"
        case "CMYK": return "CMYK"
        case "GRAY": return "Gray"
        case "Lab": return "Lab"
        case "XYZ": return "XYZ"
        default: return sig.isEmpty ? "Unknown" : sig
        }
    }

    public func currentColorSpaceName(for displayID: CGDirectDisplayID) -> String {
        if let raw = ColorSyncProfileCreateWithDisplayID(displayID) {
            let profile = raw.takeRetainedValue()
            if let rawDesc = ColorSyncProfileCopyDescriptionString(profile) {
                let desc = rawDesc.takeRetainedValue() as String
                if !desc.isEmpty { return desc }
            }
        }
        let cs = CGDisplayCopyColorSpace(displayID)
        if let cfName = cs.name as String? {
            if cfName == (CGColorSpace.displayP3 as String) { return "Display P3" }
            if cfName == (CGColorSpace.sRGB as String) { return "sRGB IEC61966-2.1" }
            if cfName == (CGColorSpace.itur_2020 as String) { return "ITU-R BT.2020" }
            if cfName == (CGColorSpace.adobeRGB1998 as String) { return "Adobe RGB (1998)" }
            return cfName
        }
        return "Unknown"
    }

    public func currentProfilePath(for displayID: CGDirectDisplayID) -> String? {
        guard let rawUUID = CGDisplayCreateUUIDFromDisplayID(displayID) else { return nil }
        let uuid = rawUUID.takeRetainedValue()
        guard let deviceClass = kColorSyncDisplayDeviceClass?.takeUnretainedValue(),
              let profileIDKey = kColorSyncDeviceDefaultProfileID?.takeUnretainedValue() else { return nil }
        guard let rawInfo = ColorSyncDeviceCopyDeviceInfo(deviceClass, uuid) else { return nil }
        let info = rawInfo.takeRetainedValue() as NSDictionary
        let factory = info["FactoryProfiles"] as? NSDictionary
        guard let activeMode = factory?[profileIDKey] else { return nil }

        if let custom = info["CustomProfiles"] as? NSDictionary, let val = custom[activeMode] {
            if let url = val as? NSURL { return url.path }
            if let str = val as? String { return URL(string: str)?.path ?? str }
        }
        if let modeDict = factory?[activeMode] as? NSDictionary, let val = modeDict["DeviceProfileURL"] {
            if let url = val as? NSURL { return url.path }
            if let str = val as? String { return URL(string: str)?.path ?? str }
        }
        return nil
    }

    @discardableResult
    public func setProfile(atPath path: String, for displayID: CGDirectDisplayID) -> Bool {
        let url = URL(fileURLWithPath: path)
        guard let item = parseProfile(at: url), item.isSafeDisplayProfile else { return false }
        guard let rawUUID = CGDisplayCreateUUIDFromDisplayID(displayID) else { return false }
        let uuid = rawUUID.takeRetainedValue()
        guard let deviceClass = kColorSyncDisplayDeviceClass?.takeUnretainedValue(),
              let profileIDKey = kColorSyncDeviceDefaultProfileID?.takeUnretainedValue() else { return false }

        let dict: NSDictionary = [profileIDKey: url as NSURL]
        let ok = ColorSyncDeviceSetCustomProfiles(deviceClass, uuid, dict as CFDictionary)

        // Also hint SkyLight color space directly when ICC data parses cleanly
        if let iccData = try? Data(contentsOf: url),
           let cs = CGColorSpace(iccData: iccData as CFData) {
            _ = SkyLightBridge.shared.setDisplayColorSpace(displayID, colorSpace: cs)
        }
        return ok
    }

    @discardableResult
    public func setNamedColorSpace(_ preset: ColorGamutPreset, for displayID: CGDirectDisplayID) -> Bool {
        let cfName: CFString
        switch preset {
        case .displayP3, .custom: cfName = CGColorSpace.displayP3
        case .sRGB: cfName = CGColorSpace.sRGB
        case .rec2020: cfName = CGColorSpace.itur_2020
        case .adobeRGB: cfName = CGColorSpace.adobeRGB1998
        }
        guard let cs = CGColorSpace(name: cfName) else { return false }
        return SkyLightBridge.shared.setDisplayColorSpace(displayID, colorSpace: cs)
    }

    /// Standard system ICC path helper for quick preset switching
    public func systemICCPath(for preset: ColorGamutPreset) -> String? {
        let candidates: [String]
        switch preset {
        case .displayP3:
            candidates = ["/System/Library/ColorSync/Profiles/Display P3.icc"]
        case .sRGB:
            candidates = ["/System/Library/ColorSync/Profiles/sRGB Profile.icc"]
        case .rec2020:
            candidates = ["/System/Library/ColorSync/Profiles/ITU-2020.icc"]
        case .adobeRGB:
            candidates = ["/System/Library/ColorSync/Profiles/AdobeRGB1998.icc"]
        case .custom:
            candidates = []
        }
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }
}
