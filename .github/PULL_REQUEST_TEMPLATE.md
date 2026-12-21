## 变更说明 (Summary)
<!-- 简述本次 PR 新增的设备协议、功能改进或问题修复 -->

## 适配设备 / 影响范围 (Affected Devices / Scope)
- 品牌与型号：
- VID:PID（如适用）：
- 连接方式（USB / 2.4G / Bluetooth）：

## 验证方式 (Verification)
- [ ] 已执行 `./build.sh` 或 `./scripts/package.sh` 且全部单元测试通过
- [ ] 已补充对应的报文解析/功能单元测试（`Tests/main.swift`）
- [ ] 保持零第三方依赖（仅使用 Swift 与 Apple 原生系统框架）
- [ ] 仅使用已验证的协议指令（无盲猜写入，左键安全锁定未被破坏）
- [ ] 已同步更新 `README.md` 与 `docs/protocol-guide.md`（如新增设备协议）
