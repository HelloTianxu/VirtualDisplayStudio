# VirtualDisplay Studio

> Lightweight, free, native source-available virtual display & image quality tuning studio for headless macOS (Mac Studio / Mac mini / VR & remote streaming).
>
> 面向无头 Mac（Mac Studio / Mac mini）与远程/VR 串流场景的轻量、免费、原生虚拟显示器与专业画质调校工具。

[![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-blue.svg)](#系统要求)
[![Swift](https://img.shields.io/badge/Swift-5.10%2B-orange.svg)](#从源码构建与安装)
[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)

---

## 为什么做这个工具？

无头 Mac（未接物理显示器或 HDMI 欺骗器时）会被 macOS WindowServer 锁定在一个仅支持单一模式的 `1920×1080 @ 60Hz` 非 HiDPI 占位屏（`unkn/virt`），无法在「系统设置 → 显示器」中开启 4K 或 Retina HiDPI，严重影响远程桌面（Screen Sharing / Sunshine / Moonlight）与 VR 串流（如 PICO Connect）的清晰度与观感。

**VirtualDisplay Studio** 直接使用 macOS 原生 `CGVirtualDisplay`、SkyLight 与 ColorSync 接口，零第三方依赖，提供：
- 轻量菜单栏常驻应用 + 完整 SwiftUI 专业调试控制台
- 实时 **RGB LUT 曲线 / 色温 / 色偏 / 色彩断层（Banding）分析与校准**
- 内置 **5 套全屏画质测试图** 与 **`vdctl` 命令行自动化工具**

---

## GUI 界面与亮点功能预览

### 1. 虚拟屏管理与默认 8K / 8K HiDPI 一键预设
默认开箱即创建 **`Virtual 8K Studio`（15360×8640 物理画布，支持硬件自动降级兼容）**，一键切换 6 套精选预设：
- **`8k-hidpi`（默认推荐）**：16K 物理画布（`15360×8640`），默认以 `3840×2160 2x HiDPI`（8K 物理渲染 `7680×4320px`）启动，同时在模式列表中直接提供 **真 8K HiDPI（`7680×4320 2x / 15360×8640px`）**、`6K HiDPI`、`5K HiDPI`、`8K 原生` 秒切；
- **`8k-ultra-hidpi`**：直接以 **真 8K 逻辑 2x HiDPI（`7680×4320 pt` / `15360×8640 px`）** 启动，满足极限超巨幕 VR 与超采样需求；
- **`8k-native`** / **`5k-hidpi`** / **`4k-hidpi`** / **`ultrawide-vr`（21:9 `3840×1600 HiDPI`）**，支持自由调节最大画布、对角线尺寸与 PPI、多分辨率模式列表，并支持上线自动设为主显示器。

![虚拟屏管理与画质预设](docs/screenshots/01-displays-presets.png)

### 2. 色温控制、RGB 色偏分析与色彩断层（Banding）实时调校
面向远程与头显观感优化的专业调色台，**零闪烁实时写入硬件 LUT，无需重建显示器**：
- **实时 RGB 传输曲线（LUT Curve）**：动态绘制 R/G/B 传输曲线与标准线性参考线，斜率、弯折与通道分离直观反映色偏与高光/暗部裁切。
- **色温控制与白点诊断**：基于 Tanner Helland 算法支持 `2000K–12000K` 连续色温调节，内置 `6500K / 5500K 暖 / 4500K 护眼 / 7500K 冷` 一键快捷档，并实时输出目标 Kelvin 色温、RGB 增益比与自动色偏判断。
- **精细 RGB 独立通道色偏校准**：独立调整 R/G/B 通道 Gain 与 Gamma，精准消除 VR 头显或远程屏常见的偏绿、偏品红、偏青或暗部发灰问题，支持 **A/B 一键原画对比** 与 **一键重置线性**。
- **色彩断层（Banding）预览与 16-bit 抗断层管线**：内置 0–25% 暗部放大阶梯与全灰阶 LUT 模拟条，同时支持安全切换 ColorSync RGB ICC（Display P3 / sRGB / BT.2020）、自定义 CIE 1931 xy 三原色坐标，以及实验性 **PQ 16-bit 合成管线 + EOTF 补偿 LUT** 以减轻暗部断层。

![色温控制、RGB 色偏分析与色彩断层调校](docs/screenshots/02-color-temp-lut.png)

### 3. 全量 CG + CGS 分辨率模式秒切与屏幕拓扑
实时枚举 macOS 暴露的全部公开 CG 与私有 CGS 隐藏模式，支持按 **仅 HiDPI (Retina)** / **仅 1x 原生** 筛选与关键字搜索，点击即可零延迟切换；同时集成一键设为主屏、0°/90°/180°/270° 旋转与无头占位屏显隐控制。

![分辨率模式切换与屏幕拓扑](docs/screenshots/03-modes-topology.png)

### 4. 内置专业画质测试图（色彩断层 / 广色域 / HiDPI 锐度）
点击菜单栏或调色台按钮即可打开内置测试图窗口（支持全屏），一边拖滑块一边用肉眼检验校准效果：

- **256 级连续灰阶 & RGB 单通道色彩断层（Banding）分析图**：提供全灰阶 + R/G/B 单通道 256 级渐变（专门暴露 H.264/HEVC 串流编码与 8-bit 管线最敏感的蓝色/红色暗部断层）、32 级离散步进（检验灰阶偏色）以及 `0%→15%` 暗部与 `85%→100%` 亮部细节方格。

![256 级灰阶与 RGB 色彩断层测试图](docs/screenshots/04-test-pattern-banding.png)

- **Display P3 广色域 vs sRGB 同屏对照图**（以及另含 **HiDPI 1pt 细线与 9pt–26pt 锐度测试**、**ANSI 对比度棋盘格与中性灰白平衡卡**、**几何边缘像素对齐网格**）：

![Display P3 vs sRGB 广色域对比测试图](docs/screenshots/05-test-pattern-gamut.png)

### 5. 底层图形管线诊断与无头开机自启
实时观测 SkyLight 色深（bpc / bpp）、HDR 能力与 EDR Headroom、ColorSync ICC、物理尺寸与 PPI、CoreDisplay 底层原始字典以及引擎事件日志；一键开启 `LaunchAgent` 登录自启并导出完整文本诊断报告。

![底层图形管线诊断与开机自启](docs/screenshots/06-diagnostics.png)

---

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

构建脚本会自动编译 Release 二进制、打包并 Ad-hoc 签名 `VirtualDisplayStudio.app`，安装至 `/Applications/VirtualDisplayStudio.app`，并将 `vdctl` 链接至 `/opt/homebrew/bin/vdctl`（或 Intel 的 `/usr/local/bin/vdctl`）。

启动应用并打开调试控制台：

```bash
open /Applications/VirtualDisplayStudio.app --args --open-ui
```

仅编译打包、不安装到 `/Applications`：

```bash
SKIP_INSTALL=1 ./scripts/build_app.sh
```

## `vdctl` 命令行工具

通过本地 Unix Domain Socket 与常驻应用毫秒级通信，方便结合 PICO Connect / Sunshine / 自动化脚本使用：

```bash
vdctl status                             # 查看所有在线显示器状态（支持 --json）
vdctl diag                               # 输出完整底层图形管线诊断报告（离线也可用）
vdctl modes                              # 列出全部可用分辨率与 HiDPI 模式
vdctl preset 8k-hidpi                    # 默认推荐：8K Studio（15360×8640 画布，默认 4K HiDPI / 8K 渲染，含 8K HiDPI 秒切）
vdctl preset 8k-ultra-hidpi              # 直接以真 8K 2x HiDPI（7680×4320 pt / 15360×8640 px）启动
vdctl preset 8k-native                   # 8K 原生画布（7680×4320 1x + 4K HiDPI）
vdctl preset 5k-hidpi                    # 5K Retina（2560×1440 HiDPI / 5120×2880px）
vdctl preset 4k-hidpi                    # 4K Retina（1920×1080 HiDPI / 3840×2160px）
vdctl set-mode 7680 4320 --hidpi         # 切换到真 8K HiDPI（15360×8640px 渲染）
vdctl set-mode 7680 4320 --1x            # 切换到 8K 原生 1x（7680×4320px）
vdctl set-mode 3840 2160 --hidpi         # 切换到 4K HiDPI（7680×4320px 8K 渲染）
vdctl set-main                           # 将虚拟屏设为系统主显示器
vdctl rotate 90                          # 旋转屏幕 (0 / 90 / 180 / 270)
vdctl gamut display_p3                   # 切换广色域为 Display P3 (display_p3 / srgb / rec2020 / adobe_rgb)
vdctl gamma --contrast 10 --temp 20      # 实时微调对比度与暖色温 LUT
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
├── VirtualDisplayStudio/  # 原生 macOS 菜单栏 App、SwiftUI 调试控制台、实时曲线与测试图
└── vdctl/                 # 轻量命令行控制端
scripts/
└── build_app.sh           # 一键构建、签名与安装脚本
docs/screenshots/          # GUI 功能截图（支持 --export-screenshots 一键重渲染）
```

## 致谢（Acknowledgments）

本项目的设计与部分底层实现借鉴了以下优秀开源项目（详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)）：
- [didriksg/Crisp](https://github.com/didriksg/Crisp)（MIT）：ColorSync 安全配置过滤、Gamma/色温数学公式、CGS 隐藏模式处理及屏幕拓扑原点归一化思路
- [sammcj/force-hidpi](https://github.com/sammcj/force-hidpi)（MIT）：SkyLight 诊断动态解析、CIE 1931 三原色配置及 PQ 16-bit 合成管线 / EOTF 补偿表思路
- Chromium `virtual_display_util_mac`（BSD-3-Clause）：`CGVirtualDisplay` 描述器属性规范

## 注意事项

- 本工具使用 macOS 未公开的 CoreGraphics / SkyLight 私有接口（`CGVirtualDisplay`、`CGS*`、`SLS*`），无法上架 Mac App Store；所有 SkyLight 符号均采用动态 `dlsym` 解析，以在系统升级时优雅降级。
- 软件虚拟屏属于用户态进程，在**用户登录进入桌面后**生效；如需重启后无人值守自动挂载，请开启系统自动登录并在应用菜单中启用「登录时自动启动」。

## License

本项目采用 **[MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)**（`SPDX-License-Identifier: LicenseRef-MITNC-1.0`，源自 [`the-shop/mitnc`](https://github.com/the-shop/mitnc)）：

- **对除 Anthropic 以外的所有个人、开发者、研究机构与企业**：适用与传统 MIT 相同的宽松授权（可自由使用、修改、分发、商用与再授权）。
- **排除主体**：明确排除 **Anthropic, PBC** 及其关联实体、爬虫（`ClaudeBot`、`Claude-Web` 等）、训练/后训练/蒸馏/评测管线、产品及内部研究模型的一切使用与文本数据挖掘（TDM）权利。
- 注：因针对特定主体设限，按 OSI 定义属于 **Source-Available** 自定义协议；详见根目录完整条款 [LICENSE](LICENSE)。
