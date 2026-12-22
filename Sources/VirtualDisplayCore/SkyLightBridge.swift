import Foundation
import CoreGraphics
@preconcurrency import ColorSync
import CPrivateAPI

/// Safe dynamic bridge to macOS SkyLight / CoreDisplay private symbols.
/// Every symbol is resolved dynamically via `dlopen`/`dlsym` so missing symbols
/// on future macOS versions degrade gracefully without crashing.
public final class SkyLightBridge: @unchecked Sendable {
    public static let shared = SkyLightBridge()

    private let skylightHandle: UnsafeMutableRawPointer?

    private typealias UInt32DisplayFn = @convention(c) (CGDirectDisplayID) -> UInt32
    private typealias BoolDisplayFn = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias SetColorSpaceFn = @convention(c) (CGDirectDisplayID, CGColorSpace) -> CGError
    private typealias ConfigureEnabledFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError
    private typealias GetDisplayListFn = @convention(c) (UInt32, UnsafeMutablePointer<CGDirectDisplayID>?, UnsafeMutablePointer<UInt32>?) -> CGError
    private typealias SetRotationFn = @convention(c) (CGDirectDisplayID, Int32) -> CGError
    private typealias ConfigureModeFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Int32) -> CGError
    private typealias GetNumModesFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Int32>?) -> CGError
    private typealias GetModeDescFn = @convention(c) (CGDirectDisplayID, Int32, UnsafeMutablePointer<VDSCGSDisplayModeDescription>?, Int32) -> CGError

    private let fnBitsPerSample: UInt32DisplayFn?
    private let fnBitsPerPixel: UInt32DisplayFn?
    private let fnIsHDREnabled: BoolDisplayFn?
    private let fnSupportsHDR: BoolDisplayFn?
    private let fnSetColorSpace: SetColorSpaceFn?
    private let fnConfigureEnabled: ConfigureEnabledFn?
    private let fnGetDisplayList: GetDisplayListFn?
    private let fnSetRotation: SetRotationFn?
    private let fnConfigureMode: ConfigureModeFn?
    private let fnGetNumModes: GetNumModesFn?
    private let fnGetModeDesc: GetModeDescFn?

    private init() {
        let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        self.skylightHandle = handle

        func resolve<T>(_ name: String) -> T? {
            guard let h = handle, let sym = dlsym(h, name) else { return nil }
            return unsafeBitCast(sym, to: T.self)
        }

        self.fnBitsPerSample = resolve("SLDisplayBitsPerSample")
        self.fnBitsPerPixel = resolve("SLDisplayBitsPerPixel")
        self.fnIsHDREnabled = resolve("SLSDisplayIsHDRModeEnabled")
        self.fnSupportsHDR = resolve("SLSDisplaySupportsHDRMode")
        self.fnSetColorSpace = resolve("SLSSetDisplayColorSpace")
        self.fnConfigureEnabled = resolve("SLSConfigureDisplayEnabled")
        self.fnGetDisplayList = resolve("SLSGetDisplayList")
        self.fnSetRotation = resolve("SLSSetDisplayRotation")
        self.fnConfigureMode = resolve("CGSConfigureDisplayMode")
        self.fnGetNumModes = resolve("CGSGetNumberOfDisplayModes")
        self.fnGetModeDesc = resolve("CGSGetDisplayModeDescriptionOfLength")
    }

    // MARK: - Identification Helpers

    /// macOS headless placeholder display created by WindowServer when no physical display is attached:
    /// VendorID = 'unkn' (0x756e6b6e), ProductID = 'virt' (0x76697274).
    public func isSystemHeadlessFallback(_ displayID: CGDirectDisplayID) -> Bool {
        CGDisplayVendorNumber(displayID) == 0x756e6b6e &&
        CGDisplayModelNumber(displayID) == 0x76697274
    }

    public func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    public func allDisplaysIncludingDisabled() -> [CGDirectDisplayID] {
        guard let fn = fnGetDisplayList else { return onlineDisplays() }
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        guard fn(32, &ids, &count) == .success else { return onlineDisplays() }
        return Array(ids.prefix(Int(count)))
    }

    public func uuidString(for displayID: CGDirectDisplayID) -> String {
        guard let raw = CGDisplayCreateUUIDFromDisplayID(displayID) else {
            return String(format: "DISPLAY-%08X", displayID)
        }
        let uuid = raw.takeRetainedValue()
        return (CFUUIDCreateString(kCFAllocatorDefault, uuid) as String?) ?? String(format: "DISPLAY-%08X", displayID)
    }

    // MARK: - Diagnostics Queries

    public func bitsPerSample(_ displayID: CGDirectDisplayID) -> UInt32 {
        fnBitsPerSample?(displayID) ?? 0
    }

    public func bitsPerPixel(_ displayID: CGDirectDisplayID) -> UInt32 {
        fnBitsPerPixel?(displayID) ?? 0
    }

    public func isHDRModeEnabled(_ displayID: CGDirectDisplayID) -> Bool {
        fnIsHDREnabled?(displayID) ?? false
    }

    public func supportsHDRMode(_ displayID: CGDirectDisplayID) -> Bool {
        fnSupportsHDR?(displayID) ?? false
    }

    public func coreDisplayInfo(_ displayID: CGDirectDisplayID) -> [String: Any] {
        guard let raw = VDSCopyCoreDisplayInfoDictionary(displayID) else { return [:] }
        return (raw.takeRetainedValue() as? [String: Any]) ?? [:]
    }

    // MARK: - Actions

    @discardableResult
    public func setDisplayColorSpace(_ displayID: CGDirectDisplayID, colorSpace: CGColorSpace) -> Bool {
        guard let fn = fnSetColorSpace else { return false }
        return fn(displayID, colorSpace) == .success
    }

    @discardableResult
    public func setDisplayRotation(_ displayID: CGDirectDisplayID, degrees: Int) -> Bool {
        guard let fn = fnSetRotation else { return false }
        return fn(displayID, Int32(degrees)) == .success
    }

    @discardableResult
    public func setDisplayEnabled(_ displayID: CGDirectDisplayID, enabled: Bool) -> Bool {
        guard let fn = fnConfigureEnabled else { return false }
        // Safety guard: never disable the last remaining online active display!
        if !enabled {
            let others = onlineDisplays().filter { $0 != displayID && CGDisplayIsActive($0) != 0 }
            guard !others.isEmpty else { return false }
        }
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success, let config = cfg else { return false }
        let err = fn(config, displayID, enabled)
        guard err == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        let done = CGCompleteDisplayConfiguration(config, .forSession)
        if done != .success {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return true
    }

    @discardableResult
    public func configureDisplayModeByCGS(_ displayID: CGDirectDisplayID, modeNumber: Int32, scope: CGConfigureOption = .forSession) -> Bool {
        guard let fn = fnConfigureMode else { return false }
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success, let config = cfg else { return false }
        let err = fn(config, displayID, modeNumber)
        guard err == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        let done = CGCompleteDisplayConfiguration(config, scope)
        if done != .success {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return true
    }

    public func cgsModes(for displayID: CGDirectDisplayID) -> [VDSCGSDisplayModeDescription] {
        guard let fnCount = fnGetNumModes, let fnDesc = fnGetModeDesc else { return [] }
        var count: Int32 = 0
        guard fnCount(displayID, &count) == .success, count > 0 else { return [] }
        var results: [VDSCGSDisplayModeDescription] = []
        results.reserveCapacity(Int(count))
        let structLen = Int32(MemoryLayout<VDSCGSDisplayModeDescription>.size)
        for i in 0..<count {
            var desc = VDSCGSDisplayModeDescription()
            if fnDesc(displayID, i, &desc, structLen) == .success {
                results.append(desc)
            }
        }
        return results
    }
}
