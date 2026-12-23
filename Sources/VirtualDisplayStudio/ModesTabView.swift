import SwiftUI
import VirtualDisplayCore

struct ModesTabView: View {
    @ObservedObject var state: AppState
    @State private var filter: ModeFilter = .all
    @State private var searchText: String = ""

    enum ModeFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case hidpi = "仅 HiDPI (Retina)"
        case native1x = "仅 1x 原生"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("实时分辨率切换与屏幕拓扑")
                        .font(.title2.bold())
                    Text("列出 macOS 暴露的完整 CG / CGS 显示模式，点击即可零延迟切换")
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    state.refreshNow()
                } label: {
                    Label("刷新模式列表", systemImage: "arrow.clockwise")
                }
            }

            // Online displays switcher
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(state.liveDisplays) { disp in
                        let selected = disp.displayID == state.selectedDisplayID
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(disp.name).font(.callout.bold())
                                if disp.isMain {
                                    Text("主屏").font(.caption2.bold())
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Color.blue.opacity(0.2), in: Capsule())
                                }
                                if disp.isManagedVirtual {
                                    Text("虚拟屏").font(.caption2.bold())
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Color.green.opacity(0.2), in: Capsule())
                                } else if disp.isSystemHeadlessFallback {
                                    Text("系统无头占位").font(.caption2.bold())
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Color.orange.opacity(0.2), in: Capsule())
                                }
                            }
                            Text("ID #\(disp.displayID) · \(disp.logicalWidth)×\(disp.logicalHeight) (\(disp.pixelWidth)×\(disp.pixelHeight)px) · \(String(format: "%.0fHz", disp.refreshRate))")
                                .font(.caption.monospaced())
                                .foregroundColor(.secondary)
                        }
                        .padding(10)
                        .background(selected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Color.accentColor : Color.secondary.opacity(0.2)))
                        .onTapGesture {
                            state.selectedDisplayID = disp.displayID
                            state.refreshNow()
                        }
                    }
                }
            }

            if let disp = state.selectedLiveDisplay {
                // Topology Quick Controls
                GroupBox("当前屏幕拓扑控制 — \(disp.name) (ID #\(disp.displayID))") {
                    HStack(spacing: 12) {
                        Button {
                            state.promoteToMain(disp.displayID)
                        } label: {
                            Label(disp.isMain ? "已是主显示器" : "设为系统主显示器", systemImage: "star.fill")
                        }
                        .disabled(disp.isMain)
                        .buttonStyle(.borderedProminent)

                        Divider().frame(height: 20)

                        Text("旋转:").font(.callout)
                        ForEach([0, 90, 180, 270], id: \.self) { deg in
                            Button("\(deg)°") {
                                state.setRotation(deg, on: disp.displayID)
                            }
                            .buttonStyle(.bordered)
                            .tint(Int(disp.rotation.rounded()) == deg ? .accentColor : .secondary)
                        }

                        Spacer()

                        if disp.isManagedVirtual {
                            Button("隐藏系统 1080p 占位屏") {
                                VirtualDisplayEngine.shared.hideHeadlessFallbackDisplays(keeping: disp.displayID)
                                state.refreshNow()
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(.top, 4)
                }

                // Filter & Search bar
                HStack {
                    Picker("筛选", selection: $filter) {
                        ForEach(ModeFilter.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)

                    Spacer()

                    TextField("搜索分辨率（如 7680 / 5120 / 3840 / 2560）", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 240)
                }

                // Modes List
                let filteredModes = disp.modes.filter { m in
                    switch filter {
                    case .all: break
                    case .hidpi: if !m.isHiDPI { return false }
                    case .native1x: if m.isHiDPI { return false }
                    }
                    if !searchText.isEmpty {
                        let q = searchText.lowercased()
                        let s = "\(m.logicalWidth)x\(m.logicalHeight) \(m.pixelWidth)x\(m.pixelHeight) \(Int(m.refreshRate))".lowercased()
                        if !s.contains(q) { return false }
                    }
                    return true
                }

                List(filteredModes) { mode in
                    HStack(spacing: 12) {
                        Image(systemName: mode.isCurrent ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(mode.isCurrent ? .green : .secondary)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text("\(mode.logicalWidth) × \(mode.logicalHeight)")
                                    .font(.body.monospaced().bold())
                                if mode.isHiDPI {
                                    Text("HiDPI \(String(format: "%.0fx", mode.scaleFactor))")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.2), in: Capsule())
                                } else {
                                    Text("1x 原生")
                                        .font(.caption2)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color.secondary.opacity(0.15), in: Capsule())
                                }
                                Text("渲染像素 \(mode.pixelWidth) × \(mode.pixelHeight)")
                                    .font(.caption.monospaced())
                                    .foregroundColor(.secondary)
                            }
                            Text("刷新率: \(mode.refreshRate > 0 ? String(format: "%.2f Hz", mode.refreshRate) : "默认")  ·  modeID: \(mode.ioModeID)  ·  来源: \(mode.source)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }

                        Spacer()

                        Button(mode.isCurrent ? "当前生效" : "切换") {
                            state.switchMode(mode, on: disp.displayID)
                        }
                        .buttonStyle(.bordered)
                        .disabled(mode.isCurrent)
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .cornerRadius(8)
            }
        }
        .padding(20)
    }
}
