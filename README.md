# Mac Mouse Center（外设控制台 — 全品牌鼠标与键盘）

[![Build & Test](https://github.com/WhiteCatNa/mac-mouse-center/actions/workflows/ci.yml/badge.svg)](https://github.com/WhiteCatNa/mac-mouse-center/actions/workflows/ci.yml)
[![macOS 13.0+](https://img.shields.io/badge/macOS-13.0%2B-007AFF?logo=apple&logoColor=white)](https://github.com/WhiteCatNa/mac-mouse-center)
[![Universal Binary](https://img.shields.io/badge/Arch-Apple%20Silicon%20%2B%20Intel-34C759)](https://github.com/WhiteCatNa/mac-mouse-center/releases)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-0%20(Pure%20Swift)-FF9500)](https://github.com/WhiteCatNa/mac-mouse-center)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](CONTRIBUTING.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-5856D6)](LICENSE)

> **Native macOS Universal Mouse & Keyboard Control Center (`v3.0`)** — Zero third-party dependencies, Apple System Settings aesthetic, supporting **ALL external USB / 2.4G / Bluetooth & BLE mice and keyboards** with native hardware protocols for 12+ major brands, per-keyboard Windows Alt↔Command & Caps Lock kernel remapping (`hidutil`), independent mouse-only wheel reversal, 120Hz smooth scrolling, global side-button remapping, per-mouse feel profiles, battery history curves, and a full CLI.

一款**零第三方依赖**的 macOS 原生全品牌**鼠标 + 键盘**外设控制中心与命令行工具（Swift / SwiftUI / IOKit / CoreGraphics），采用苹果原生系统设置 + 控制中心设计语言，无需安装各品牌臃肿驱动，即可一站式管理 macOS 上的**任意外接鼠标与键盘**。

---

## 核心特性

### 1. 全品牌外接键盘 100% 通用支持（`v3.0` 新增，零辅助功能权限）
- **按设备独立的 Windows 键盘布局（互换 `Alt ↔ Command`）**：基于 macOS 原生内核级 `hidutil UserKeyMapping` 按键盘 `VID:PID` 精确生效，**只改外接键盘，完全不影响 MacBook 内置键盘**，开机与蓝牙重连自动恢复。
- **Caps Lock 键自由重映射**：一键切换为 `Control (⌃)` / `Escape (⎋)` / `禁用防误触` / `默认大小写锁定`。
- **突破系统上限的打字响应速度**：支持 `KeyRepeat = 1`（极速连击）、`InitialKeyRepeat = 10`（极短延迟）、关闭长按字母重音弹窗（长按连续输入）与 `F1–F12` 标准功能键开关。
- **多品牌无线键盘电量**：支持 Apple Magic Keyboard、蓝牙 / BLE GATT 键盘、罗技 HID++ 2.0（MX Keys / G915）、雷蛇（BlackWidow / DeathStalker）、华硕 ROG（Strix Scope `0x12 0x01`）、海盗船 Bragi（K57 / K65 PLUS），内置 60+ 键鼠厂商识别（Keychron / NuPhy / Wooting / HHKB / Akko / RK / 狼蛛 / 联想 / 洛斐 / QMK 等）。

### 2. 全品牌鼠标 100% 通用增强（任意 USB / 2.4G / 蓝牙鼠标）
- **仅反转外接鼠标滚轮（触控板不受影响）**：精确识别离散物理滚轮事件，让 Mac 触控板保持自然滚动，外接鼠标保持传统方向。
- **120Hz 平滑滚动（Mos 风格）**：将分段式滚轮平滑转换为 120Hz 指数缓动连续滚动，支持 `0.5x–4.0x` 步进倍率调节。
- **侧键（Button 4/5）与中键（Button 3）全局映射**：支持映射为 `后退 ⌘[`（适配访达/浏览器）、`前进 ⌘]`、`调度中心`、`左/右切桌面`、`复制 ⌘C`、`粘贴 ⌘V`、`区域截屏 ⇧⌘4`、`显示桌面`。
- **多鼠标独立手感记忆**：按鼠标型号（含 BLE 独立 MAC 地址）自动保存与切换指针速度、**关闭 macOS 指针加速（原始 1:1 线性手感）**、滚轮速度、双击间隔、左右主按键。
- **电量走势曲线、续航估算与原生系统通知**：本地记录电量变化曲线（Apple 电池设置风格折线图），结合实测耗电率或回报率基线估算续航，支持自定义阈值（`15% / 20% / 25% / 30%`）低电提醒与充满拔线通知，菜单栏常驻实时电量（低电变红、充电绿色闪电）。

### 3. 多品牌原生硬件协议支持（12+ 协议家族，免官方驱动）

| 品牌 / 生态 | 覆盖型号 / VID | 连接方式 | 原生支持能力 |
|---|---|---|---|
| **小米 (Xiaomi)** | **XiaoMi Mouse X1 / X2** (`2717:50A5–50A8`, `3282:0006`) | 2.4G / USB-C | 电量/充电/固件 + **全参数板载读写**（回报率 125–8000 Hz、5 档 DPI 50–26000、**DPI 档位 LED 指示灯色**、**板载按键 2–5 映射**且左键锁定、自动休眠与时长、PAW3395 LOD/移动同步/直线修正/波纹） |
| **小米 (Xiaomi)** | **小米电竞鼠标 2** (`2717:5110/5111`)、**无线鼠标 4 Pro** (`2717:50FC`) | 2.4G / USB-C | 电量/充电/温度/固件 + 电竞鼠标 2 回报率/DPI/Motion Sync 读写 |
| **狼蛛 (AULA)** | **AULA SC580 三模** (`088D:062E` / `089D:062F` / BLE) | USB-C / 2.4G / 蓝牙 | 蓝牙 BLE 实时电量；有线与 2.4G 支持电量/充电/PAW3311 固件 + **6 档 DPI（50–12000）、切档、回报率（125–1000 Hz）、休眠（3–10 分钟）读写** |
| **罗技 (Logitech)** | **HID++ 2.0 全系** (`0x046D`: MX Master / Anywhere / G Pro / G305 / G502 等) | Bolt / Unifying / Lightspeed / USB | 动态特征发现：电量/充电 + **板载 DPI 与回报率读写** |
| **雷蛇 (Razer)** | **OpenRazer 系列** (`0x1532`: Viper / DeathAdder / Basilisk / Orochi 等) | 2.4G / USB | 90B Feature + XOR CRC：电量/充电/固件 + **板载 DPI 与回报率读写** |
| **华硕 (ASUS ROG / TUF)** | Gladius / Chakram / Keris / Harpe Ace / Spatha (`0x0B05`) | 2.4G / USB | `0x12 0x07`（含休眠唤醒重发）：实时电量与充电状态 |
| **海盗船 (Corsair)** | Dark Core / M65 / M75 / Scimitar / Harpoon / Ironclaw (`0x1B1C`) | Slipstream / USB | Bragi `0xFF42`（双重校验防串帧）：高精度电量与充电状态 |
| **HyperX** | Pulsefire Haste / Haste 2 / Haste 2 S (`0x03F0` / `0x0951`) | 2.4G / USB | NGENUITY `0x50/0x51` + 初代 `0x51`：电量、充电状态与电池温度 |
| **CompX 生态全家桶** | **VGN / VXE / ATK / 迈从 / Pulsar / Hitscan / Lamzu / G-Wolves 8K** (`0x3554`, `0x373B`, `0x3770`, `0x33E4`, `0x3057`, `0x361D`, `0x3710`, `0x1050`) | 2.4G / USB | 统一 `0xFF02` RID `0x08` 17B 协议：无线电量与充电状态 |
| **WLmouse / G-Wolves** | Beast X / Sword X / HSK / HTX 64B Feature 系列 (`0x361D`, `0x33E4`) | 2.4G / USB | 64B Feature `0x83`：无线电量与充电状态 |
| **赛睿 (SteelSeries)** | Aerox 3/5/9 / Prime / Rival Wireless (`0x1038`) | 2.4G | `0xD2 / 0x92` 协议：无线电量与充电状态 |
| **Apple / 全蓝牙 & 标准 HID** | Magic Mouse、任意蓝牙 / BLE GATT（含无 USB VID/PID 的 BLE 鼠）、USB HID Battery 鼠标 | 蓝牙 / BLE / USB | macOS 系统电量 + BLE GATT 实时电量自动识别 |
| **社区可扩展插件** | 任意小众/新款鼠标 | 2.4G / USB | `~/.config/mac-mouse-center/protocols.json` 免编译热加载只读协议规则 |

---

## 隐私与系统权限设计

- **常规电量读取、硬件板载调参、系统手感调节**：**零敏感权限弹窗**，开箱即用。
- **滚轮独立反转 / 120Hz 平滑滚动 / 侧键全局映射**：默认关闭；仅当你主动打开开关时，应用才会引导授权 macOS「辅助功能」权限。
- **高级抓包对比（`diff-listen`）**：仅排查未知新型号时按需使用「输入监控」权限。
- **完全离线运行**：无任何联网遥测、无广告、无后台常驻守护进程残留。

---

## 安装与使用

### 方式一：下载预编译通用版（推荐）
前往 [Releases](https://github.com/WhiteCatNa/mac-mouse-center/releases) 下载 `XiaomiMouseBar-*-macos-universal.dmg`（同时支持 Apple Silicon 与 Intel，macOS 13.0+）：
1. 将 `XiaomiMouseBar.app` 拖入「应用程序」文件夹。
2. 如首次打开遇到 macOS 未公证提示，右键 App →「打开」，或执行：
   ```bash
   xattr -cr /Applications/XiaomiMouseBar.app
   ```
3. 可选将内置命令行工具软链到 PATH：
   ```bash
   mkdir -p ~/.local/bin
   ln -sf /Applications/XiaomiMouseBar.app/Contents/MacOS/xiaomi-mouse ~/.local/bin/xiaomi-mouse
   ```

### 方式二：从源码编译（仅需 Xcode Command Line Tools，零依赖）
```bash
git clone https://github.com/WhiteCatNa/mac-mouse-center.git
cd mac-mouse-center

# 本机架构快速编译 + 运行全部单元测试
./build.sh

# 构建 Apple Silicon + Intel Universal Binary 并生成 dist/*.dmg 与 dist/*.zip
./scripts/package.sh
```

---

## 命令行工具（CLI）

```bash
# 扫描所有已连接鼠标与键盘（支持 --mice-only / --keyboards-only / --xiaomi-only）
xiaomi-mouse
xiaomi-mouse --keyboards-only
xiaomi-mouse -v
xiaomi-mouse --json
xiaomi-mouse watch --interval 5

# 全品牌外接键盘键位与打字速度调参（免辅助功能权限，按键盘 VID:PID 独立生效）
xiaomi-mouse keyboard-settings
xiaomi-mouse set-keyboard --swap-alt-cmd on --caps escape --repeat 2 --delay 15
xiaomi-mouse set-keyboard --reset

# 电量历史记录与续航估算
xiaomi-mouse battery-history

# 全品牌通用 macOS 系统手感调参（实时生效）
xiaomi-mouse system-settings
xiaomi-mouse set-system --linear on --scroll 0.50
xiaomi-mouse set-system --reset

# 板载硬件参数读写（小米 X1/X2、狼蛛 AULA SC580、小米电竞鼠标 2、罗技 HID++ 2.0、雷蛇）
xiaomi-mouse settings
xiaomi-mouse set-rate 1000
xiaomi-mouse set-stage 3
xiaomi-mouse set-dpi 1600 --stage 3
xiaomi-mouse set-dpi-color 3 0000FF          # 小米 X1 档位指示灯颜色
xiaomi-mouse set-button 5 forward            # 小米 X1 板载按键映射（左键 1 锁定）
xiaomi-mouse reset-buttons                   # 小米 X1 恢复默认按键
xiaomi-mouse set-sleep --on --seconds 300
xiaomi-mouse set-sensor --lod 1 --motion-sync on --angle-snap off --ripple off

# 未知鼠标协议排查（纯只读两阶段差分监听）
xiaomi-mouse diff-listen --seconds 4
```

---

## 项目架构

```text
Sources/
├── XiaomiMouseCore/       # 零平台依赖核心：多品牌协议编解码、HID 描述符解析、电量历史、偏好模型
├── XiaomiMouseSystem/     # macOS 系统层：IOKit HID 通信、BLE GATT 电量读取、CGEventTap 滚轮/侧键引擎、系统手感 API
├── XiaomiMouseBar/        # SwiftUI + AppKit 原生窗口与菜单栏应用
└── xiaomi-mouse/          # 全功能命令行入口
Tests/
└── main.swift             # 130+ 项基于真实硬件报文的单元测试（零外部测试框架）
docs/
└── protocol-guide.md      # 各品牌公开 HID 协议帧格式与字节级说明
examples/
└── protocols.example.json # 社区自定义只读协议 JSON 插件示例
```

---

## 欢迎开发者贡献 (Contributing & Community)

这是一个完全开源、社区驱动的 macOS 外设项目，**热烈欢迎全球开发者提交 Pull Request、适配新品牌鼠标/键盘、分享 JSON 协议规则或优化交互体验**！

你可以通过以下方式轻松参与项目：
- **提交新外设适配**：直接发起 [New Device Issue](https://github.com/WhiteCatNa/mac-mouse-center/issues/new?template=new-device.yml)，贴出 `xiaomi-mouse -v` 输出即可。
- **零代码贡献 JSON 协议**：参照 [examples/protocols.example.json](examples/protocols.example.json) 编写 10 行 JSON 规则提交 PR。
- **原生 Swift 协议与功能 PR**：阅读 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [docs/protocol-guide.md](docs/protocol-guide.md)，所有 PR 都会自动运行 GitHub Actions macOS Universal 构建与 139+ 项单元测试。
- 如果这个项目帮到了你，欢迎点一颗 **Star**，让更多 macOS 外设玩家与开发者发现并加入！

## 开源协议 (License)

本项目基于 [MIT License](LICENSE) 开源，可自由使用、修改与二次分发。
