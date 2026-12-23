import Foundation
import VirtualDisplayCore

func printUsage() {
    let usage = """
    vdctl — VirtualDisplay Studio 命令行控制与调试工具

    用法:
      vdctl status                              查看当前在线显示器与核心指标（JSON 或摘要）
      vdctl diag                                输出完整底层图形管线诊断报告（即使 App 未启动也可运行）
      vdctl modes [--display <id>]              列出目标显示器全部可用分辨率模式（含 HiDPI / CGS）
      vdctl preset <name>                       应用画质预设:
                                                  8k-hidpi | 8k-ultra-hidpi | 8k-native | 5k-hidpi | 4k-hidpi | ultrawide-vr
      vdctl set-mode <width> <height> [--hidpi|--1x] [--hz <rate>] [--display <id>]
                                                按逻辑分辨率与缩放切换模式（例如 vdctl set-mode 7680 4320 --hidpi）
      vdctl set-mode-id <ioModeID> [--display <id>]
                                                按精确 ioModeID 切换模式
      vdctl connect | disconnect                连接或断开当前虚拟显示器
      vdctl set-main [--display <id>]           将目标显示器设为系统主屏
      vdctl rotate <0|90|180|270> [--display <id>]
                                                旋转屏幕方向
      vdctl gamut <display_p3|srgb|rec2020|adobe_rgb>
                                                切换虚拟显示器硬件色域三原色与 ICC
      vdctl gamma [--gain N] [--contrast N] [--gamma N] [--temp N] [--paused true|false] [--reset]
                                                实时调校 Gamma/对比度/亮度/色温 LUT
      vdctl hide-fallback | show-fallback       隐藏或恢复 macOS 默认 1080p 无头占位屏
      vdctl open-ui                             打开 VirtualDisplay Studio 图形调试控制台
      vdctl test-pattern                        打开画质与清晰度测试图窗口
    """
    print(usage)
}

func sendToDaemon(_ req: ControlRequest) -> ControlResponse? {
    ControlSocketClient.send(req)
}

func parseFlags(_ args: [String]) -> ([String], [String: String]) {
    var positionals: [String] = []
    var flags: [String: String] = [:]
    var i = 0
    while i < args.count {
        let a = args[i]
        if a == "--hidpi" {
            flags["hidpi"] = "true"
            i += 1
        } else if a == "--1x" {
            flags["hidpi"] = "false"
            i += 1
        } else if a == "--reset" {
            flags["reset"] = "true"
            i += 1
        } else if a == "--json" {
            flags["json"] = "true"
            i += 1
        } else if a.hasPrefix("--") {
            let key = String(a.dropFirst(2))
            if i + 1 < args.count && !args[i + 1].hasPrefix("--") {
                flags[key] = args[i + 1]
                i += 2
            } else {
                flags[key] = "true"
                i += 1
            }
        } else {
            positionals.append(a)
            i += 1
        }
    }
    return (positionals, flags)
}

let rawArgs = Array(CommandLine.arguments.dropFirst())
guard let cmd = rawArgs.first else {
    printUsage()
    exit(0)
}

if cmd == "-h" || cmd == "--help" || cmd == "help" {
    printUsage()
    exit(0)
}

let (pos, flags) = parseFlags(Array(rawArgs.dropFirst()))

// Standalone fallback for `diag` even if the GUI app isn't running
if cmd == "diag" {
    if let resp = sendToDaemon(ControlRequest(command: "diag")), resp.ok {
        print(resp.message)
        exit(0)
    } else {
        // Direct local diagnostic without daemon
        let semaphore = DispatchSemaphore(value: 0)
        Task { @MainActor in
            print(DisplayDiagnostics.shared.formatTextReport())
            semaphore.signal()
        }
        semaphore.wait()
        exit(0)
    }
}

var reqArgs: [String: String] = [:]
if let did = flags["display"] { reqArgs["display_id"] = did }

let request: ControlRequest
switch cmd {
case "status":
    request = ControlRequest(command: "status", args: reqArgs)
case "modes":
    request = ControlRequest(command: "modes", args: reqArgs)
case "preset":
    guard let name = pos.first else {
        fputs("错误: 请指定预设名，例如 vdctl preset 4k-hidpi\n", stderr)
        exit(1)
    }
    reqArgs["name"] = name
    request = ControlRequest(command: "preset", args: reqArgs)
case "set-mode":
    guard pos.count >= 2 else {
        fputs("错误: 用法 vdctl set-mode <width> <height> [--hidpi|--1x] [--hz 60]\n", stderr)
        exit(1)
    }
    reqArgs["width"] = pos[0]
    reqArgs["height"] = pos[1]
    if let h = flags["hidpi"] { reqArgs["hidpi"] = h }
    if let hz = flags["hz"] { reqArgs["hz"] = hz }
    request = ControlRequest(command: "set-mode", args: reqArgs)
case "set-mode-id":
    guard let mid = pos.first else {
        fputs("错误: 用法 vdctl set-mode-id <ioModeID>\n", stderr)
        exit(1)
    }
    reqArgs["mode_id"] = mid
    request = ControlRequest(command: "set-mode", args: reqArgs)
case "connect", "disconnect", "set-main", "hide-fallback", "show-fallback", "open-ui", "test-pattern":
    request = ControlRequest(command: cmd, args: reqArgs)
case "rotate":
    guard let deg = pos.first else {
        fputs("错误: 用法 vdctl rotate <0|90|180|270>\n", stderr)
        exit(1)
    }
    reqArgs["degrees"] = deg
    request = ControlRequest(command: "rotate", args: reqArgs)
case "gamut":
    guard let g = pos.first else {
        fputs("错误: 用法 vdctl gamut <display_p3|srgb|rec2020|adobe_rgb>\n", stderr)
        exit(1)
    }
    reqArgs["preset"] = g
    request = ControlRequest(command: "gamut", args: reqArgs)
case "gamma":
    for k in ["gain", "contrast", "gamma", "temp", "paused", "reset"] {
        if let v = flags[k] { reqArgs[k] = v }
    }
    request = ControlRequest(command: "gamma", args: reqArgs)
default:
    fputs("未知命令: \(cmd)\n", stderr)
    printUsage()
    exit(1)
}

guard let resp = sendToDaemon(request) else {
    fputs("错误: 无法连接到 VirtualDisplay Studio（请确认 VirtualDisplayStudio.app 正在运行）。\n", stderr)
    fputs("提示: 可运行 `open /Applications/VirtualDisplayStudio.app` 启动，或先用 `vdctl diag` 做离线诊断。\n", stderr)
    exit(2)
}

if !resp.ok {
    fputs("失败: \(resp.message)\n", stderr)
    exit(1)
}

if cmd == "status" && flags["json"] != "true", let json = resp.dataJSON, let data = json.data(using: .utf8),
   let displays = try? JSONDecoder().decode([LiveDisplayDiagnostics].self, from: data) {
    for d in displays {
        let role = d.isMain ? "★ 主屏" : "  副屏"
        let dpi = d.scaleFactor > 1.1 ? String(format: "HiDPI %.0fx", d.scaleFactor) : "1x"
        let kind = d.isManagedVirtual ? "Studio虚拟屏" : (d.isSystemHeadlessFallback ? "系统无头占位" : "显示器")
        print("\(role) #\(d.displayID) [\(kind)] \(d.name)")
        print("       逻辑: \(d.logicalWidth)×\(d.logicalHeight) (\(dpi)) | 渲染像素: \(d.pixelWidth)×\(d.pixelHeight) @ \(String(format: "%.2fHz", d.refreshRate))")
        print("       色深: \(d.bitsPerSample)bpc/\(d.bitsPerPixel)bpp | ColorSync: \(d.colorSpaceName) | 可用模式: \(d.availableModeCount)")
    }
} else if cmd == "modes" && flags["json"] != "true", let json = resp.dataJSON, let data = json.data(using: .utf8),
          let modes = try? JSONDecoder().decode([DisplayModeSnapshot].self, from: data) {
    print(resp.message)
    for m in modes {
        let mark = m.isCurrent ? "*" : " "
        print(" \(mark) [\(String(format: "%3d", m.ioModeID))] \(m.label) [\(m.source)]")
    }
} else {
    print(resp.message)
    if let json = resp.dataJSON {
        print(json)
    }
}
