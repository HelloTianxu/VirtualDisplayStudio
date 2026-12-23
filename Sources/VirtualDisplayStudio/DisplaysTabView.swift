import SwiftUI
import VirtualDisplayCore

struct DisplaysTabView: View {
    @ObservedObject var state: AppState

    @State private var draft: VirtualDisplayProfile?
    @State private var newModeW: String = "2560"
    @State private var newModeH: String = "1440"
    @State private var newModeHz: String = "60"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerSection
                presetsSection
                profileSelectorSection
                if let binding = draftBinding {
                    editorSection(binding)
                }
            }
            .padding(20)
        }
        .onAppear { syncDraftFromState() }
        .onChange(of: state.selectedProfileID) { _, _ in syncDraftFromState() }
        .onChange(of: state.config.profiles) { _, _ in syncDraftFromState() }
    }

    private func syncDraftFromState() {
        draft = state.selectedProfile
    }

    private var draftBinding: Binding<VirtualDisplayProfile>? {
        guard draft != nil else { return nil }
        return Binding(
            get: { draft ?? state.selectedProfile ?? VirtualDisplayPresetKind.uhd8KStudio.makeProfile() },
            set: { draft = $0 }
        )
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("虚拟显示器管理与画质预设")
                    .font(.title2.bold())
                Text("默认提供 8K / 8K HiDPI（最高 15360×8640 物理画布），支持 8K/6K/5K/4K 全档视网膜缩放与无头自动主屏")
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button {
                state.addProfile(from: .uhd8KStudio)
            } label: {
                Label("新增虚拟屏", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .disabled(state.isBusy)
        }
    }

    // MARK: - Presets Gallery

    private var presetsSection: some View {
        GroupBox("一键应用推荐画质预设（直接更新当前选中虚拟屏）") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10)], spacing: 10) {
                ForEach(VirtualDisplayPresetKind.allCases) { preset in
                    Button {
                        Task { await state.applyPresetToSelected(preset) }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(preset.title)
                                .font(.callout.bold())
                                .foregroundColor(.primary)
                            Text(preset.subtitle)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2)))
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isBusy)
                }
            }
            .padding(.top, 6)
        }
    }

    // MARK: - Profiles List

    private var profileSelectorSection: some View {
        GroupBox("已配置的虚拟显示器") {
            VStack(spacing: 8) {
                ForEach(state.config.profiles) { profile in
                    let isSelected = profile.id == state.selectedProfile?.id
                    let active = state.isProfileActive(profile.id)
                    let did = state.activeDisplayID(for: profile.id)

                    HStack(spacing: 12) {
                        Circle()
                            .fill(active ? Color.green : Color.gray.opacity(0.5))
                            .frame(width: 10, height: 10)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(profile.name).font(.headline)
                                if let did {
                                    Text("ID #\(did)")
                                        .font(.caption2.monospaced())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Color.green.opacity(0.18), in: Capsule())
                                }
                            }
                            Text("物理画布 \(profile.maxPixelsWide)×\(profile.maxPixelsHigh) · 首选 \(profile.preferredLogicalWidth)×\(profile.preferredLogicalHeight) \(profile.preferredHiDPI ? "HiDPI" : "1x") @\(Int(profile.preferredRefreshRate))Hz · \(String(format: "%.1f\"", profile.diagonalInches)) (\(Int(profile.computedPPI)) PPI)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()

                        Button(active ? "断开" : "连接") {
                            Task {
                                if active {
                                    await state.disconnectProfile(profile.id)
                                } else {
                                    await state.connectProfile(profile.id)
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(state.isBusy)

                        if state.config.profiles.count > 1 {
                            Button(role: .destructive) {
                                Task { await state.deleteProfile(profile.id) }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .disabled(state.isBusy)
                        }
                    }
                    .padding(10)
                    .background(
                        isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        state.selectedProfileID = profile.id
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    // MARK: - Detailed Parameter Editor

    private func editorSection(_ profile: Binding<VirtualDisplayProfile>) -> some View {
        GroupBox("高级几何与描述器参数调试（修改后点击「保存并应用」）") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading) {
                        Text("显示器名称").font(.caption).foregroundColor(.secondary)
                        TextField("名称", text: profile.name)
                            .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading) {
                        Text("最大物理画布宽 (maxPixelsWide)").font(.caption).foregroundColor(.secondary)
                        TextField("15360", value: profile.maxPixelsWide, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 140)
                    }

                    VStack(alignment: .leading) {
                        Text("最大物理画布高 (maxPixelsHigh)").font(.caption).foregroundColor(.secondary)
                        TextField("8640", value: profile.maxPixelsHigh, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 140)
                    }
                }

                HStack(spacing: 8) {
                    Text("快速画布上限:").font(.caption).foregroundColor(.secondary)
                    ForEach([
                        ("8K HiDPI (15360×8640)", 15360, 8640),
                        ("8K (7680×4320)", 7680, 4320),
                        ("5K (5120×2880)", 5120, 2880),
                        ("4K (3840×2160)", 3840, 2160)
                    ], id: \.0) { label, w, h in
                        Button(label) {
                            profile.wrappedValue.maxPixelsWide = w
                            profile.wrappedValue.maxPixelsHigh = h
                            if w >= 15360 {
                                profile.wrappedValue.hiDPI = true
                            }
                        }
                        .controlSize(.mini)
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                }

                HStack(spacing: 16) {
                    VStack(alignment: .leading) {
                        Text("物理尺寸对角线: \(String(format: "%.1f", profile.wrappedValue.diagonalInches)) 英寸 · \(Int(profile.wrappedValue.physicalWidthMM))×\(Int(profile.wrappedValue.physicalHeightMM)) mm · 计算 PPI ≈ \(Int(profile.wrappedValue.computedPPI))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Slider(
                            value: Binding(
                                get: { profile.wrappedValue.diagonalInches },
                                set: { profile.wrappedValue.setDiagonalInches($0) }
                            ),
                            in: 13...65,
                            step: 0.5
                        )
                    }
                }

                Divider()

                // Preferred Startup Mode & Behavior toggles
                HStack(spacing: 16) {
                    VStack(alignment: .leading) {
                        Text("默认启动逻辑宽").font(.caption).foregroundColor(.secondary)
                        TextField("1920", value: profile.preferredLogicalWidth, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 100)
                    }
                    VStack(alignment: .leading) {
                        Text("默认启动逻辑高").font(.caption).foregroundColor(.secondary)
                        TextField("1080", value: profile.preferredLogicalHeight, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 100)
                    }
                    VStack(alignment: .leading) {
                        Text("默认刷新率 Hz").font(.caption).foregroundColor(.secondary)
                        Picker("", selection: profile.preferredRefreshRate) {
                            ForEach([60.0, 72.0, 90.0, 120.0], id: \.self) { hz in
                                Text("\(Int(hz)) Hz").tag(hz)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 95)
                    }
                    Toggle("启动为 2x HiDPI", isOn: profile.preferredHiDPI)
                    Toggle("启用 HiDPI 能力", isOn: profile.hiDPI)
                }

                HStack(spacing: 20) {
                    Toggle("软件启动时自动连接", isOn: profile.autoConnect)
                    Toggle("上线后自动设为主显示器", isOn: profile.autoSetMain)
                    Toggle("自动隐藏系统 1080p 无头占位屏", isOn: profile.hideHeadlessFallback)
                }
                .font(.callout)

                Divider()

                // Custom Modes Table
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("注册到 macOS 的模式列表 (\(profile.wrappedValue.modes.count) 个)").font(.callout.bold())
                        Spacer()
                        Button("填入 16:9 完整梯队") {
                            let maxW = profile.wrappedValue.hiDPI ? min(7680, profile.wrappedValue.maxPixelsWide) : profile.wrappedValue.maxPixelsWide
                            let maxH = profile.wrappedValue.hiDPI ? min(4320, profile.wrappedValue.maxPixelsHigh) : profile.wrappedValue.maxPixelsHigh
                            let hz = profile.wrappedValue.preferredRefreshRate
                            let candidates = [
                                (7680, 4320), (6016, 3384), (5120, 2880), (3840, 2160), (3200, 1800),
                                (3008, 1692), (2560, 1440), (2304, 1296), (2048, 1152),
                                (1920, 1080), (1600, 900), (1280, 720)
                            ]
                            profile.wrappedValue.modes = candidates
                                .filter { $0.0 <= maxW && $0.1 <= maxH }
                                .map { DisplayModeSpec(width: $0.0, height: $0.1, refreshRate: hz) }
                        }
                        .controlSize(.small)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 6)], spacing: 6) {
                        ForEach(profile.wrappedValue.modes) { mode in
                            HStack {
                                Text(mode.label).font(.caption.monospaced())
                                Spacer()
                                Button {
                                    profile.wrappedValue.modes.removeAll { $0.id == mode.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("宽", text: $newModeW).textFieldStyle(.roundedBorder).frame(width: 75)
                        Text("×")
                        TextField("高", text: $newModeH).textFieldStyle(.roundedBorder).frame(width: 75)
                        Text("@")
                        TextField("Hz", text: $newModeHz).textFieldStyle(.roundedBorder).frame(width: 60)
                        Button("添加模式") {
                            if let w = Int(newModeW), let h = Int(newModeH), let hz = Double(newModeHz), w >= 640, h >= 480 {
                                profile.wrappedValue.modes.append(DisplayModeSpec(width: w, height: h, refreshRate: hz))
                            }
                        }
                        .controlSize(.small)
                    }
                }

                Divider()

                HStack {
                    Button("保存并应用到虚拟显示器") {
                        let p = profile.wrappedValue
                        Task { await state.updateAndApplyProfile(p) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(state.isBusy)

                    Button("强制重建虚拟屏") {
                        let p = profile.wrappedValue
                        Task {
                            if let idx = state.config.profiles.firstIndex(where: { $0.id == p.id }) {
                                state.config.profiles[idx] = p
                                state.saveConfig()
                            }
                            await state.connectProfile(p.id)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(state.isBusy)

                    Spacer()

                    Button("还原未保存修改") {
                        syncDraftFromState()
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                }
            }
            .padding(.top, 6)
        }
    }
}
