import SwiftUI
import VirtualDisplayCore

enum StudioTab: String, CaseIterable, Identifiable {
    case displays = "虚拟屏与预设"
    case modes = "分辨率与拓扑"
    case color = "色彩与画质调校"
    case diagnostics = "底层诊断与自启"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .displays: return "display.2"
        case .modes: return "rectangle.expand.vertical"
        case .color: return "paintpalette"
        case .diagnostics: return "waveform.path.ecg.rectangle"
        }
    }
}

struct StudioWindowView: View {
    @ObservedObject var state: AppState
    @State var selectedTab: StudioTab = .displays
    var showcaseGammaOverride: GammaTuningConfig? = nil

    var body: some View {
        NavigationSplitView {
            List(StudioTab.allCases, selection: $selectedTab) { tab in
                Label(tab.rawValue, systemImage: tab.icon)
                    .tag(tab)
            }
            .navigationSplitViewColumnWidth(min: 175, ideal: 195, max: 230)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Divider()
                    if let main = state.liveDisplays.first(where: { $0.isMain }) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(main.isManagedVirtual ? Color.green : Color.orange)
                                .frame(width: 8, height: 8)
                            Text(main.name)
                                .font(.caption.bold())
                                .lineLimit(1)
                        }
                        Text("\(main.logicalWidth)×\(main.logicalHeight) \(main.scaleFactor > 1.1 ? "HiDPI" : "1x") · \(main.pixelWidth)×\(main.pixelHeight)px")
                            .font(.caption2.monospaced())
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Button("刷新状态") { state.refreshNow() }
                            .controlSize(.small)
                        Button("测试图") { state.onOpenTestPattern?(state.selectedDisplayID) }
                            .controlSize(.small)
                    }
                }
                .padding(10)
            }
        } detail: {
            VStack(spacing: 0) {
                if let banner = state.statusBanner {
                    HStack {
                        Image(systemName: "info.circle.fill")
                            .foregroundColor(.accentColor)
                        Text(banner)
                            .font(.callout)
                        Spacer()
                        Button("关闭") { state.statusBanner = nil }
                            .buttonStyle(.plain)
                            .font(.caption)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.accentColor.opacity(0.12))
                }

                Group {
                    switch selectedTab {
                    case .displays:
                        DisplaysTabView(state: state)
                    case .modes:
                        ModesTabView(state: state)
                    case .color:
                        ColorTuningTabView(state: state, showcaseGammaOverride: showcaseGammaOverride)
                    case .diagnostics:
                        DiagnosticsTabView(state: state)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
