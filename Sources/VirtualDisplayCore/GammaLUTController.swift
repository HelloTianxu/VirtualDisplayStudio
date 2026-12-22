import Foundation
import AppKit
import CoreGraphics
@preconcurrency import ColorSync

/// Live non-destructive display LUT / Gamma / Color Temperature / PQ EOTF controller.
/// Formula and Tanner Helland Kelvin math adapted from didriksg/Crisp (MIT);
/// PQ ST 2084 EOTF decode LUT adapted from sammcj/force-hidpi (MIT).
public final class GammaLUTController: @unchecked Sendable {
    public static let shared = GammaLUTController()

    private let lock = NSLock()
    private var activeTunings: [CGDirectDisplayID: (tuning: GammaTuningConfig, pqCompensation: Bool)] = [:]
    private var observersInstalled = false

    private init() {
        installObservers()
    }

    private func installObservers() {
        guard !observersInstalled else { return }
        observersInstalled = true

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.resetAllDisplays()
        }

        // macOS 27 posts NSScreen.colorSpaceDidChangeNotification after ColorSync resets LUTs
        NotificationCenter.default.addObserver(
            forName: NSScreen.colorSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reapplyAll()
        }

        let distNames = [
            kColorSyncDeviceProfilesNotification,
            kColorSyncDisplayDeviceProfilesNotification
        ].compactMap { $0?.takeUnretainedValue() as String? }

        for name in distNames {
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(name),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.reapplyAll()
            }
        }
    }

    public func apply(_ tuning: GammaTuningConfig, pqCompensation: Bool = false, to displayID: CGDirectDisplayID) {
        lock.lock()
        activeTunings[displayID] = (tuning, pqCompensation)
        lock.unlock()

        if tuning.isPaused {
            if pqCompensation {
                applyPQOnly(to: displayID)
            } else {
                applyLinearIdentity(to: displayID)
            }
            return
        }

        if tuning.isNeutral && !pqCompensation {
            applyLinearIdentity(to: displayID)
            return
        }

        writeCombinedTable(tuning: tuning, pqCompensation: pqCompensation, to: displayID)
    }

    public func reset(displayID: CGDirectDisplayID) {
        lock.lock()
        activeTunings.removeValue(forKey: displayID)
        lock.unlock()
        applyLinearIdentity(to: displayID)
    }

    public func resetAllDisplays() {
        lock.lock()
        let ids = Array(activeTunings.keys)
        activeTunings.removeAll()
        lock.unlock()
        for id in ids {
            applyLinearIdentity(to: id)
        }
    }

    public func reapplyAll() {
        lock.lock()
        let snapshot = activeTunings
        lock.unlock()
        for (id, item) in snapshot {
            apply(item.tuning, pqCompensation: item.pqCompensation, to: id)
        }
    }

    private func applyLinearIdentity(to displayID: CGDirectDisplayID) {
        let size = 256
        var ramp = (0..<size).map { CGGammaValue($0) / CGGammaValue(size - 1) }
        var g = ramp
        var b = ramp
        CGSetDisplayTransferByTable(displayID, UInt32(size), &ramp, &g, &b)
    }

    private func applyPQOnly(to displayID: CGDirectDisplayID) {
        var pq = Self.pqBaseTable
        var g = pq
        var b = pq
        CGSetDisplayTransferByTable(displayID, UInt32(pq.count), &pq, &g, &b)
    }

    private func writeCombinedTable(tuning: GammaTuningConfig, pqCompensation: Bool, to displayID: CGDirectDisplayID) {
        let capacity = 256
        var rTable = [CGGammaValue](repeating: 0, count: capacity)
        var gTable = [CGGammaValue](repeating: 0, count: capacity)
        var bTable = [CGGammaValue](repeating: 0, count: capacity)

        let globalGammaExp = pow(2.0, -tuning.gamma / 100.0)
        let rGammaExp = globalGammaExp * pow(2.0, -tuning.rGamma / 100.0)
        let gGammaExp = globalGammaExp * pow(2.0, -tuning.gGamma / 100.0)
        let bGammaExp = globalGammaExp * pow(2.0, -tuning.bGamma / 100.0)

        let globalGain = max(0.05, 1.0 + tuning.gain / 100.0)
        let rGain = max(0.0, globalGain * (1.0 + tuning.rGain / 100.0))
        let gGain = max(0.0, globalGain * (1.0 + tuning.gGain / 100.0))
        let bGain = max(0.0, globalGain * (1.0 + tuning.bGain / 100.0))

        let (tempR, tempG, tempB) = colorTempFactors(tuning.colorTemperature)
        let contrastShift = tuning.contrast / 250.0

        var rLo = -contrastShift, gLo = -contrastShift, bLo = -contrastShift
        var rHi = rGain * tempR + contrastShift
        var gHi = gGain * tempG + contrastShift
        var bHi = bGain * tempB + contrastShift

        if tuning.isInverted {
            swap(&rLo, &rHi)
            swap(&gLo, &gHi)
            swap(&bLo, &bHi)
        }

        for i in 0..<capacity {
            let baseInput = pqCompensation
                ? Double(Self.pqBaseTable[i])
                : Double(i) / Double(capacity - 1)

            func eval(lo: Double, hi: Double, gam: Double) -> CGGammaValue {
                let curved = pow(max(0.0, min(1.0, baseInput)), gam)
                return CGGammaValue(max(0.0, min(1.0, lo + (hi - lo) * curved)))
            }

            rTable[i] = eval(lo: rLo, hi: rHi, gam: rGammaExp)
            gTable[i] = eval(lo: gLo, hi: gHi, gam: gGammaExp)
            bTable[i] = eval(lo: bLo, hi: bHi, gam: bGammaExp)
        }

        CGSetDisplayTransferByTable(displayID, UInt32(capacity), &rTable, &gTable, &bTable)
    }

    private func colorTempFactors(_ sliderValue: Double) -> (Double, Double, Double) {
        guard abs(sliderValue) >= 0.01 else { return (1.0, 1.0, 1.0) }
        let kelvin: Double = sliderValue > 0
            ? (6500.0 - sliderValue / 100.0 * 4500.0)
            : (6500.0 - sliderValue / 100.0 * 5500.0)
        let (r, g, b) = kelvinToRGB(kelvin)
        let (rN, gN, bN) = kelvinToRGB(6500.0)
        return (rN > 0 ? r / rN : r, gN > 0 ? g / gN : g, bN > 0 ? b / bN : b)
    }

    /// Tanner Helland Kelvin-to-RGB approximation normalized at 6500K.
    private func kelvinToRGB(_ kelvin: Double) -> (Double, Double, Double) {
        let temp = max(1000.0, min(40000.0, kelvin)) / 100.0
        let r: Double = temp <= 66 ? 1.0 : max(0, min(1, 1.292936186 * pow(temp - 60, -0.1332047592)))
        let g: Double = temp <= 66
            ? max(0, min(1, 0.390081579 * log(temp) - 0.631841444))
            : max(0, min(1, 1.129890861 * pow(temp - 60, -0.0755148492)))
        let b: Double
        if temp >= 66 {
            b = 1.0
        } else if temp <= 19 {
            b = 0.0
        } else {
            b = max(0, min(1, 0.543206789 * log(temp - 10) - 1.196254089))
        }
        return (r, g, b)
    }

    /// ST 2084 (PQ) EOTF -> SDR 100-nit reference white gamma 2.2 LUT.
    private static let pqBaseTable: [CGGammaValue] = {
        let size = 256
        var table = [CGGammaValue](repeating: 0, count: size)
        let m1 = 0.1593017578125
        let m2 = 78.84375
        let c1 = 0.8359375
        let c2 = 18.8515625
        let c3 = 18.6875
        let sdrScale = 10000.0 / 100.0

        for i in 0..<size {
            let pq = Double(i) / Double(size - 1)
            let t = pow(pq, 1.0 / m2)
            let den = c2 - c3 * t
            var linear = 0.0
            if den > 0 && t > c1 {
                linear = pow((t - c1) / den, 1.0 / m1)
            }
            let mapped = min(max(linear * sdrScale, 0.0), 1.0)
            table[i] = CGGammaValue(pow(mapped, 1.0 / 2.2))
        }
        return table
    }()
}
