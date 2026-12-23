import SwiftUI
import AppKit
import VirtualDisplayCore

struct DiagnosticsTabView: View {
    @ObservedObject var state: AppState
    @State private var showRawInfo = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("底层图形管线诊断、无头守护与开机自启")
                            .font(.title2.bold())
                        Text("实时观测 SkyLight 位深、HDR/EDR Headroom、CoreDisplay 原始属性与无头占位屏状态")
                            .font(.callout)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button {
                        state.onOpenTestPattern?(state.selectedDisplayID)
                    } label: {
                        Label("画质测试图", systemImage: "checkerboard.rectangle")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        let report = DisplayDiagnostics.shared.formatTextReport()
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(report, forType: .string)
                        state.setBanner("已复制完整诊断报告到剪贴板")
                    } label: {
                        Label("复制诊断报告", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                }

                // System & LaunchAgent Card
                GroupBox("无头常驻与开机自启 (LaunchAgent)") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("登录 macOS 时自动启动 VirtualDisplay Studio 并自动挂载 8K 虚拟屏", isOn: Binding(
                            get: { state.launchAtLogin },
                            set: { state.toggleLaunchAtLogin($0) }
                        ))
                        .font(.callout.bold())

                        Toggle("菜单栏图标旁显示当前分辨率标签（如 8K HiDPI / 4K@8K）", isOn: Binding(
                            get: { state.config.showMenuBarResolution },
                            set: {
                                state.config.showMenuBarResolution = $0
                                state.saveConfig()
                            }
                        ))

                        HStack(spacing: 12) {
                            Text("配置文件: \((ConfigStore.shared.configURL.path as NSString).abbreviatingWithTildeInPath)")
                                .font(.caption.monospaced())
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                            Spacer()
                            Button("在 Finder 中显示") {
                                NSWorkspace.shared.activateFileViewerSelecting([ConfigStore.shared.configURL])
                            }
                            .controlSize(.small)
                        }

                        Text("CLI 远程调试: 终端可直接运行 `vdctl status`、`vdctl modes`、`vdctl preset 8k-hidpi`、`vdctl set-mode 7680 4320 --hidpi`、`vdctl diag`。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 4)
                }

                // Per-Display Telemetry Cards
                ForEach(state.liveDisplays) { d in
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Display #\(d.displayID) — \(d.name)")
                                    .font(.headline)
                                if d.isMain { badge("主显示器", color: .blue) }
                                if d.isManagedVirtual { badge("Studio 虚拟屏", color: .green) }
                                if d.isSystemHeadlessFallback { badge("macOS 1080p 占位屏", color: .orange) }
                                Spacer()
                                Text(d.caDeviceName)
                                    .font(.caption.monospaced())
                                    .foregroundColor(.secondary)
                            }

                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                                metric("逻辑分辨率", "\(d.logicalWidth) × \(d.logicalHeight) pt")
                                metric("物理渲染像素", "\(d.pixelWidth) × \(d.pixelHeight) px")
                                metric("缩放 / HiDPI", String(format: "%.1fx %@", d.scaleFactor, d.scaleFactor > 1.1 ? "(Retina)" : "(1x)"))
                                metric("实际刷新率", String(format: "%.2f Hz", d.refreshRate))
                                metric("SkyLight 位深", "\(d.bitsPerSample) bpc / \(d.bitsPerPixel) bpp")
                                metric("HDR / EDR", "\(d.isHDREnabled ? "ON" : "OFF") (cap=\(d.supportsHDR ? "Y" : "N")) · EDR \(String(format: "%.2f", d.maxEDRHeadroom))x")
                                metric("ColorSync", d.colorSpaceName)
                                metric("物理尺寸 / PPI", "\(Int(d.physicalWidthMM))×\(Int(d.physicalHeightMM)) mm · \(Int(d.ppi)) PPI")
                                metric("桌面坐标 / 旋转", "(\(Int(d.boundsX)), \(Int(d.boundsY))) · \(Int(d.rotation))°")
                                metric("Vendor / Product", String(format: "0x%08x / 0x%08x", d.vendorID, d.productID))
                                metric("可用模式数", "\(d.availableModeCount) 个")
                                metric("UUID", String(d.uuid.prefix(18)) + "…")
                            }

                            DisclosureGroup("CoreDisplay 底层原始字典 (\(d.rawCoreDisplayInfo.count) 项)") {
                                VStack(alignment: .leading, spacing: 3) {
                                    ForEach(d.rawCoreDisplayInfo.keys.sorted(), id: \.self) { k in
                                        HStack(alignment: .top) {
                                            Text(k).font(.caption.monospaced().bold()).frame(width: 240, alignment: .leading)
                                            Text(d.rawCoreDisplayInfo[k] ?? "").font(.caption.monospaced()).foregroundColor(.secondary).textSelection(.enabled)
                                        }
                                    }
                                }
                                .padding(8)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        .padding(4)
                    }
                }

                // Engine Logs
                GroupBox("引擎运行日志") {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            if state.engineLogs.isEmpty {
                                Text("暂无日志").font(.caption).foregroundColor(.secondary)
                            } else {
                                ForEach(Array(state.engineLogs.suffix(40).enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.caption.monospaced())
                                        .textSelection(.enabled)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 130)
                    .padding(6)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(20)
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.2), in: Capsule())
            .foregroundColor(color)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundColor(.secondary)
            Text(value).font(.caption.monospaced()).textSelection(.enabled)
        }
    }
}
