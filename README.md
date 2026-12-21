# 外设控制台（Mac Mouse & Keyboard Center）

<p align="center">
  <strong>简体中文</strong> · <a href="README_EN.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/WhiteCatNa/mac-mouse-center/actions/workflows/ci.yml">
    <img src="https://github.com/WhiteCatNa/mac-mouse-center/actions/workflows/ci.yml/badge.svg" alt="CI" />
  </a>
  <a href="https://github.com/WhiteCatNa/mac-mouse-center/releases/latest">
    <img src="https://img.shields.io/github/v/release/WhiteCatNa/mac-mouse-center?label=Release" alt="Latest Release" />
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" />
  </a>
  <img src="https://img.shields.io/badge/macOS-13.0%2B%20Universal-black" alt="macOS 13+" />
  <a href="CONTRIBUTING.md">
    <img src="https://img.shields.io/badge/PRs-welcome-brightgreen.svg" alt="PRs Welcome" />
  </a>
</p>

一款 **零第三方依赖、纯原生 Swift（macOS 13+ Universal Binary）** 的全品牌鼠标与外接键盘菜单栏控制台 + 命令行工具。
无需安装臃肿的跨平台厂商驱动，一个 3 MB 级原生应用搞定 **实时电量监控、板载 DPI/回报率/灯效/按键写入、独立滚轮反转与 120Hz 平滑滚动、按 App 排除清单、休眠唤醒自愈、外接键盘内核级独立改键**。

---

## 实机界面预览

<p align="center">
  <img src="docs/screenshots/mouse-hardware.png" width="46%" alt="鼠标板载硬件参数（回报率 / 5 档 DPI / 指示灯色 / 休眠 / PAW3395）" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/keyboard-mapping.png" width="46%" alt="多外设管理与外接键盘独立键位映射（BLE 5.2 实时电量 / Windows 布局 / Caps Lock / 按键重复）" />
</p>

---

## v4.0 核心亮点

### 1. 全品牌鼠标增强（USB 有线 / 2.4G / 蓝牙 & BLE）
- **独立鼠标滚轮反转（不碰触控板）**：仅反转物理外接鼠标滚轮，MacBook 触控板保持自然滚动。
- **120Hz 平滑滚动（Mos 风格）+ 步进倍率**：将机械分段滚轮转换为丝滑连续缓动。
- **侧键 / 中键全局映射**：支持 `⌘[` / `⌘]`（访达与浏览器前进后退）、调度中心、左右切桌面、复制、粘贴、截屏、显示桌面。
- **按 App 排除清单**：切到 Blender、AutoCAD、Parallels Desktop、远程桌面、Steam 等专业/游戏软件时，滚轮与侧键增强自动直通不劫持（支持正在运行的应用一键选择）。
- **休眠唤醒自动自愈**：监听 macOS 休眠与亮屏事件，自动恢复 `CGEventTap`、重新应用外接键盘 `hidutil` 键位并刷新外设状态。
- **多鼠标独立手感记忆 + 电量走势曲线 + 低电/充满通知**。

### 2. 全品牌外接键盘支持（免辅助功能权限）
- **键盘与鼠标「手感与映射」完全独立**：选中键盘时专属呈现键盘映射与打字参数，绝不混入鼠标滚轮或指针设置。
- **内核级独立改键（`hidutil`）**：按键盘 `VID:PID` 独立生效，**完全不影响 MacBook 内置键盘**，支持 Windows 布局（`Alt ↔ Win/⌘`）、`Caps Lock → Control ⌃ / Escape ⎋ / 禁用`。
- **打字响应与功能键**：突破系统上限的 `KeyRepeat = 1` 极速重复、重复前延迟、长按连续输入（关闭重音弹窗）、`F1–F12` 标准功能键。
- **复合 2.4G 键鼠接收器双面板**：对同时暴露键盘与鼠标接口的 2.4G 接收器（如易兆 `3151:3020`、罗技 Unifying/Bolt），支持在卡片顶部一键切换「键盘面板 / 鼠标面板」。

### 3. 菜单栏快捷控制 + 后台省电 + 中英双语
- **菜单栏右键快捷菜单**：左键开关主窗口，**右键（或 Option+左键）**直接弹出快捷菜单——查看全外设电量、切换板载 DPI 档位、切换回报率、一键开关滚轮反转/平滑滚动/键盘 Windows 布局。
- **后台自适应省电轮询**：关闭主窗口后自动降频至 `30s+`，系统休眠时自动暂停轮询，大幅降低蓝牙与 USB 唤醒开销。
- **中英双语实时切换**：内置 `跟随系统 / 简体中文 / English` 零重启实时切换。

---

## 品牌硬件协议兼容矩阵

| 兼容级别 | 涵盖品牌与型号 | 支持能力 |
|---|---|---|
| **板载参数读写 + 电量** | **小米 Mouse X1 / X2**（含指示灯色与按键映射）、**狼蛛 AULA SC580**（有线/2.4G）、**小米电竞鼠标 2**、**罗技 HID++ 2.0**、**雷蛇 OpenRazer** | 实时电量/充电 + 写入板载 DPI、回报率、休眠、LOD / Motion Sync 等 |
| **无线实时电量 / 充电** | **华硕 ASUS ROG / TUF**（鼠标 + 键盘）、**海盗船 Corsair Bragi**、**HyperX NGENUITY**、**赛睿 SteelSeries**、**CompX 全家桶**（VGN / VXE / ATK / 迈从 / Pulsar / Hitscan / Lamzu / G-Wolves 8K）、**WLmouse / G-Wolves 64B**、**小米无线鼠标 4 Pro**、**Apple Magic 系列**及**所有 BLE 蓝牙鼠标/键盘**（含易兆 `5.2 Qwerty`、狼蛛 SC580 蓝牙等） | 实时电量百分比、充电状态、走势曲线与低电通知 |
| **全品牌通用增强** | **任意 USB / 2.4G / 蓝牙鼠标与键盘**（内置 60+ 厂商识别） | 滚轮独立反转、120Hz 平滑滚动、侧键映射、按 App 排除、独立手感记忆、键盘内核改键 |
| **声明式 JSON v2 插件** | 任意具备厂商 HID 通道的新设备 | 在 `~/.config/mac-mouse-center/protocols.json` 零编译配置校验和（`sum16_le` / `sum8` / `xor8` / `compx_0x55` / `aula_neg_sum8`）与电量编码（`u8` / `u8_mask` / `u16_le_tenths` / `mv_u16_le`） |

---

## 安装方式

### 方式 1：直接下载安装包（推荐）
前往 [GitHub Releases](https://github.com/WhiteCatNa/mac-mouse-center/releases/latest) 下载 `MacMouseCenter-4.0.0-macos-universal.dmg`（同时支持 Apple Silicon M1–M4 与 Intel Mac，macOS 13.0+），拖入 **应用程序（Applications）** 即可。

> 首次打开若因自签名被系统拦截，请右键 App →「打开」，或在终端运行：
> ```bash
> xattr -cr /Applications/MacMouseCenter.app
> ```

### 方式 2：Homebrew Cask
本仓库自带标准 Cask 定义 [Casks/mac-mouse-center.rb](Casks/mac-mouse-center.rb)：
```bash
brew install --cask https://raw.githubusercontent.com/WhiteCatNa/mac-mouse-center/main/Casks/mac-mouse-center.rb
```

### 方式 3：从源码构建（零依赖 / SwiftPM）
```bash
git clone https://github.com/WhiteCatNa/mac-mouse-center.git
cd mac-mouse-center

# 方式 A：标准 SwiftPM 构建与测试
swift test

# 方式 B：一键打包本机 App + CLI + 170 项 Core/System Mock 测试
./build.sh

# 方式 C：构建 arm64 + x86_64 Universal Binary DMG & ZIP
./scripts/package.sh
```

> **从 v3.x 平滑升级说明**：v4.0 启动时会自动将旧目录 `~/.config/xiaomi-mouse/` 下的偏好设置、电量走势与自定义协议无缝迁移至 `~/.config/mac-mouse-center/`，并保留 `xiaomi-mouse` 命令行软链别名。

---

## 命令行工具（`mac-mouse-center`）

```bash
# 查看所有鼠标/键盘的详细硬件、电量与 HID 描述符
mac-mouse-center -v

# 仅扫描键盘 / 仅扫描鼠标 / 输出 JSON
mac-mouse-center scan --keyboards-only
mac-mouse-center scan --mice-only --json

# 列出已注册的所有品牌驱动插件
mac-mouse-center drivers

# 校验自定义 JSON v2 协议插件规则
mac-mouse-center validate-protocols ~/.config/mac-mouse-center/protocols.json

# 读取或修改鼠标板载参数（写入后自动回读校验）
mac-mouse-center settings
mac-mouse-center set-rate 1000
mac-mouse-center set-dpi 1600 --stage 2

# 外接键盘内核级键位映射与打字参数
mac-mouse-center set-keyboard --swap-alt-cmd on --caps escape --repeat 2
```

---

## 模块化架构与插件式驱动贡献

v4.0 将底层彻底拆分为清晰的插件化架构，欢迎所有开发者提交新品牌驱动 PR（详见 [CONTRIBUTING.md](CONTRIBUTING.md)）：

```text
Sources/
├── MacMouseCore/                # 纯 Swift 协议编解码、模型、i18n、JSON v2 插件引擎
│   └── Protocols/               # 按品牌拆分的协议包（Xiaomi / AULA / Logitech+Razer / GamingWireless）
├── MacMouseSystem/              # IOKit HID 传输抽象、CGEventTap 引擎、驱动插件注册表
│   ├── HidTransport.swift       # HidDeviceTransport 协议 + IOKitHidTransport + MockHidTransport
│   ├── DriverRegistry.swift     # PeripheralDriver 契约 + DriverRegistry 插件注册表
│   └── Drivers/                 # 按品牌拆分的驱动插件（支持无硬件 Mock 集成测试）
├── MacMouseCenter/              # 原生 SwiftUI + AppKit 菜单栏应用
│   └── Settings/                # 硬件参数 / 系统手感 / 兼容矩阵视图
└── mac-mouse-center/            # 全功能 CLI 工具
```

新增一款无线鼠标或键盘支持只需 **3 步**：
1. 在 `Sources/MacMouseSystem/Drivers/` 实现 `PeripheralDriver`（或先用 `~/.config/mac-mouse-center/protocols.json` 验证）。
2. 在 `DriverRegistry.builtInDrivers()` 注册 1 行。
3. 在 `Tests/` 使用 `MockHidTransport` 补充集成测试，提交 PR 即可触发 GitHub Actions 自动编译与测试验证！

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
