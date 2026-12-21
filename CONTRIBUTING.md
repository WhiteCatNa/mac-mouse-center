# Contributing to Mac Mouse Center

欢迎提交新鼠标型号适配、协议文档、问题反馈与代码改进！本指南介绍如何安全地为项目扩展任意品牌鼠标支持。

## 方式一：零代码免编译新增鼠标（`protocols.json`）

对于仅需读取电量与充电状态的 2.4G / USB 无线鼠标，无需修改 Swift 代码：

1. 查看 [examples/protocols.example.json](examples/protocols.example.json)。
2. 使用内置 CLI 扫描接口描述符与抓包对比：
   ```bash
   xiaomi-mouse -v
   xiaomi-mouse diff-listen --seconds 4
   ```
3. 将规则放入 `~/.config/mac-mouse-center/protocols.json`（或 `~/.config/xiaomi-mouse/protocols.json`）并设 `"enabled": true`。
4. 验证无误后，欢迎提交 PR 或在 Issue 中分享你的规则，供更多同型号用户直接使用。

## 方式二：新增原生 Swift 品牌协议模块

1. **协议定义与纯函数解析**（零平台依赖，可单元测试）：
   - 在 `Sources/XiaomiMouseCore/Catalog.swift` 中新增 `ProtocolSupport` 枚举与厂商 VID 识别。
   - 在 `Sources/XiaomiMouseCore/Protocols.swift` 中实现请求帧构造与响应解析。
   - 若支持板载设置读写，在 `Sources/XiaomiMouseCore/Models.swift` 中定义对应 `SettingsCapabilities` 并纳入 `DeviceReport.supportsSettingsEdit`。
2. **HID 通信层**：
   - 在 `Sources/XiaomiMouseSystem/SystemScanner.swift` 中接入只读查询及（可选）设置读写函数。
3. **单元测试（必需）**：
   - 在 `Tests/main.swift` 中补充基于真实报文样本的解析与边界测试。
4. **文档同步**：
   - 更新 `README.md` 支持矩阵与 `docs/protocol-guide.md`。

## 安全与可靠性红线（PR 必审项）

- **严禁盲猜写入命令**：未通过官方协议/开源实机抓包验证的写指令不得默认启用；绝不暴露 DFU 刷机、解绑、恢复出厂等高风险指令。
- **左键安全锁定**：涉及板载按键重映射的协议必须在协议层与界面层双重禁止禁用主左键（Button 1）。
- **先读后写 + 回读校验**：修改板载设置前应先读取当前配置并保留无关字段，写入后自动回读校验。
- **零强弹权限**：常规扫描与硬件调参不得触发 macOS 辅助功能或输入监控弹窗；EventTap 仅由用户显式开启增强开关后按需启动。
- **零第三方依赖**：保持纯 Swift + Apple 系统框架（`Foundation`、`IOKit`、`AppKit`、`SwiftUI`、`CoreGraphics`、`ApplicationServices`、`UserNotifications`）。

## 本地构建与测试

```bash
# 快速编译并运行全部单元测试（本机架构）
./build.sh

# 构建 Apple Silicon + Intel Universal Binary 并生成 DMG / ZIP
./scripts/package.sh
```
