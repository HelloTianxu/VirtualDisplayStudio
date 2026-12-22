import Foundation
import CoreGraphics

// MARK: - Colorimetry & Primaries

public struct ChromaticityPoint: Codable, Equatable, Hashable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }
}

public enum ColorGamutPreset: String, Codable, CaseIterable, Identifiable {
    case displayP3 = "display_p3"
    case sRGB = "srgb"
    case rec2020 = "rec2020"
    case adobeRGB = "adobe_rgb"
    case custom = "custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .displayP3: return "Display P3 (D65 · 苹果广色域推荐)"
        case .sRGB: return "sRGB / Rec.709 (D65 · 通用标准)"
        case .rec2020: return "Rec.2020 (D65 · 超广色域 / HDR)"
        case .adobeRGB: return "Adobe RGB (D65)"
        case .custom: return "自定义 CIE 1931 xy 坐标"
        }
    }

    public var primaries: (red: ChromaticityPoint, green: ChromaticityPoint, blue: ChromaticityPoint, white: ChromaticityPoint) {
        let d65 = ChromaticityPoint(x: 0.3127, y: 0.3290)
        switch self {
        case .displayP3:
            return (
                ChromaticityPoint(x: 0.6800, y: 0.3200),
                ChromaticityPoint(x: 0.2650, y: 0.6900),
                ChromaticityPoint(x: 0.1500, y: 0.0600),
                d65
            )
        case .sRGB:
            return (
                ChromaticityPoint(x: 0.6400, y: 0.3300),
                ChromaticityPoint(x: 0.3000, y: 0.6000),
                ChromaticityPoint(x: 0.1500, y: 0.0600),
                d65
            )
        case .rec2020:
            return (
                ChromaticityPoint(x: 0.7080, y: 0.2920),
                ChromaticityPoint(x: 0.1700, y: 0.7970),
                ChromaticityPoint(x: 0.1310, y: 0.0460),
                d65
            )
        case .adobeRGB:
            return (
                ChromaticityPoint(x: 0.6400, y: 0.3300),
                ChromaticityPoint(x: 0.2100, y: 0.7100),
                ChromaticityPoint(x: 0.1500, y: 0.0600),
                d65
            )
        case .custom:
            return ColorGamutPreset.displayP3.primaries
        }
    }
}

public struct ColorPrimariesConfig: Codable, Equatable {
    public var enabled: Bool
    public var preset: ColorGamutPreset
    public var red: ChromaticityPoint
    public var green: ChromaticityPoint
    public var blue: ChromaticityPoint
    public var white: ChromaticityPoint

    public init(preset: ColorGamutPreset = .displayP3, enabled: Bool = true) {
        self.enabled = enabled
        self.preset = preset
        let p = preset.primaries
        self.red = p.red
        self.green = p.green
        self.blue = p.blue
        self.white = p.white
    }

    public mutating func applyPreset(_ newPreset: ColorGamutPreset) {
        preset = newPreset
        if newPreset != .custom {
            let p = newPreset.primaries
            red = p.red
            green = p.green
            blue = p.blue
            white = p.white
        }
    }
}

// MARK: - Transfer Function & Pipeline

public enum TransferFunctionMode: UInt32, Codable, CaseIterable, Identifiable {
    case standardSDR = 0
    case pq16Bit = 1

    public var id: UInt32 { rawValue }

    public var displayName: String {
        switch self {
        case .standardSDR: return "标准 SDR 管线 (默认 · 兼容性最佳)"
        case .pq16Bit: return "PQ 16-bit 合成管线 (实验性 · 减少暗部色带)"
        }
    }
}

// MARK: - Display Mode Spec

public struct DisplayModeSpec: Codable, Identifiable, Equatable, Hashable {
    public var id: UUID
    public var width: Int
    public var height: Int
    public var refreshRate: Double

    public init(id: UUID = UUID(), width: Int, height: Int, refreshRate: Double = 60.0) {
        self.id = id
        self.width = width
        self.height = height
        self.refreshRate = refreshRate
    }

    public var label: String {
        let hzStr = refreshRate.truncatingRemainder(dividingBy: 1) == 0
            ? "\(Int(refreshRate))Hz"
            : String(format: "%.2fHz", refreshRate)
        return "\(width) × \(height) @ \(hzStr)"
    }
}

// MARK: - Live Gamma & Color Temperature LUT Tuning

public struct GammaTuningConfig: Codable, Equatable {
    public var gain: Double = 0.0             // -100...100 (0 = 1.0x)
    public var contrast: Double = 0.0         // -100...100
    public var gamma: Double = 0.0            // -100...100 (0 = 1.0)
    public var colorTemperature: Double = 0.0 // -100...100 (0 = 6500K, + warmer, - cooler)
    public var rGamma: Double = 0.0
    public var gGamma: Double = 0.0
    public var bGamma: Double = 0.0
    public var rGain: Double = 0.0
    public var gGain: Double = 0.0
    public var bGain: Double = 0.0
    public var isInverted: Bool = false
    public var isPaused: Bool = false

    public init() {}

    public var isNeutral: Bool {
        abs(gain) < 0.01 &&
        abs(contrast) < 0.01 &&
        abs(gamma) < 0.01 &&
        abs(colorTemperature) < 0.01 &&
        abs(rGamma) < 0.01 &&
        abs(gGamma) < 0.01 &&
        abs(bGamma) < 0.01 &&
        abs(rGain) < 0.01 &&
        abs(gGain) < 0.01 &&
        abs(bGain) < 0.01 &&
        !isInverted
    }

    public var approximateKelvin: Int {
        if abs(colorTemperature) < 0.01 { return 6500 }
        if colorTemperature > 0 {
            return Int((6500.0 - colorTemperature / 100.0 * 4500.0).rounded())
        } else {
            return Int((6500.0 - colorTemperature / 100.0 * 5500.0).rounded())
        }
    }
}

// MARK: - Virtual Display Profile

public struct VirtualDisplayProfile: Codable, Identifiable, Equatable {
    public static let vendorID: UInt32 = 0x56445354 // 'VDST' (non-zero required by CGVirtualDisplay)

    public var id: UUID
    public var name: String
    public var maxPixelsWide: Int
    public var maxPixelsHigh: Int
    public var physicalWidthMM: Double
    public var physicalHeightMM: Double
    public var hiDPI: Bool
    public var rotation: Int
    public var modes: [DisplayModeSpec]
    public var preferredLogicalWidth: Int
    public var preferredLogicalHeight: Int
    public var preferredHiDPI: Bool
    public var preferredRefreshRate: Double
    public var colorPrimaries: ColorPrimariesConfig
    public var transferFunction: TransferFunctionMode
    public var isReference: Bool
    public var applyPQCompensationLUT: Bool
    public var preferredICCProfilePath: String?
    public var gammaTuning: GammaTuningConfig
    public var autoConnect: Bool
    public var autoSetMain: Bool
    public var hideHeadlessFallback: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        maxPixelsWide: Int,
        maxPixelsHigh: Int,
        physicalWidthMM: Double,
        physicalHeightMM: Double,
        hiDPI: Bool = true,
        rotation: Int = 0,
        modes: [DisplayModeSpec],
        preferredLogicalWidth: Int,
        preferredLogicalHeight: Int,
        preferredHiDPI: Bool,
        preferredRefreshRate: Double = 60.0,
        colorPrimaries: ColorPrimariesConfig = ColorPrimariesConfig(preset: .displayP3, enabled: true),
        transferFunction: TransferFunctionMode = .standardSDR,
        isReference: Bool = false,
        applyPQCompensationLUT: Bool = false,
        preferredICCProfilePath: String? = nil,
        gammaTuning: GammaTuningConfig = GammaTuningConfig(),
        autoConnect: Bool = true,
        autoSetMain: Bool = true,
        hideHeadlessFallback: Bool = false
    ) {
        self.id = id
        self.name = name
        self.maxPixelsWide = maxPixelsWide
        self.maxPixelsHigh = maxPixelsHigh
        self.physicalWidthMM = physicalWidthMM
        self.physicalHeightMM = physicalHeightMM
        self.hiDPI = hiDPI
        self.rotation = rotation
        self.modes = modes
        self.preferredLogicalWidth = preferredLogicalWidth
        self.preferredLogicalHeight = preferredLogicalHeight
        self.preferredHiDPI = preferredHiDPI
        self.preferredRefreshRate = preferredRefreshRate
        self.colorPrimaries = colorPrimaries
        self.transferFunction = transferFunction
        self.isReference = isReference
        self.applyPQCompensationLUT = applyPQCompensationLUT
        self.preferredICCProfilePath = preferredICCProfilePath
        self.gammaTuning = gammaTuning
        self.autoConnect = autoConnect
        self.autoSetMain = autoSetMain
        self.hideHeadlessFallback = hideHeadlessFallback
    }

    public var productID: UInt32 {
        let b = id.uuid
        let v = (UInt32(b.0) << 24) | (UInt32(b.1) << 16) | (UInt32(b.2) << 8) | UInt32(b.3)
        return v == 0 ? 1 : v
    }

    public var serialNumber: UInt32 {
        let b = id.uuid
        let v = (UInt32(b.4) << 24) | (UInt32(b.5) << 16) | (UInt32(b.6) << 8) | UInt32(b.7)
        return v == 0 ? 1 : v
    }

    public var diagonalInches: Double {
        let diagMM = hypot(physicalWidthMM, physicalHeightMM)
        return diagMM / 25.4
    }

    public var computedPPI: Double {
        guard physicalWidthMM > 0 else { return 0 }
        return Double(maxPixelsWide) / (physicalWidthMM / 25.4)
    }

    public mutating func setDiagonalInches(_ inches: Double) {
        let clamped = max(10.0, min(120.0, inches))
        let aspect = max(0.2, Double(maxPixelsWide) / Double(max(1, maxPixelsHigh)))
        let hInches = clamped / sqrt(aspect * aspect + 1.0)
        let wInches = hInches * aspect
        physicalWidthMM = (wInches * 25.4).rounded()
        physicalHeightMM = (hInches * 25.4).rounded()
    }
}

// MARK: - Built-in Curated Presets

public enum VirtualDisplayPresetKind: String, Codable, CaseIterable, Identifiable {
    case uhd4KHiDPI = "4k-hidpi"
    case uhd4KNative = "4k-native"
    case retina5K = "5k-hidpi"
    case supersample4K8K = "4k-8k-hidpi"
    case ultrawideVR = "ultrawide-vr"
    case qhd2K = "2k-hidpi"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .uhd4KHiDPI: return "4K HiDPI 锐利屏 (推荐)"
        case .uhd4KNative: return "4K 原生超清桌面 (3840×2160 1x)"
        case .retina5K: return "5K Retina (2560×1440 HiDPI)"
        case .supersample4K8K: return "4K 2x 超采样 (8K 物理画布)"
        case .ultrawideVR: return "VR 宽屏影院 (3840×1600)"
        case .qhd2K: return "2K 轻载屏 (2560×1440)"
        }
    }

    public var subtitle: String {
        switch self {
        case .uhd4KHiDPI:
            return "物理画布 3840×2160 · 默认 1920×1080 HiDPI (4K 渲染)，同时支持秒切 3840×2160 原生"
        case .uhd4KNative:
            return "物理画布 3840×2160 · 默认 3840×2160 原生大桌面，兼容 1920×1080 HiDPI"
        case .retina5K:
            return "物理画布 5120×2880 · 默认 2560×1440 2x Retina，同时含 4K 原生与 1080p HiDPI"
        case .supersample4K8K:
            return "物理画布 7680×4320 · 解锁 3840×2160 / 3008×1692 / 2560×1440 全档 2x HiDPI"
        case .ultrawideVR:
            return "21:9 沉浸超宽画布 · 适合 PICO / 虚拟巨幕多窗口办公"
        case .qhd2K:
            return "低带宽远程串流 · 2560×1440 与 1280×720 HiDPI"
        }
    }

    public func makeProfile(id: UUID = UUID(), name: String? = nil) -> VirtualDisplayProfile {
        switch self {
        case .uhd4KHiDPI:
            return VirtualDisplayProfile(
                id: id,
                name: name ?? "Virtual 4K Studio",
                maxPixelsWide: 3840,
                maxPixelsHigh: 2160,
                physicalWidthMM: 597,
                physicalHeightMM: 336, // 27" 16:9 (~163 PPI)
                hiDPI: true,
                modes: [
                    DisplayModeSpec(width: 3840, height: 2160, refreshRate: 60),
                    DisplayModeSpec(width: 2560, height: 1440, refreshRate: 60),
                    DisplayModeSpec(width: 1920, height: 1080, refreshRate: 60),
                    DisplayModeSpec(width: 1600, height: 900, refreshRate: 60),
                    DisplayModeSpec(width: 1280, height: 720, refreshRate: 60),
                ],
                preferredLogicalWidth: 1920,
                preferredLogicalHeight: 1080,
                preferredHiDPI: true,
                preferredRefreshRate: 60.0
            )
        case .uhd4KNative:
            return VirtualDisplayProfile(
                id: id,
                name: name ?? "Virtual 4K Native",
                maxPixelsWide: 3840,
                maxPixelsHigh: 2160,
                physicalWidthMM: 698,
                physicalHeightMM: 392, // 32" 16:9
                hiDPI: true,
                modes: [
                    DisplayModeSpec(width: 3840, height: 2160, refreshRate: 60),
                    DisplayModeSpec(width: 2560, height: 1440, refreshRate: 60),
                    DisplayModeSpec(width: 1920, height: 1080, refreshRate: 60),
                    DisplayModeSpec(width: 1600, height: 900, refreshRate: 60),
                    DisplayModeSpec(width: 1280, height: 720, refreshRate: 60),
                ],
                preferredLogicalWidth: 3840,
                preferredLogicalHeight: 2160,
                preferredHiDPI: false,
                preferredRefreshRate: 60.0
            )
        case .retina5K:
            return VirtualDisplayProfile(
                id: id,
                name: name ?? "Virtual 5K Studio",
                maxPixelsWide: 5120,
                maxPixelsHigh: 2880,
                physicalWidthMM: 597,
                physicalHeightMM: 336, // 27" 5K Apple Studio Display (218 PPI)
                hiDPI: true,
                modes: [
                    DisplayModeSpec(width: 5120, height: 2880, refreshRate: 60),
                    DisplayModeSpec(width: 3840, height: 2160, refreshRate: 60),
                    DisplayModeSpec(width: 2560, height: 1440, refreshRate: 60),
                    DisplayModeSpec(width: 2304, height: 1296, refreshRate: 60),
                    DisplayModeSpec(width: 2048, height: 1152, refreshRate: 60),
                    DisplayModeSpec(width: 1920, height: 1080, refreshRate: 60),
                    DisplayModeSpec(width: 1600, height: 900, refreshRate: 60),
                ],
                preferredLogicalWidth: 2560,
                preferredLogicalHeight: 1440,
                preferredHiDPI: true,
                preferredRefreshRate: 60.0
            )
        case .supersample4K8K:
            return VirtualDisplayProfile(
                id: id,
                name: name ?? "Virtual 4K Ultra HiDPI",
                maxPixelsWide: 7680,
                maxPixelsHigh: 4320,
                physicalWidthMM: 698,
                physicalHeightMM: 392,
                hiDPI: true,
                modes: [
                    DisplayModeSpec(width: 7680, height: 4320, refreshRate: 60),
                    DisplayModeSpec(width: 3840, height: 2160, refreshRate: 60),
                    DisplayModeSpec(width: 3200, height: 1800, refreshRate: 60),
                    DisplayModeSpec(width: 3008, height: 1692, refreshRate: 60),
                    DisplayModeSpec(width: 2560, height: 1440, refreshRate: 60),
                    DisplayModeSpec(width: 1920, height: 1080, refreshRate: 60),
                ],
                preferredLogicalWidth: 2560,
                preferredLogicalHeight: 1440,
                preferredHiDPI: true,
                preferredRefreshRate: 60.0
            )
        case .ultrawideVR:
            return VirtualDisplayProfile(
                id: id,
                name: name ?? "Virtual VR Ultrawide",
                maxPixelsWide: 3840,
                maxPixelsHigh: 1600,
                physicalWidthMM: 880,
                physicalHeightMM: 367, // 38" 21:9
                hiDPI: true,
                modes: [
                    DisplayModeSpec(width: 3840, height: 1600, refreshRate: 60),
                    DisplayModeSpec(width: 3440, height: 1440, refreshRate: 60),
                    DisplayModeSpec(width: 2560, height: 1080, refreshRate: 60),
                    DisplayModeSpec(width: 1920, height: 800, refreshRate: 60),
                ],
                preferredLogicalWidth: 1920,
                preferredLogicalHeight: 800,
                preferredHiDPI: true,
                preferredRefreshRate: 60.0
            )
        case .qhd2K:
            return VirtualDisplayProfile(
                id: id,
                name: name ?? "Virtual 2K Display",
                maxPixelsWide: 2560,
                maxPixelsHigh: 1440,
                physicalWidthMM: 597,
                physicalHeightMM: 336,
                hiDPI: true,
                modes: [
                    DisplayModeSpec(width: 2560, height: 1440, refreshRate: 60),
                    DisplayModeSpec(width: 1920, height: 1080, refreshRate: 60),
                    DisplayModeSpec(width: 1280, height: 720, refreshRate: 60),
                ],
                preferredLogicalWidth: 2560,
                preferredLogicalHeight: 1440,
                preferredHiDPI: false,
                preferredRefreshRate: 60.0
            )
        }
    }
}

// MARK: - App Configuration

public struct AppConfiguration: Codable, Equatable {
    public var profiles: [VirtualDisplayProfile]
    public var showMenuBarResolution: Bool

    public init(profiles: [VirtualDisplayProfile], showMenuBarResolution: Bool = true) {
        self.profiles = profiles
        self.showMenuBarResolution = showMenuBarResolution
    }

    public static func defaultConfig() -> AppConfiguration {
        // Default: 5K backing canvas (or 4K)? Wait: 4K Studio with 3840x2160 native + 1920x1080 HiDPI
        // Defaulting to 5K Studio OR 4K HiDPI: 4K HiDPI directly matches "调整成 4K" with zero overhead,
        // and starts cleanly at 3840x2160 pixel resolution (1920x1080 HiDPI or switchable 1-click to 3840x2160 1x).
        return AppConfiguration(profiles: [
            VirtualDisplayPresetKind.uhd4KHiDPI.makeProfile(name: "Virtual 4K Studio")
        ])
    }
}

// MARK: - Live Display Modes & Diagnostics

public struct DisplayModeSnapshot: Codable, Identifiable, Equatable, Hashable {
    public var id: String { "\(ioModeID)-\(logicalWidth)x\(logicalHeight)-\(pixelWidth)x\(pixelHeight)-\(Int((refreshRate * 100).rounded()))" }
    public let ioModeID: Int32
    public let logicalWidth: Int
    public let logicalHeight: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let refreshRate: Double
    public let isHiDPI: Bool
    public let isUsableForDesktopGUI: Bool
    public let isCurrent: Bool
    public let source: String // "CG" or "CGS"

    public var scaleFactor: Double {
        guard logicalWidth > 0 else { return 1.0 }
        return Double(pixelWidth) / Double(logicalWidth)
    }

    public var label: String {
        let hz = refreshRate > 0 ? String(format: "%.0fHz", refreshRate) : "Default"
        let dpiTag = isHiDPI ? "HiDPI (\(pixelWidth)×\(pixelHeight)px)" : "1x"
        return "\(logicalWidth) × \(logicalHeight) · \(dpiTag) · \(hz)"
    }
}

public struct LiveDisplayDiagnostics: Codable, Identifiable, Equatable {
    public var id: UInt32 { displayID }
    public let displayID: UInt32
    public let uuid: String
    public let name: String
    public let caDeviceName: String
    public let vendorID: UInt32
    public let productID: UInt32
    public let serialNumber: UInt32
    public let isBuiltin: Bool
    public let isMain: Bool
    public let isOnline: Bool
    public let isActive: Bool
    public let isVirtualDevice: Bool
    public let isSystemHeadlessFallback: Bool
    public let isManagedVirtual: Bool
    public let managedProfileID: UUID?
    public let mirrorSourceID: UInt32
    public let boundsX: Double
    public let boundsY: Double
    public let boundsWidth: Double
    public let boundsHeight: Double
    public let logicalWidth: Int
    public let logicalHeight: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let scaleFactor: Double
    public let refreshRate: Double
    public let rotation: Double
    public let physicalWidthMM: Double
    public let physicalHeightMM: Double
    public let ppi: Double
    public let bitsPerSample: UInt32
    public let bitsPerPixel: UInt32
    public let isHDREnabled: Bool
    public let supportsHDR: Bool
    public let maxEDRHeadroom: Double
    public let currentEDRHeadroom: Double
    public let colorSpaceName: String
    public let iccProfilePath: String?
    public let availableModeCount: Int
    public let modes: [DisplayModeSnapshot]
    public let rawCoreDisplayInfo: [String: String]
}

// MARK: - Local Control IPC Protocol (for vdctl)

public struct ControlRequest: Codable {
    public var command: String
    public var args: [String: String]

    public init(command: String, args: [String: String] = [:]) {
        self.command = command
        self.args = args
    }
}

public struct ControlResponse: Codable {
    public var ok: Bool
    public var message: String
    public var dataJSON: String?

    public init(ok: Bool, message: String, dataJSON: String? = nil) {
        self.ok = ok
        self.message = message
        self.dataJSON = dataJSON
    }
}
