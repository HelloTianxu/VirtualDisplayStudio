import SwiftUI
import VirtualDisplayCore

struct ColorTuningTabView: View {
    @ObservedObject var state: AppState
    @State private var primariesDraft = ColorPrimariesConfig()
    @State private var transferModeDraft: TransferFunctionMode = .standardSDR
    @State private var pqCompDraft: Bool = false
    @State private var isReferenceDraft: Bool = false
    @State private var gammaDraft = GammaTuningConfig()
    @State private var selectedICCPath: String = ""
    @State private var showRGBFineTuning: Bool = true

    /// Optional initial tuning override used only when exporting showcase screenshots.
    var showcaseGammaOverride: GammaTuningConfig? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("色彩空间、色温/色偏与色彩断层调校")
                            .font(.title2.bold())
                        Text("实时分析 RGB 传输曲线、白平衡色温与色偏偏移、256 级灰阶断层，以及 CIE 1931 三原色与 16-bit 合成管线")
                            .font(.callout)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button {
                        state.onOpenTestPattern?(state.selectedDisplayID)
                    } label: {
                        Label("打开测试图辅助分析", systemImage: "checkerboard.rectangle")
                    }
                    .buttonStyle(.borderedProminent)
                }

                // 0. Real-Time Visual Analyzer (RGB Transfer Curve + Color Cast + Banding Strip)
                liveVisualAnalyzerSection

                // 1. Live LUT Color Grading (Instant, Zero Recreate)
                liveGammaSection

                // 2. ColorSync ICC Profile
                iccProfileSection

                // 3. Descriptor Color Primaries & Pipeline
                descriptorColorSection
            }
            .padding(20)
        }
        .onAppear { loadDrafts() }
        .onChange(of: state.selectedProfileID) { _, _ in loadDrafts() }
        .onChange(of: state.selectedDisplayID) { _, _ in loadICCSelection() }
    }

    private func loadDrafts() {
        if let p = state.selectedProfile {
            primariesDraft = p.colorPrimaries
            transferModeDraft = p.transferFunction
            pqCompDraft = p.applyPQCompensationLUT
            isReferenceDraft = p.isReference
            gammaDraft = showcaseGammaOverride ?? p.gammaTuning
        } else if let override = showcaseGammaOverride {
            gammaDraft = override
        }
        loadICCSelection()
    }

    private func loadICCSelection() {
        if let path = state.selectedLiveDisplay?.iccProfilePath {
            selectedICCPath = path
        } else if let pref = state.selectedProfile?.preferredICCProfilePath {
            selectedICCPath = pref
        }
    }

    // MARK: - Live RGB Curve, Color Cast & Banding Analyzer

    private var liveVisualAnalyzerSection: some View {
        let preview = LUTPreviewMath.compute(for: gammaDraft)
        let bpc = state.selectedLiveDisplay?.bitsPerSample ?? 8
        let bandingHint: String = {
            if transferModeDraft == .pq16Bit {
                return "PQ 16-bit 合成（低断层风险）"
            }
            if abs(gammaDraft.contrast) > 35 || abs(gammaDraft.gamma) > 35 {
                return "\(bpc) bpc · 强曲线拉伸（建议切 16-bit 或打开灰阶图检验断层）"
            }
            return "\(bpc) bpc · 标准线性平滑"
        }()

        return GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    // Left: Real-time RGB Transfer LUT Curve Canvas
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("实时 RGB 传输曲线 (LUT Curve)")
                                .font(.caption.bold())
                            Spacer()
                            Text("斜率/偏移直观反映色偏与高光裁切")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Canvas { ctx, size in
                            // Grid
                            for i in 1...3 {
                                let x = size.width * CGFloat(i) / 4
                                let y = size.height * CGFloat(i) / 4
                                var gx = Path()
                                gx.move(to: CGPoint(x: x, y: 0))
                                gx.addLine(to: CGPoint(x: x, y: size.height))
                                ctx.stroke(gx, with: .color(.white.opacity(0.10)), lineWidth: 1)
                                var gy = Path()
                                gy.move(to: CGPoint(x: 0, y: y))
                                gy.addLine(to: CGPoint(x: size.width, y: y))
                                ctx.stroke(gy, with: .color(.white.opacity(0.10)), lineWidth: 1)
                            }
                            // Reference linear diagonal
                            var diag = Path()
                            diag.move(to: CGPoint(x: 0, y: size.height))
                            diag.addLine(to: CGPoint(x: size.width, y: 0))
                            ctx.stroke(diag, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                            func drawCurve(_ vals: [Double], color: Color) {
                                var p = Path()
                                for (idx, v) in vals.enumerated() {
                                    let x = size.width * CGFloat(idx) / CGFloat(max(1, vals.count - 1))
                                    let y = size.height * (1.0 - CGFloat(v))
                                    if idx == 0 { p.move(to: CGPoint(x: x, y: y)) }
                                    else { p.addLine(to: CGPoint(x: x, y: y)) }
                                }
                                ctx.stroke(p, with: .color(color), lineWidth: 2)
                            }

                            drawCurve(preview.rCurve, color: Color(red: 1.0, green: 0.35, blue: 0.35))
                            drawCurve(preview.gCurve, color: Color(red: 0.35, green: 0.95, blue: 0.45))
                            drawCurve(preview.bCurve, color: Color(red: 0.35, green: 0.65, blue: 1.0))
                        }
                        .frame(height: 118)
                        .background(Color(white: 0.08), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
                    }
                    .frame(maxWidth: .infinity)

                    // Right: Color Temp, White Balance Swatch & Color Cast Metrics
                    VStack(alignment: .leading, spacing: 8) {
                        Text("色温与色偏实时诊断")
                            .font(.caption.bold())

                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color(red: preview.whiteR, green: preview.whiteG, blue: preview.whiteB))
                                .frame(width: 56, height: 48)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.35)))
                                .overlay(
                                    Text("\(gammaDraft.approximateKelvin)K")
                                        .font(.caption2.monospaced().bold())
                                        .foregroundColor(.black.opacity(0.75))
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                Text("目标白点: \(gammaDraft.approximateKelvin)K \(kelvinTag(gammaDraft.approximateKelvin))")
                                    .font(.caption.bold())
                                Text(String(format: "RGB 增益比: R %.2f · G %.2f · B %.2f", preview.whiteR, preview.whiteG, preview.whiteB))
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.secondary)
                                Text("色偏判断: \(preview.castDiagnosis)")
                                    .font(.caption2)
                                    .foregroundColor(preview.castDiagnosis == "中性均衡 (D65)" ? .green : .orange)
                            }
                        }

                        Divider()

                        VStack(alignment: .leading, spacing: 3) {
                            Text("色彩断层 (Banding) 管线状态")
                                .font(.caption2.bold())
                            Text(bandingHint)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    .frame(width: 280, alignment: .leading)
                }

                // Bottom: Simulated Post-LUT 256-Step Grayscale & Dark Shadow Banding Strip
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("LUT 模拟灰阶断层预览（左：暗部 0–25% 放大 · 右：全灰阶 0–100%）")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(gammaDraft.isPaused ? "当前处于 A/B 原画暂停态" : "实时输出中")
                            .font(.caption2.bold())
                            .foregroundColor(gammaDraft.isPaused ? .orange : .green)
                    }
                    HStack(spacing: 8) {
                        HStack(spacing: 0) {
                            ForEach(0..<16, id: \.self) { step in
                                let idx = min(preview.rCurve.count - 1, step)
                                Rectangle().fill(Color(red: preview.rCurve[idx], green: preview.gCurve[idx], blue: preview.bCurve[idx]))
                            }
                        }
                        .frame(width: 190, height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))

                        Canvas { ctx, size in
                            let n = preview.rCurve.count
                            let w = size.width / CGFloat(n)
                            for i in 0..<n {
                                let c = Color(red: preview.rCurve[i], green: preview.gCurve[i], blue: preview.bCurve[i])
                                ctx.fill(Path(CGRect(x: CGFloat(i) * w, y: 0, width: w + 0.8, height: size.height)), with: .color(c))
                            }
                        }
                        .frame(height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                    }
                }
            }
            .padding(4)
        }
    }

    private func kelvinTag(_ k: Int) -> String {
        if abs(k - 6500) <= 150 { return "(D65 标准白)" }
        return k < 6500 ? "(偏暖护眼)" : "(偏冷通透)"
    }

    // MARK: - Live LUT Section

    private var liveGammaSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("实时 LUT 画面调校（零闪烁即时生效）", systemImage: "slider.horizontal.3")
                        .font(.headline)
                    Spacer()

                    // Quick Color Temperature presets
                    ForEach([("6500K", 0.0), ("5500K 暖", 22.0), ("4500K 护眼", 44.0), ("7500K 冷", -18.0)], id: \.0) { label, val in
                        Button(label) {
                            gammaDraft.colorTemperature = val
                            pushGammaLive()
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                    }

                    Toggle("A/B 原画对比", isOn: Binding(
                        get: { gammaDraft.isPaused },
                        set: { val in
                            gammaDraft.isPaused = val
                            pushGammaLive()
                        }
                    ))
                    .toggleStyle(.button)
                    .controlSize(.small)

                    Button("重置线性") {
                        gammaDraft = GammaTuningConfig()
                        pushGammaLive()
                    }
                    .controlSize(.small)
                }

                sliderRow("整体亮度 / 增益 (Gain)", value: $gammaDraft.gain, range: -80...60, unit: "%")
                sliderRow("对比度 (Contrast)", value: $gammaDraft.contrast, range: -80...80, unit: "%")
                sliderRow("全局 Gamma 曲线", value: $gammaDraft.gamma, range: -80...80, unit: "")
                sliderRow("色温控制 (≈ \(gammaDraft.approximateKelvin)K，左冷右暖)", value: $gammaDraft.colorTemperature, range: -100...100, unit: "")

                DisclosureGroup("精细 RGB 独立通道校准（修正红/绿/蓝色偏与暗部发灰）", isExpanded: $showRGBFineTuning) {
                    VStack(spacing: 8) {
                        sliderRow("红通道 Gain (R 白平衡)", value: $gammaDraft.rGain, range: -50...50, unit: "%")
                        sliderRow("绿通道 Gain (G 偏绿修正)", value: $gammaDraft.gGain, range: -50...50, unit: "%")
                        sliderRow("蓝通道 Gain (B 偏蓝修正)", value: $gammaDraft.bGain, range: -50...50, unit: "%")
                        sliderRow("红通道 Gamma", value: $gammaDraft.rGamma, range: -50...50, unit: "")
                        sliderRow("绿通道 Gamma", value: $gammaDraft.gGamma, range: -50...50, unit: "")
                        sliderRow("蓝通道 Gamma", value: $gammaDraft.bGamma, range: -50...50, unit: "")
                        Toggle("反色模式 (Invert)", isOn: Binding(
                            get: { gammaDraft.isInverted },
                            set: { v in gammaDraft.isInverted = v; pushGammaLive() }
                        ))
                    }
                    .padding(.top, 6)
                }
            }
            .padding(4)
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        HStack {
            Text(title)
                .font(.callout)
                .frame(width: 245, alignment: .leading)
            Slider(
                value: Binding(
                    get: { value.wrappedValue },
                    set: { v in
                        value.wrappedValue = v
                        pushGammaLive()
                    }
                ),
                in: range,
                step: 1
            )
            Text(String(format: "%+.0f%@", value.wrappedValue, unit))
                .font(.caption.monospaced())
                .frame(width: 60, alignment: .trailing)
        }
    }

    private func pushGammaLive() {
        guard let pid = state.selectedProfile?.id else { return }
        state.updateGammaLive(gammaDraft, for: pid)
    }

    // MARK: - ColorSync ICC Section

    private var iccProfileSection: some View {
        GroupBox("ColorSync ICC 色彩描述文件（安全过滤仅限 RGB 显示器文件）") {
            VStack(alignment: .leading, spacing: 10) {
                if let disp = state.selectedLiveDisplay {
                    HStack {
                        Text("当前生效: ").foregroundColor(.secondary)
                        Text(disp.colorSpaceName).bold()
                        Spacer()
                        ForEach([ColorGamutPreset.displayP3, .sRGB, .rec2020], id: \.self) { preset in
                            Button(preset == .displayP3 ? "Display P3" : (preset == .sRGB ? "sRGB" : "BT.2020")) {
                                if let path = ColorProfileController.shared.systemICCPath(for: preset) {
                                    selectedICCPath = path
                                    state.applyICCProfile(path, to: disp.displayID)
                                }
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                        }
                    }

                    HStack {
                        Picker("选择系统 ICC 文件", selection: $selectedICCPath) {
                            Text("请选择…").tag("")
                            ForEach(state.availableICCProfiles) { item in
                                Text("\(item.name) [\(item.deviceClass)]").tag(item.path)
                            }
                        }
                        .frame(maxWidth: 460)

                        Button("立即应用 ICC") {
                            if !selectedICCPath.isEmpty {
                                state.applyICCProfile(selectedICCPath, to: disp.displayID)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedICCPath.isEmpty)
                    }
                } else {
                    Text("请先连接一个虚拟显示器").foregroundColor(.secondary)
                }
            }
            .padding(.top, 4)
        }
    }

    // MARK: - Descriptor Primaries & Transfer Function

    private var descriptorColorSection: some View {
        GroupBox("底层描述器色域坐标 (CIE 1931 xy) 与抗断层合成管线（应用时会重建/热更新虚拟屏）") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("向 CGVirtualDisplayDescriptor 写入自定义三原色与白点", isOn: $primariesDraft.enabled)

                HStack {
                    Text("色域预设:").frame(width: 80, alignment: .leading)
                    Picker("", selection: Binding(
                        get: { primariesDraft.preset },
                        set: { primariesDraft.applyPreset($0) }
                    )) {
                        ForEach(ColorGamutPreset.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .labelsHidden()
                    .disabled(!primariesDraft.enabled)
                }

                if primariesDraft.enabled {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                        GridRow {
                            Text("原色").font(.caption.bold())
                            Text("CIE x").font(.caption.bold())
                            Text("CIE y").font(.caption.bold())
                        }
                        coordRow("红 Red", pt: $primariesDraft.red)
                        coordRow("绿 Green", pt: $primariesDraft.green)
                        coordRow("蓝 Blue", pt: $primariesDraft.blue)
                        coordRow("白点 White (D65)", pt: $primariesDraft.white)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("合成器 Transfer Function / 16-bit 抗断层管线").font(.callout.bold())
                    Picker("管线模式", selection: $transferModeDraft) {
                        ForEach(TransferFunctionMode.allCases) { tf in
                            Text(tf.displayName).tag(tf)
                        }
                    }
                    .pickerStyle(.radioGroup)

                    HStack(spacing: 20) {
                        Toggle("启用 PQ→SDR EOTF 补偿 LUT（仅在 PQ 16-bit 下且非真 HDR 串流时勾选）", isOn: $pqCompDraft)
                            .disabled(transferModeDraft != .pq16Bit)
                        Toggle("参考模式标记 (isReference)", isOn: $isReferenceDraft)
                    }
                    .font(.callout)
                }

                HStack {
                    Button("应用色域与管线设置") {
                        guard var p = state.selectedProfile else { return }
                        p.colorPrimaries = primariesDraft
                        p.transferFunction = transferModeDraft
                        p.applyPQCompensationLUT = pqCompDraft
                        p.isReference = isReferenceDraft
                        if primariesDraft.enabled,
                           let sysICC = ColorProfileController.shared.systemICCPath(for: primariesDraft.preset) {
                            p.preferredICCProfilePath = sysICC
                        }
                        Task { await state.updateAndApplyProfile(p) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(state.isBusy)

                    Spacer()
                }
            }
            .padding(.top, 4)
        }
    }

    private func coordRow(_ label: String, pt: Binding<ChromaticityPoint>) -> some View {
        GridRow {
            Text(label).font(.caption).frame(width: 110, alignment: .leading)
            TextField("x", value: Binding(
                get: { pt.wrappedValue.x },
                set: { pt.wrappedValue.x = $0; primariesDraft.preset = .custom }
            ), format: .number.precision(.fractionLength(4)))
                .textFieldStyle(.roundedBorder).frame(width: 90)
            TextField("y", value: Binding(
                get: { pt.wrappedValue.y },
                set: { pt.wrappedValue.y = $0; primariesDraft.preset = .custom }
            ), format: .number.precision(.fractionLength(4)))
                .textFieldStyle(.roundedBorder).frame(width: 90)
        }
    }
}

// MARK: - Live LUT Preview Math (matches GammaLUTController)

private struct LUTPreviewData {
    let rCurve: [Double]
    let gCurve: [Double]
    let bCurve: [Double]
    let whiteR: Double
    let whiteG: Double
    let whiteB: Double
    let castDiagnosis: String
}

private enum LUTPreviewMath {
    static func compute(for tuning: GammaTuningConfig) -> LUTPreviewData {
        let count = 64
        if tuning.isPaused || tuning.isNeutral {
            let linear = (0..<count).map { Double($0) / Double(count - 1) }
            return LUTPreviewData(rCurve: linear, gCurve: linear, bCurve: linear, whiteR: 1, whiteG: 1, whiteB: 1, castDiagnosis: "中性均衡 (D65)")
        }

        let globalGammaExp = pow(2.0, -tuning.gamma / 100.0)
        let rGam = globalGammaExp * pow(2.0, -tuning.rGamma / 100.0)
        let gGam = globalGammaExp * pow(2.0, -tuning.gGamma / 100.0)
        let bGam = globalGammaExp * pow(2.0, -tuning.bGamma / 100.0)

        let globalGain = max(0.05, 1.0 + tuning.gain / 100.0)
        let rGain = max(0.0, globalGain * (1.0 + tuning.rGain / 100.0))
        let gGain = max(0.0, globalGain * (1.0 + tuning.gGain / 100.0))
        let bGain = max(0.0, globalGain * (1.0 + tuning.bGain / 100.0))

        let (tR, tG, tB) = colorTempFactors(tuning.colorTemperature)
        let contrastShift = tuning.contrast / 250.0

        var rLo = -contrastShift, gLo = -contrastShift, bLo = -contrastShift
        var rHi = rGain * tR + contrastShift
        var gHi = gGain * tG + contrastShift
        var bHi = bGain * tB + contrastShift
        if tuning.isInverted {
            swap(&rLo, &rHi); swap(&gLo, &gHi); swap(&bLo, &bHi)
        }

        var rC: [Double] = []; var gC: [Double] = []; var bC: [Double] = []
        for i in 0..<count {
            let x = Double(i) / Double(count - 1)
            rC.append(max(0, min(1, rLo + (rHi - rLo) * pow(x, rGam))))
            gC.append(max(0, min(1, gLo + (gHi - gLo) * pow(x, gGam))))
            bC.append(max(0, min(1, bLo + (bHi - bLo) * pow(x, bGam))))
        }

        let wR = rC.last ?? 1
        let wG = gC.last ?? 1
        let wB = bC.last ?? 1
        let maxW = max(wR, wG, wB, 0.001)
        let nR = wR / maxW, nG = wG / maxW, nB = wB / maxW

        let cast: String
        let spread = max(nR, nG, nB) - min(nR, nG, nB)
        if spread < 0.04 {
            cast = "中性均衡 (D65)"
        } else if nR > nB + 0.06 && nG >= nB {
            cast = "偏暖红/黄（可适当加蓝或降色温滑块）"
        } else if nB > nR + 0.06 {
            cast = "偏冷青/蓝（可适当右拉色温偏暖）"
        } else if nG > max(nR, nB) + 0.04 {
            cast = "轻微偏绿（可下调绿通道 Gain）"
        } else {
            cast = "轻微偏品红（可微调绿通道 Gain）"
        }

        return LUTPreviewData(rCurve: rC, gCurve: gC, bCurve: bC, whiteR: nR, whiteG: nG, whiteB: nB, castDiagnosis: cast)
    }

    private static func colorTempFactors(_ sliderValue: Double) -> (Double, Double, Double) {
        guard abs(sliderValue) >= 0.01 else { return (1, 1, 1) }
        let kelvin = sliderValue > 0 ? (6500.0 - sliderValue / 100.0 * 4500.0) : (6500.0 - sliderValue / 100.0 * 5500.0)
        let (r, g, b) = kelvinToRGB(kelvin)
        let (rN, gN, bN) = kelvinToRGB(6500.0)
        return (rN > 0 ? r / rN : r, gN > 0 ? g / gN : g, bN > 0 ? b / bN : b)
    }

    private static func kelvinToRGB(_ kelvin: Double) -> (Double, Double, Double) {
        let temp = max(1000.0, min(40000.0, kelvin)) / 100.0
        let r = temp <= 66 ? 1.0 : max(0, min(1, 1.292936186 * pow(temp - 60, -0.1332047592)))
        let g = temp <= 66 ? max(0, min(1, 0.390081579 * log(temp) - 0.631841444)) : max(0, min(1, 1.129890861 * pow(temp - 60, -0.0755148492)))
        let b: Double = temp >= 66 ? 1.0 : (temp <= 19 ? 0.0 : max(0, min(1, 0.543206789 * log(temp - 10) - 1.196254089)))
        return (r, g, b)
    }
}
