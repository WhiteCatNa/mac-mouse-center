# 小米鼠标协议说明与支持矩阵

> 本文档仅记录官方只读状态查询协议事实，不包含任何个人隐私信息。

## 1. XiaoMi Mouse X1 / X2 系列官方只读协议（已实机验证）

- **适用设备**：
  - `2717:50A5` — XiaoMi Mouse X1（2.4G 接收器，`connFlag = 0x02`）
  - `2717:50A6` — XiaoMi Mouse X1（USB 有线，`connFlag = 0x00`）
  - `2717:50A7` / `2717:50A8` — 小米鼠标 X1/X2 系列（2.4G / USB 有线）
  - `3282:0006` — 小米鼠标 X1/X2 OEM 变体
- **通道**：`MI_02`（`if2`，`UsagePage = 0xFFFF`, `Usage = 0x0001`），无 Report ID 的 64 字节 HID Feature Report（macOS 下 Report ID = `0`）。
- **帧格式**：
  - `tx[0] = 0x00`
  - `tx[1] = category`
  - `tx[2] = cmd`
  - `tx[3] = lenField`
  - `tx[4] = 0x02`（2.4G 接收器）或 `0x00`（USB 有线）
  - `tx[6] = arg0`（如 profileId = `0x01`）
  - `tx[62..63]` = `uint16_le(sum(tx[0..61]))`
- **响应格式**：`rx[0] == 0x01` 且 `rx[62..63]` 校验和匹配表示成功，数据自 `rx[6]` 起。
- **已接入的只读与安全写入指令**（读命令 bit 7 = 1，写命令 bit 7 = 0；每次写入严格校验边界并自动回读确认）：
  1. **电量 / 充电**：`08 81`（电量 0–100）、`08 83`（状态码 1 放电 / 2 充电 / 3 低电 / 4 充满或外部供电）
  2. **固件 / 当前配置**：`01 87`（固件版本 uint16 LE）、`02 86`（当前激活 Profile ID）
  3. **回报率**：读 `01 89 [profile]` → `rx[7] * 125 Hz`；写 `01 09 [profile, code]`（`code ∈ {1,2,4,8,16,32,64}` 对应 `125..8000 Hz`）
  4. **DPI 全量 / 档位 / 数值**：
     - 读全部档位：`05 84`（`len=0x38`, `[profile]`）→ `rx[7]=当前档位`, `rx[8]=档位数`, `rx[9..]` 每 5 字节 `[stage, xLo, xHi, yLo, yHi]`
     - 切档：读 `05 81` / 写 `05 01 [profile, stage(1..6)]`
     - 单档 DPI：读 `05 83` / 写 `05 03 [profile, stage, xLo, xHi, yLo, yHi]`（50–26000，步长 50）
     - 当前激活 DPI：读 `05 82` / 写 `05 02 [profile, xLo, xHi, yLo, yHi]`
  5. **自动休眠与时长**：
     - 开关：读 `08 84` / 写 `08 04 [profile, 0|1]`
     - 时长（秒）：读 `08 85` / 写 `08 05 [profile, secLo, secHi]`（10–3600 秒）
  6. **PAW3395 传感器高级参数**：
     - 静默高度 LOD：读 `07 82 [profile, 0]` → `rx[7]`（`0=1mm, 1=2mm`）；写 `07 02 [profile, 0, 0|1]`
     - 波纹控制：读 `07 83` / 写 `07 03 [profile, 0|1]`
     - 直线修正：读 `07 84 [profile, 0]` / 写 `07 04 [profile, 0|1]`
     - 移动同步 Motion Sync：读 `07 85` / 写 `07 05 [profile, 0|1]`
  7. **DPI 档位指示灯 RGB 颜色**（v2.0 实机验证）：
     - 读：`05 85`（`len=0x06`, `[profile, stage(1..5)]`）→ `rx[8]=R, rx[9]=G, rx[10]=B`
     - 写：`05 05`（`len=0x05`, `[profile, stage(1..5), R, G, B]`）
  8. **板载单按键映射**（v2.0 实机验证，左键 Button 1 禁止被禁用）：
     - 读：`04 81`（`len=0x06`, `[profile, btn(1..5), 0]`）→ `rx[8]=actionType, rx[9]=code1, rx[10]=code2, rx[11]=code3`
     - 写：`04 01`（`len=0x06`, `[profile, btn(1..5), actionType, code1, code2, code3]`）
     - 安全动作集：`01 01..05`（左/右/中/后退/前进）、`00 00`（禁用，仅允许用于按键 2..5）

## 2. 小米电竞鼠标 2（G-HUB M002，`2717:5110` / `2717:5111`）

- **通道**：`0xFFEF`，Report ID `0x05`，64 字节 Feature Report。
- **电量查询**：`05 <dev> 16 00 ...`（有线优先 `dev=0`，2.4G 优先 `dev=1`）
- **响应**：`rx[1]>>4`（`0`=OK、`1`=忙、`2`=离线）、`rx[4]`（`1`=放电、`2`=充电中、`3`=低电未充电、`4`=已充满）、`rx[5]`（电量 0–100）、`rx[6]`（电池温度 °C）。
- **参数读写**：`0x80`（Profile）、`0x25/0x26`（回报率 125–8000 Hz + Motion Sync）、`0x2B`（DPI 档位数/模式）、`0x2D/0x2E`（各档位 DPI 100–6000，自动保留原 RGB 灯光字节）。

## 3. 小米无线鼠标 4 Pro（G-HUB M001，`2717:50FC`）

- **通道**：`0xFF03`，无 Report ID，32 字节 Output / Input Report。
- **电量查询**：`00 16 00 ...` → `rx[3]` 原始状态字节、`rx[4]` 电量 `1..100`。

## 4. 开源多品牌原生协议（v2.0 – v2.2）

- **狼蛛 AULA SC580 三模（`088D:062E` 有线 / `089D:062F` 2.4G / 蓝牙 BLE）**：
  - 蓝牙 BLE 模式：通过 macOS BLE HID (`DeviceAddress`) + `SPBluetoothDataType` 实时读取 GATT 电量百分比。
  - 有线 / 2.4G 模式：`UsagePage = 0xFF02, Usage = 0x0000`，32 字节 Output / Input Report（无 Report ID），`checksum = sum(payload[4..30]) & 0xFF`。支持 `0x30` 设备信息/电量/充电/PAW3311 传感器、`0x13` 读 6 档 DPI、`0x03` 写 6 档 DPI 与切档（50–10000 步长 50，10100–12000 步长 100）、`0x02` 回报率（125/250/500/1000 Hz）、`0x07` 休眠时间（3–10 分钟）。
- **罗技 Logitech HID++ 2.0（`VID 0x046D`）**：`0xFF00` RID `0x11` 20B 长报文，通过 IRoot (`0x0000`) 动态查询 Unified Battery (`0x1004`) / Battery Status (`0x1000`) / Adjustable DPI (`0x2201`) / Report Rate (`0x8060`)。
- **雷蛇 Razer OpenRazer（`VID 0x1532`）**：90 字节 HID Feature Report + `XOR(2..87)` CRC，支持电量 (`07/80`)、充电 (`07/84`)、固件 (`00/81`)、回报率 (`00/85`, `00/05`) 与 DPI (`04/85`, `04/05`) 读写。
- **华硕 ASUS ROG / TUF（`VID 0x0B05`）**：64 字节 Output/Input，`0x12 0x07`（RID `0` 或 `3`），响应含 `12 07 .. [pct] .. [charging]`；遇休眠拒收 `FF AA` 时自动间隔 45ms 重试一次。
- **海盗船 Corsair Slipstream / Bragi（`VID 0x1B1C`）**：`0xFF42` 64 字节 Output/Input，`target = 0x09`（接收器槽位 1）或 `0x08`（有线直连），`CMD 0x02` 查询 `0x0F`（千分比电量，u16 LE）与 `0x10`（`1=充电, 2=放电, 3=充满`），连续两次一致校验防止共享通道串帧。
- **HyperX NGENUITY（`VID 0x03F0` / `0x0951`）**：`0xFF00` / `0xFF90` 64 字节，`50 02 -> 51 02 <pct> <chg> <temp_i16_le> <mV>`，兼容初代 Pulsefire Haste `0x51`。
- **CompX 统一生态（`VID 0x3554 / 0x373B / 0x3770 / 0x33E4 / 0x3057 / 0x361D / 0x3710 / 0x1050` — VGN / VXE / ATK / 迈从 / Pulsar / Hitscan / Lamzu / G-Wolves 8K / WLmouse）**：`0xFF02` RID `0x08` 17 字节报文，`checksum = (0x55 - sum(0..15)) & 0xFF`，CMD `0x04` 返回电量百分比与充电标志。
- **WLmouse / G-Wolves 64B Feature（`VID 0x361D / 0x33E4`）**：64 字节 Feature `00 00 02 02 00 83 -> A1 ... 83 <chg> <pct>`。
- **赛睿 SteelSeries（`VID 0x1038`）**：64 字节 Output/Input，`0xD2`（Aerox 等新型号）与 `0x92`（Prime / Rival Wireless）查询无线电量与充电状态。

## 5. 蓝牙 / 标准 HID 电池 & 自定义协议插件

- 蓝牙与标准 HID 鼠标读取 macOS `IOHID BatteryPercent` / `BatteryCharging` 与 HID Usage `0x85/0x66`、`0x06/0x20`。
- 其它未知型号可在 `~/.config/xiaomi-mouse/protocols.json` 中免编译挂载只读规则（支持 `feature` 与 `output_input`；示例模板默认 `enabled: false` 且拒绝全零响应）。
