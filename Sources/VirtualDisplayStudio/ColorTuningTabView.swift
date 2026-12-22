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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("色彩空间、HDR 管线与实时 LUT 画质调校")
                            .font(.title2.bold())
                        Text("配置虚拟屏硬件级 CIE 1931 三原色 / ColorSync ICC / 16-bit 合成管线，以及零闪烁实时 Gamma、对比度与色温")
                            .font(.callout)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button {
                        state.onOpenTestPattern?(state.selectedDisplayID)
                    } label: {
                        Label("打开测试图辅助调色", systemImage: "checkerboard.rectangle")
                    }
                    .buttonStyle(.bordered)
                }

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
            gammaDraft = p.gammaTuning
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

    // MARK: - Live LUT Section

    private var liveGammaSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("实时 LUT 画面调校（即时生效、不重建显示器）", systemImage: "slider.horizontal.3")
                        .font(.headline)
                    Spacer()
                    Toggle("A/B 暂停对比 (原画)", isOn: Binding(
                        get: { gammaDraft.isPaused },
                        set: { val in
                            gammaDraft.isPaused = val
                            pushGammaLive()
                        }
                    ))
                    .toggleStyle(.button)
                    .controlSize(.small)

                    Button("一键重置线性") {
                        gammaDraft = GammaTuningConfig()
                        pushGammaLive()
                    }
                    .controlSize(.small)
                }

                sliderRow("整体亮度 / 增益 (Gain)", value: $gammaDraft.gain, range: -80...60, unit: "%")
                sliderRow("对比度 (Contrast)", value: $gammaDraft.contrast, range: -80...80, unit: "%")
                sliderRow("全局 Gamma 曲线", value: $gammaDraft.gamma, range: -80...80, unit: "")
                sliderRow("色温 (≈ \(gammaDraft.approximateKelvin)K，左冷右暖)", value: $gammaDraft.colorTemperature, range: -100...100, unit: "")

                DisclosureGroup("精细 RGB 独立通道微调 (白平衡 / 偏色校准)") {
                    VStack(spacing: 8) {
                        sliderRow("红通道 Gain (R)", value: $gammaDraft.rGain, range: -50...50, unit: "%")
                        sliderRow("绿通道 Gain (G)", value: $gammaDraft.gGain, range: -50...50, unit: "%")
                        sliderRow("蓝通道 Gain (B)", value: $gammaDraft.bGain, range: -50...50, unit: "%")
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
                .frame(width: 225, alignment: .leading)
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
        GroupBox("底层描述器色域坐标 (CIE 1931 xy) 与合成管线（应用时会重建/热更新虚拟屏）") {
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
                    Text("合成器 Transfer Function / 高位深管线（借鉴 force-hidpi）").font(.callout.bold())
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
