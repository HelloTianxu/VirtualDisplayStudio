import SwiftUI
import AppKit

enum TestPatternKind: String, CaseIterable, Identifiable {
    case sharpness = "HiDPI 锐度 & 字号"
    case grayscale = "256 灰阶 & 色带"
    case gamutP3 = "P3 vs sRGB 色域"
    case contrast = "对比度 & 色温卡"
    case geometry = "边缘网格 & 像素对齐"

    var id: String { rawValue }
}

struct TestPatternView: View {
    @State var pattern: TestPatternKind = .sharpness
    @State private var showHUD: Bool = true
    let onClose: () -> Void
    let onToggleFullscreen: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Group {
                switch pattern {
                case .sharpness: SharpnessPatternView()
                case .grayscale: GrayscalePatternView()
                case .gamutP3: GamutComparePatternView()
                case .contrast: ContrastPatternView()
                case .geometry: GeometryPatternView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showHUD {
                HStack(spacing: 12) {
                    Picker("测试图", selection: $pattern) {
                        ForEach(TestPatternKind.allCases) { p in
                            Text(p.rawValue).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 660)

                    Button("全屏切换", action: onToggleFullscreen)
                        .buttonStyle(.bordered)

                    Button("隐藏工具栏") { showHUD = false }
                        .buttonStyle(.bordered)

                    Button("关闭", action: onClose)
                        .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding(.top, 14)
            } else {
                Button("显示工具栏") { showHUD = true }
                    .buttonStyle(.bordered)
                    .padding(10)
                    .opacity(0.6)
            }
        }
        .background(Color.black)
    }
}

private struct SharpnessPatternView: View {
    var body: some View {
        GeometryReader { geo in
            let screen = NSScreen.main
            let scale = screen?.backingScaleFactor ?? 1.0
            let pxW = Int((screen?.frame.width ?? geo.size.width) * scale)
            let pxH = Int((screen?.frame.height ?? geo.size.height) * scale)

            VStack(spacing: 18) {
                Spacer().frame(height: 52)
                Text("HiDPI / 字体锐度检验 — 当前屏幕 \(Int(screen?.frame.width ?? 0))×\(Int(screen?.frame.height ?? 0)) pt · 物理渲染 \(pxW)×\(pxH) px (\(String(format: "%.1fx", scale)))")
                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)

                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach([9, 10, 11, 12, 14, 16, 20, 26], id: \.self) { sz in
                            Text("\(sz)pt  敏捷的棕色狐狸跳过了懒狗 · The quick brown fox jumps 0123456789")
                                .font(.system(size: CGFloat(sz)))
                                .foregroundColor(.white)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(white: 0.08))
                    .cornerRadius(8)

                    VStack(alignment: .leading, spacing: 8) {
                        ForEach([9, 10, 11, 12, 14, 16, 20, 26], id: \.self) { sz in
                            Text("\(sz)pt  清晰锐利的视网膜文本对照 · Pack my box with five dozen liquor jugs")
                                .font(.system(size: CGFloat(sz)))
                                .foregroundColor(.black)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white)
                    .cornerRadius(8)
                }
                .padding(.horizontal, 24)

                // 1px alternating stripe & pixel grid test
                HStack(spacing: 16) {
                    Canvas { ctx, size in
                        var x: CGFloat = 0
                        var on = true
                        while x < size.width {
                            if on {
                                ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.white))
                            }
                            on.toggle()
                            x += 1
                        }
                    }
                    .frame(height: 110)
                    .overlay(Text("1pt 垂直细线").font(.caption).padding(4).background(.black.opacity(0.7)).foregroundColor(.yellow), alignment: .bottomLeading)

                    Canvas { ctx, size in
                        var y: CGFloat = 0
                        var on = true
                        while y < size.height {
                            if on {
                                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.white))
                            }
                            on.toggle()
                            y += 1
                        }
                    }
                    .frame(height: 110)
                    .overlay(Text("1pt 水平细线").font(.caption).padding(4).background(.black.opacity(0.7)).foregroundColor(.yellow), alignment: .bottomLeading)

                    Canvas { ctx, size in
                        var y: CGFloat = 0
                        var row = 0
                        while y < size.height {
                            var x: CGFloat = 0
                            var col = 0
                            while x < size.width {
                                if (row + col) % 2 == 0 {
                                    ctx.fill(Path(CGRect(x: x, y: y, width: 2, height: 2)), with: .color(.white))
                                }
                                x += 2; col += 1
                            }
                            y += 2; row += 1
                        }
                    }
                    .frame(height: 110)
                    .overlay(Text("2pt 像素棋盘").font(.caption).padding(4).background(.black.opacity(0.7)).foregroundColor(.yellow), alignment: .bottomLeading)
                }
                .padding(.horizontal, 24)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.14))
        }
    }
}

private struct GrayscalePatternView: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer().frame(height: 54)
            Text("256 级连续灰阶 & RGB 单通道色彩断层 (Banding) 分析测试图")
                .foregroundColor(.white).font(.headline)

            LinearGradient(colors: [.black, .white], startPoint: .leading, endPoint: .trailing)
                .frame(height: 68)
                .cornerRadius(6)
                .overlay(Text("全灰阶 256 级渐变").font(.caption2).padding(6).foregroundColor(.yellow), alignment: .bottomLeading)
                .padding(.horizontal, 24)

            // RGB single-channel gradients (banding in video encoders & 8-bit pipelines shows up most strongly here)
            VStack(spacing: 6) {
                LinearGradient(colors: [.black, Color(.displayP3, red: 1, green: 0, blue: 0)], startPoint: .leading, endPoint: .trailing)
                    .frame(height: 30).cornerRadius(4)
                    .overlay(Text("Red 通道渐变 (检验红暗部断层)").font(.caption2).padding(.leading, 8).foregroundColor(.white.opacity(0.8)), alignment: .leading)
                LinearGradient(colors: [.black, Color(.displayP3, red: 0, green: 1, blue: 0)], startPoint: .leading, endPoint: .trailing)
                    .frame(height: 30).cornerRadius(4)
                    .overlay(Text("Green 通道渐变 (检验绿灰阶平滑度)").font(.caption2).padding(.leading, 8).foregroundColor(.white.opacity(0.8)), alignment: .leading)
                LinearGradient(colors: [.black, Color(.displayP3, red: 0, green: 0, blue: 1)], startPoint: .leading, endPoint: .trailing)
                    .frame(height: 30).cornerRadius(4)
                    .overlay(Text("Blue 通道渐变 (H.264/HEVC 串流断层敏感区)").font(.caption2).padding(.leading, 8).foregroundColor(.white.opacity(0.8)), alignment: .leading)
            }
            .padding(.horizontal, 24)

            Text("32 级离散灰阶步进（相邻色块应边界清晰、无偏色发绿/发品红）")
                .foregroundColor(.white).font(.subheadline)

            HStack(spacing: 0) {
                ForEach(0..<32, id: \.self) { idx in
                    let v = Double(idx) / 31.0
                    Rectangle().fill(Color(white: v))
                }
            }
            .frame(height: 64)
            .cornerRadius(6)
            .padding(.horizontal, 24)

            HStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text("暗部细节 (0% → 15%)").foregroundColor(.gray).font(.caption)
                    HStack(spacing: 4) {
                        ForEach(0..<16, id: \.self) { i in
                            let v = Double(i) / 100.0
                            ZStack {
                                Rectangle().fill(Color(white: v))
                                Text("\(i)%").font(.system(size: 9)).foregroundColor(.white.opacity(0.6))
                            }
                        }
                    }
                    .frame(height: 70)
                    .padding(6)
                    .background(Color.black)
                }

                VStack(spacing: 8) {
                    Text("亮部细节 (85% → 100%)").foregroundColor(.gray).font(.caption)
                    HStack(spacing: 4) {
                        ForEach(85...100, id: \.self) { i in
                            let v = Double(i) / 100.0
                            ZStack {
                                Rectangle().fill(Color(white: v))
                                Text("\(i)%").font(.system(size: 9)).foregroundColor(.black.opacity(0.6))
                            }
                        }
                    }
                    .frame(height: 70)
                    .padding(6)
                    .background(Color.white)
                }
            }
            .padding(.horizontal, 24)
            Spacer()
        }
        .background(Color(white: 0.1))
    }
}

private struct GamutComparePatternView: View {
    var body: some View {
        VStack(spacing: 18) {
            Spacer().frame(height: 56)
            Text("Display P3 广色域 vs sRGB 对比（若两半边能看出明显鲜艳度差别，说明广色域管线正常）")
                .foregroundColor(.white).font(.headline)

            HStack(spacing: 18) {
                gamutCard(
                    title: "红色 Red",
                    srgb: Color(.sRGB, red: 1, green: 0, blue: 0, opacity: 1),
                    p3: Color(.displayP3, red: 1, green: 0, blue: 0, opacity: 1)
                )
                gamutCard(
                    title: "绿色 Green",
                    srgb: Color(.sRGB, red: 0, green: 1, blue: 0, opacity: 1),
                    p3: Color(.displayP3, red: 0, green: 1, blue: 0, opacity: 1)
                )
                gamutCard(
                    title: "蓝色 Blue",
                    srgb: Color(.sRGB, red: 0, green: 0, blue: 1, opacity: 1),
                    p3: Color(.displayP3, red: 0, green: 0, blue: 1, opacity: 1)
                )
            }
            .padding(.horizontal, 24)

            HStack(spacing: 0) {
                ForEach([
                    Color(.displayP3, red: 1, green: 0, blue: 0),
                    Color(.displayP3, red: 1, green: 1, blue: 0),
                    Color(.displayP3, red: 0, green: 1, blue: 0),
                    Color(.displayP3, red: 0, green: 1, blue: 1),
                    Color(.displayP3, red: 0, green: 0, blue: 1),
                    Color(.displayP3, red: 1, green: 0, blue: 1),
                ].indices, id: \.self) { idx in
                    let colors: [Color] = [
                        Color(.displayP3, red: 1, green: 0, blue: 0),
                        Color(.displayP3, red: 1, green: 1, blue: 0),
                        Color(.displayP3, red: 0, green: 1, blue: 0),
                        Color(.displayP3, red: 0, green: 1, blue: 1),
                        Color(.displayP3, red: 0, green: 0, blue: 1),
                        Color(.displayP3, red: 1, green: 0, blue: 1),
                    ]
                    Rectangle().fill(colors[idx])
                }
            }
            .frame(height: 80)
            .cornerRadius(8)
            .padding(.horizontal, 24)
            Spacer()
        }
        .background(Color(white: 0.12))
    }

    private func gamutCard(title: String, srgb: Color, p3: Color) -> some View {
        VStack(spacing: 8) {
            Text(title).foregroundColor(.white).font(.subheadline.bold())
            ZStack {
                p3
                HStack(spacing: 0) {
                    srgb
                        .overlay(Text("sRGB").font(.caption.bold()).padding(6).background(.black.opacity(0.5)).foregroundColor(.white), alignment: .bottom)
                    p3
                        .overlay(Text("Display P3").font(.caption.bold()).padding(6).background(.black.opacity(0.5)).foregroundColor(.white), alignment: .bottom)
                }
            }
            .frame(height: 220)
            .cornerRadius(10)
        }
    }
}

private struct ContrastPatternView: View {
    var body: some View {
        VStack(spacing: 16) {
            Spacer().frame(height: 52)
            Text("ANSI 对比度棋盘格 & 中性灰白平衡（调节色温 / 对比度 / Gamma 时观察灰阶是否偏色）")
                .foregroundColor(.white).font(.headline)

            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(0..<4, id: \.self) { row in
                    GridRow {
                        ForEach(0..<4, id: \.self) { col in
                            Rectangle()
                                .fill((row + col) % 2 == 0 ? Color.white : Color.black)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 360)
            .border(Color.gray, width: 1)
            .padding(.horizontal, 24)

            HStack(spacing: 12) {
                ForEach([0.18, 0.35, 0.50, 0.65, 0.82], id: \.self) { g in
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(white: g))
                        .frame(height: 70)
                        .overlay(Text("中性灰 \(Int(g * 100))%").font(.caption).foregroundColor(g > 0.5 ? .black : .white))
                }
            }
            .padding(.horizontal, 24)
            Spacer()
        }
        .background(Color(white: 0.15))
    }
}

private struct GeometryPatternView: View {
    var body: some View {
        GeometryReader { geo in
            let screen = NSScreen.main
            let scale = screen?.backingScaleFactor ?? 1.0
            Canvas { ctx, size in
                let step: CGFloat = 64
                var x: CGFloat = 0
                while x <= size.width {
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(p, with: .color(.white.opacity(0.22)), lineWidth: 1)
                    x += step
                }
                var y: CGFloat = 0
                while y <= size.height {
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(p, with: .color(.white.opacity(0.22)), lineWidth: 1)
                    y += step
                }

                // Outer 2px border
                ctx.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)), with: .color(.green), lineWidth: 2)
                // Center crosshair
                var cx = Path()
                cx.move(to: CGPoint(x: size.width / 2, y: 0))
                cx.addLine(to: CGPoint(x: size.width / 2, y: size.height))
                cx.move(to: CGPoint(x: 0, y: size.height / 2))
                cx.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                ctx.stroke(cx, with: .color(.red.opacity(0.7)), lineWidth: 1)

                // Aspect ratio circle
                let r = min(size.width, size.height) * 0.35
                let circle = CGRect(x: size.width / 2 - r, y: size.height / 2 - r, width: r * 2, height: r * 2)
                ctx.stroke(Path(ellipseIn: circle), with: .color(.cyan), lineWidth: 2)
            }
            .background(Color.black)
            .overlay(
                VStack(spacing: 4) {
                    Text("窗口: \(Int(geo.size.width)) × \(Int(geo.size.height)) pt")
                    if let s = screen {
                        Text("屏幕: \(Int(s.frame.width)) × \(Int(s.frame.height)) pt  |  渲染像素: \(Int(s.frame.width * scale)) × \(Int(s.frame.height * scale)) px  |  Scale \(String(format: "%.1fx", scale))")
                    }
                }
                .font(.system(.callout, design: .monospaced))
                .padding(12)
                .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                .foregroundColor(.white)
            )
        }
    }
}
