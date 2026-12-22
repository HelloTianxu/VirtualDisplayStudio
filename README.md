# VirtualDisplay Studio

> Lightweight, free, native open-source virtual display & image quality tuning studio for headless macOS (Mac Studio / Mac mini / VR & remote streaming).
>
> 面向无头 Mac（Mac Studio / Mac mini）与远程/VR 串流场景的轻量、免费、原生开源虚拟显示器与画质调试工具。

[![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-blue.svg)](#系统要求)
[![Swift](https://img.shields.io/badge/Swift-5.10%2B-orange.svg)](#从源码构建与安装)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

## 为什么做这个工具？

无头 Mac（未接物理显示器或 HDMI 欺骗器时）会被 macOS WindowServer 锁定在一个仅支持单一模式的 `1920×1080 @ 60Hz` 非 HiDPI 占位屏（`unkn/virt`），无法在「系统设置 → 显示器」中开启 4K 或 Retina HiDPI，严重影响远程桌面（Screen Sharing / Sunshine / Moonlight）和 VR 串流（如 PICO Connect）的清晰度。

**VirtualDisplay Studio** 直接使用 macOS 原生 `CGVirtualDisplay`、SkyLight 与 ColorSync 接口，零第三方依赖，提供一个轻量菜单栏常驻应用 + 完整调试控制台 + `vdctl` 命令行工具，彻底解锁 4K / 5K / 8K HiDPI 与全链路画质调校。

## 核心能力

- **突破无头 1080p 限制**：自动接管系统主屏，支持一键切换 6 套预设：
  - `4k-hidpi`：物理画布 `3840×2160`，默认 `1920×1080 2x HiDPI`（4K 渲染），兼容秒切 `3840×2160` 原生
  - `4k-native`：物理画布 `3840×2160`，默认 `3840×2160 1x` 超大桌面空间
  - `5k-hidpi`：物理画布 `5120×2880`，默认 `2560×1440 2x Retina`
  - `4k-8k-hidpi`：物理画布 `7680×4320`，解锁 `3840×2160` / `3008×1692` / `2560×1440` 全档 2x HiDPI 超采样
  - `ultrawide-vr`：`3840×1600`（21:9 VR 宽屏影院）
  - `2k-hidpi`：`2560×1440` 低带宽远程串流模式
- **完整分辨率与拓扑调试**：
  - 自定义物理画布上限、物理尺寸（英寸/毫米/PPI）、自定义多分辨率与刷新率模式表、多虚拟屏管理
  - 实时枚举并点击秒切全部 CoreGraphics + CGS 隐藏模式（支持按 HiDPI / 1x 筛选）
  - 原子级主屏切换（origin 归一化）、0°/90°/180°/270° 旋转、可选隐藏系统 1080p 无头占位屏（退出时自动安全还原）
- **专业色彩与合成管线调校**：
  - 硬件描述器级 CIE 1931 xy 三原色与 D65 白点（`Display P3` / `sRGB` / `Rec.2020` / `Adobe RGB` / 自定义坐标）
  - ColorSync ICC 配置文件安全过滤与一键切换（仅放行 RGB `mntr`/`spac` 文件，杜绝非显示配置引发 WindowServer 崩溃）
  - 实验性 `TransferFunction`（标准 SDR vs PQ 16-bit 合成管线 + 可选 PQ→SDR EOTF 补偿 LUT + `isReference` 参考模式）
  - **零闪烁实时 LUT 调色**：亮度/增益、对比度、Gamma、色温（Tanner Helland 2000K–12000K）、RGB 独立通道微调、A/B 一键暂停对比、线性一键重置
- **底层诊断 + 内置画质测试图**：
  - 实时读取 SkyLight 位深（bpc/bpp）、HDR/EDR Headroom、CoreDisplay 原始字典与引擎事件日志
  - 内置 5 套专业测试图：HiDPI 锐度与微字、256 灰阶与暗亮部色带、Display P3 vs sRGB 广色域对比、ANSI 对比度棋盘格、几何边缘像素对齐网格
- **自动化友好**：内置本地 Unix Domain Socket JSON-RPC 服务与 `vdctl` CLI，一键开关 `LaunchAgent` 登录自启。

## 系统要求

- macOS 14.0+（已在 Apple Silicon M3 Ultra / macOS 27.2 实机验证）
- Xcode 或 Command Line Tools（Swift 5.10+）

## 从源码构建与安装

```bash
git clone https://github.com/HelloTianxu/VirtualDisplayStudio.git
cd VirtualDisplayStudio
chmod +x scripts/build_app.sh
./scripts/build_app.sh
```

构建脚本会自动编译 Release 二进制、打包并 Ad-hoc 签名 `VirtualDisplayStudio.app`，安装至 `/Applications/VirtualDisplayStudio.app`，并将 `vdctl` 链接至 Homebrew / `/usr/local/bin` PATH。

启动应用并打开调试控制台：

```bash
open /Applications/VirtualDisplayStudio.app --args --open-ui
```

仅编译打包、不安装到 `/Applications`：

```bash
SKIP_INSTALL=1 ./scripts/build_app.sh
```

## `vdctl` 命令行工具

```bash
vdctl status                             # 查看所有在线显示器状态（支持 --json）
vdctl diag                               # 输出完整底层图形管线诊断报告（离线也可用）
vdctl modes                              # 列出全部可用分辨率与 HiDPI 模式
vdctl preset 4k-hidpi                    # 一键切到 4K HiDPI（默认 1920×1080 HiDPI / 3840×2160px）
vdctl preset 4k-native                   # 一键切到 4K 原生大桌面（3840×2160 1x）
vdctl preset 5k-hidpi                    # 一键切到 5K Retina（2560×1440 HiDPI / 5120×2880px）
vdctl set-mode 3840 2160 --1x            # 切换到 4K 原生 1x
vdctl set-mode 1920 1080 --hidpi         # 切换到 1080p HiDPI (4K 物理渲染)
vdctl set-main                           # 将虚拟屏设为系统主显示器
vdctl rotate 90                          # 旋转屏幕 (0 / 90 / 180 / 270)
vdctl gamut display_p3                   # 切换广色域为 Display P3 (display_p3 / srgb / rec2020 / adobe_rgb)
vdctl gamma --contrast 8 --temp 10       # 实时微调对比度与暖色温 LUT
vdctl gamma --paused true                # A/B 暂停 LUT 对比原画
vdctl gamma --reset                      # 重置 LUT 为线性
vdctl test-pattern                       # 打开内置画质测试图窗口
vdctl open-ui                            # 打开完整图形调试控制台
```

## 项目结构

```text
Sources/
├── CPrivateAPI/           # CGVirtualDisplay & CoreDisplay 私有接口头文件与桥接
├── VirtualDisplayCore/    # 核心引擎、SkyLight 动态桥接、分辨率/ICC/LUT/诊断/IPC 服务
├── VirtualDisplayStudio/  # 原生 macOS 菜单栏 App、SwiftUI 调试控制台、内置测试图
└── vdctl/                 # 轻量命令行控制端
scripts/
└── build_app.sh           # 一键构建、签名与安装脚本
```

## 致谢（Acknowledgments）

本项目的设计与部分底层实现借鉴了以下优秀的开源项目：
- [didriksg/Crisp](https://github.com/didriksg/Crisp)（MIT）：ColorSync 安全配置过滤、Gamma/色温数学公式、CGS 隐藏模式处理及屏幕拓扑原点归一化思路
- [sammcj/force-hidpi](https://github.com/sammcj/force-hidpi)（MIT）：SkyLight 诊断动态解析、CIE 1931 三原色配置及 PQ 16-bit 合成管线 / EOTF 补偿表思路
- Chromium `virtual_display_util_mac`（BSD-3-Clause）：`CGVirtualDisplay` 描述器属性规范

## 注意事项

- 本工具使用 macOS 未公开的 CoreGraphics / SkyLight 私有接口（`CGVirtualDisplay`、`CGS*`、`SLS*`），无法上架 Mac App Store，且未来 macOS 大版本更新可能调整私有接口签名（本项目所有 SkyLight 符号均采用动态 `dlsym` 解析以保证优雅降级）。
- 软件虚拟屏属于用户态进程，在**用户登录进入桌面后**生效；如需重启后无人值守自动挂载，请开启系统自动登录并在应用菜单中启用「登录时自动启动」。

## License

[MIT License](LICENSE)
