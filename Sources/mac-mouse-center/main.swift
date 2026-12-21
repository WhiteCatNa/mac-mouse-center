import Foundation
import MacMouseCore
import MacMouseSystem

enum Command {
    case scan(json: Bool, verbose: Bool, xiaomiOnly: Bool, filter: DeviceScanFilter)
    case watch(interval: Int, verbose: Bool, xiaomiOnly: Bool, filter: DeviceScanFilter)
    case listen(seconds: Int, all: Bool)
    case diffListen(seconds: Int)
    case probeExperimental(confirmed: Bool, json: Bool)
    case settings(vid: Int?, pid: Int?, json: Bool)
    case setRate(hz: Int, vid: Int?, pid: Int?, json: Bool)
    case setStage(stage: Int, vid: Int?, pid: Int?, json: Bool)
    case setDpi(dpiX: Int, dpiY: Int?, stage: Int?, vid: Int?, pid: Int?, json: Bool)
    case setDpiColor(stage: Int, r: UInt8, g: UInt8, b: UInt8, vid: Int?, pid: Int?, json: Bool)
    case setButton(buttonIndex: Int, actionType: UInt8, code1: UInt8, label: String, vid: Int?, pid: Int?, json: Bool)
    case resetButtons(vid: Int?, pid: Int?, json: Bool)
    case setSleep(autoSleep: Bool?, seconds: Int?, vid: Int?, pid: Int?, json: Bool)
    case setSensor(lod: Int?, angleSnap: Bool?, motionSync: Bool?, ripple: Bool?, vid: Int?, pid: Int?, json: Bool)
    case batteryHistory(vid: Int?, pid: Int?, json: Bool)
    case systemSettings(json: Bool)
    case setSystem(speed: Double?, linear: Bool?, scroll: Double?, doubleClick: Double?, swapButtons: Bool?, reset: Bool, json: Bool)
    case keyboardSettings(vid: Int?, pid: Int?, json: Bool)
    case setKeyboard(swapAltCmd: Bool?, caps: CapsLockAction?, repeatRate: Int?, delay: Int?, holdRepeat: Bool?, fnStandard: Bool?, reset: Bool, vid: Int?, pid: Int?, json: Bool)
    case validateProtocols(path: String?)
    case listDrivers
    case error(String)
    case help
}

func parseOnOff(_ raw: String) -> Bool? {
    switch raw.lowercased() {
    case "on", "1", "true", "yes", "开", "开启": return true
    case "off", "0", "false", "no", "关", "关闭": return false
    default: return nil
    }
}

func parseHexOrInt(_ raw: String) -> Int? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if trimmed.hasPrefix("0x") {
        return Int(trimmed.dropFirst(2), radix: 16)
    }
    return Int(trimmed) ?? Int(trimmed, radix: 16)
}

func optionValue(_ args: [String], _ flag: String) -> String? {
    guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
    return args[idx + 1]
}

func positionalArgs(_ args: [String], valuedFlags: Set<String>) -> [String] {
    var out: [String] = []
    var i = 0
    while i < args.count {
        let a = args[i]
        if valuedFlags.contains(a) {
            i += 2
            continue
        }
        if a.hasPrefix("-") {
            i += 1
            continue
        }
        out.append(a)
        i += 1
    }
    return out
}

func parseRgbHex(_ raw: String) -> (UInt8, UInt8, UInt8)? {
    let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "#", with: "")
        .replacingOccurrences(of: "0x", with: "")
    guard clean.count == 6, let val = UInt32(clean, radix: 16) else { return nil }
    return (UInt8((val >> 16) & 0xFF), UInt8((val >> 8) & 0xFF), UInt8(val & 0xFF))
}

func parseOnboardButtonAction(_ raw: String) -> (actionType: UInt8, code1: UInt8, label: String)? {
    switch raw.lowercased() {
    case "left", "1", "左键": return (0x01, 0x01, "鼠标左键")
    case "right", "2", "右键": return (0x01, 0x02, "鼠标右键")
    case "middle", "3", "中键": return (0x01, 0x03, "滚轮中键")
    case "back", "4", "后退": return (0x01, 0x04, "侧键后退")
    case "forward", "5", "前进": return (0x01, 0x05, "侧键前进")
    case "disable", "none", "off", "0", "禁用": return (0x00, 0x00, "已禁用")
    default: return nil
    }
}

func parseCapsAction(_ raw: String) -> CapsLockAction? {
    switch raw.lowercased() {
    case "default", "caps", "capslock", "默认": return .defaultAction
    case "control", "ctrl", "ctl": return .control
    case "escape", "esc": return .escape
    case "disable", "disabled", "off", "none", "禁用": return .disabled
    default: return nil
    }
}

func parseScanFilter(_ args: [String]) -> DeviceScanFilter {
    if args.contains("--mice-only") || args.contains("--mouse-only") { return .miceOnly }
    if args.contains("--keyboards-only") || args.contains("--keyboard-only") { return .keyboardsOnly }
    return .all
}

func parseArgs(_ args: [String]) -> Command {
    var rest = Array(args.dropFirst())
    if rest.isEmpty {
        return .scan(json: false, verbose: false, xiaomiOnly: false, filter: .all)
    }
    let first = rest[0]
    switch first {
    case "-h", "--help", "help":
        return .help
    case "scan":
        rest.removeFirst()
        return .scan(
            json: rest.contains("--json"),
            verbose: rest.contains("-v") || rest.contains("--verbose"),
            xiaomiOnly: rest.contains("--xiaomi-only"),
            filter: parseScanFilter(rest)
        )
    case "json", "--json":
        return .scan(json: true, verbose: true, xiaomiOnly: rest.contains("--xiaomi-only"), filter: parseScanFilter(rest))
    case "watch":
        rest.removeFirst()
        var interval = 5
        if let vStr = optionValue(rest, "--interval"), let v = Int(vStr), v >= 1 {
            interval = v
        }
        return .watch(
            interval: interval,
            verbose: rest.contains("-v") || rest.contains("--verbose"),
            xiaomiOnly: rest.contains("--xiaomi-only"),
            filter: parseScanFilter(rest)
        )
    case "listen":
        rest.removeFirst()
        var seconds = 10
        if let vStr = optionValue(rest, "--seconds"), let v = Int(vStr), v >= 1 {
            seconds = min(v, 120)
        }
        return .listen(seconds: seconds, all: rest.contains("--all"))
    case "diff-listen":
        rest.removeFirst()
        var seconds = 4
        if let vStr = optionValue(rest, "--seconds"), let v = Int(vStr), v >= 1 {
            seconds = min(v, 30)
        }
        return .diffListen(seconds: seconds)
    case "probe-experimental":
        rest.removeFirst()
        return .probeExperimental(confirmed: rest.contains("--yes"), json: rest.contains("--json"))
    case "settings":
        rest.removeFirst()
        return .settings(
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    case "set-rate":
        rest.removeFirst()
        guard let raw = rest.first(where: { !$0.hasPrefix("-") }), let hz = Int(raw) else {
            return .error("用法: xiaomi-mouse set-rate <125|250|500|1000|2000|4000|8000>")
        }
        return .setRate(
            hz: hz,
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    case "set-stage":
        rest.removeFirst()
        guard let raw = rest.first(where: { !$0.hasPrefix("-") }), let st = Int(raw) else {
            return .error("用法: xiaomi-mouse set-stage <1..6>")
        }
        return .setStage(
            stage: st,
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    case "set-dpi":
        rest.removeFirst()
        guard let raw = rest.first(where: { !$0.hasPrefix("-") }), let dx = Int(raw) else {
            return .error("用法: xiaomi-mouse set-dpi <50..26000> [--y <50..26000>] [--stage <1..6>]")
        }
        let dy = optionValue(rest, "--y").flatMap(Int.init)
        let st = optionValue(rest, "--stage").flatMap(Int.init)
        return .setDpi(
            dpiX: dx,
            dpiY: dy,
            stage: st,
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    case "set-dpi-color":
        rest.removeFirst()
        let positional = positionalArgs(rest, valuedFlags: ["--vid", "--pid"])
        guard positional.count >= 2,
              let st = Int(positional[0]), (1...5).contains(st),
              let rgb = parseRgbHex(positional[1]) else {
            return .error("用法: xiaomi-mouse set-dpi-color <1..5> <RRGGBB>  (例如: xiaomi-mouse set-dpi-color 3 0000FF)")
        }
        return .setDpiColor(
            stage: st,
            r: rgb.0,
            g: rgb.1,
            b: rgb.2,
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    case "set-button":
        rest.removeFirst()
        let positional = positionalArgs(rest, valuedFlags: ["--vid", "--pid"])
        guard positional.count >= 2,
              let btnIdx = Int(positional[0]), (2...5).contains(btnIdx),
              let action = parseOnboardButtonAction(positional[1]) else {
            return .error("用法: xiaomi-mouse set-button <2..5> <left|right|middle|back|forward|disable>  (左键 Button 1 安全锁定不可禁用)")
        }
        return .setButton(
            buttonIndex: btnIdx,
            actionType: action.actionType,
            code1: action.code1,
            label: action.label,
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    case "reset-buttons":
        rest.removeFirst()
        return .resetButtons(
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    case "battery-history", "history":
        rest.removeFirst()
        return .batteryHistory(
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    case "set-sleep":
        rest.removeFirst()
        var autoSleep: Bool? = nil
        if rest.contains("--on") { autoSleep = true }
        if rest.contains("--off") { autoSleep = false }
        let sec = optionValue(rest, "--seconds").flatMap(Int.init) ?? optionValue(rest, "--time").flatMap(Int.init)
        if autoSleep == nil && sec == nil {
            return .error("用法: xiaomi-mouse set-sleep [--on|--off] [--seconds <10..3600>]")
        }
        return .setSleep(
            autoSleep: autoSleep,
            seconds: sec,
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    case "set-sensor":
        rest.removeFirst()
        let lod = optionValue(rest, "--lod").flatMap(Int.init)
        let angle = optionValue(rest, "--angle-snap").flatMap(parseOnOff)
        let ms = optionValue(rest, "--motion-sync").flatMap(parseOnOff)
        let ripple = optionValue(rest, "--ripple").flatMap(parseOnOff)
        if lod == nil && angle == nil && ms == nil && ripple == nil {
            return .error("用法: xiaomi-mouse set-sensor [--lod <1|2>] [--angle-snap <on|off>] [--motion-sync <on|off>] [--ripple <on|off>]")
        }
        return .setSensor(
            lod: lod,
            angleSnap: angle,
            motionSync: ms,
            ripple: ripple,
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    case "system-settings", "sys":
        rest.removeFirst()
        return .systemSettings(json: rest.contains("--json"))
    case "set-system", "set-sys":
        rest.removeFirst()
        let reset = rest.contains("--reset")
        let speed = optionValue(rest, "--speed").flatMap(Double.init)
        let linear = optionValue(rest, "--linear").flatMap(parseOnOff)
        let scroll = optionValue(rest, "--scroll").flatMap(Double.init)
        let dbl = optionValue(rest, "--double-click").flatMap(Double.init)
        var swap: Bool? = nil
        if let handed = optionValue(rest, "--handed")?.lowercased() {
            if handed == "left" || handed == "左" || handed == "左手" { swap = true }
            if handed == "right" || handed == "右" || handed == "右手" { swap = false }
        }
        if !reset && speed == nil && linear == nil && scroll == nil && dbl == nil && swap == nil {
            return .error("用法: xiaomi-mouse set-system [--speed <0..3>] [--linear <on|off>] [--scroll <0..1>] [--double-click <0.2..1.0>] [--handed <right|left>] [--reset]")
        }
        return .setSystem(speed: speed, linear: linear, scroll: scroll, doubleClick: dbl, swapButtons: swap, reset: reset, json: rest.contains("--json"))
    case "keyboard-settings", "kb":
        rest.removeFirst()
        return .keyboardSettings(
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    case "validate-protocols":
        rest.removeFirst()
        return .validateProtocols(path: rest.first(where: { !$0.hasPrefix("-") }))
    case "drivers", "list-drivers":
        return .listDrivers
    case "set-keyboard", "set-kb":
        rest.removeFirst()
        let reset = rest.contains("--reset")
        let swapAltCmd = optionValue(rest, "--swap-alt-cmd").flatMap(parseOnOff)
        let caps = optionValue(rest, "--caps").flatMap(parseCapsAction)
        let rep = optionValue(rest, "--repeat").flatMap(Int.init)
        let del = optionValue(rest, "--delay").flatMap(Int.init)
        let hold = optionValue(rest, "--hold-repeat").flatMap(parseOnOff)
        let fn = optionValue(rest, "--fn-standard").flatMap(parseOnOff)
        if !reset && swapAltCmd == nil && caps == nil && rep == nil && del == nil && hold == nil && fn == nil {
            return .error("用法: xiaomi-mouse set-keyboard [--swap-alt-cmd <on|off>] [--caps <default|control|escape|disable>] [--repeat <1..12>] [--delay <10..68>] [--hold-repeat <on|off>] [--fn-standard <on|off>] [--reset]")
        }
        return .setKeyboard(
            swapAltCmd: swapAltCmd,
            caps: caps,
            repeatRate: rep,
            delay: del,
            holdRepeat: hold,
            fnStandard: fn,
            reset: reset,
            vid: optionValue(rest, "--vid").flatMap(parseHexOrInt),
            pid: optionValue(rest, "--pid").flatMap(parseHexOrInt),
            json: rest.contains("--json")
        )
    default:
        let isJson = rest.contains("--json")
        let isVerbose = rest.contains("-v") || rest.contains("--verbose")
        return .scan(json: isJson, verbose: isVerbose, xiaomiOnly: rest.contains("--xiaomi-only"), filter: parseScanFilter(rest))
    }
}

func printEncodableJson<T: Encodable>(_ value: T) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) {
        print(text)
    }
}

func resolveConfigurableDevice(vid: Int?, pid: Int?) -> DeviceReport? {
    let res = SystemScanner.scan(includeExperimentalProbe: false)
    if let vid, let pid {
        return res.devices.first(where: { $0.vid == vid && $0.pid == pid && $0.supportsSettingsEdit })
    }
    return res.devices.first(where: \.supportsSettingsEdit)
}

func handleSettingsResult(_ result: Result<MouseSettings, SettingsError>, device: DeviceReport, json: Bool, prefix: String? = nil) {
    switch result {
    case .success(let settings):
        if json {
            printEncodableJson(settings)
        } else {
            if let prefix {
                print("✓ \(prefix)")
                print("")
            }
            print(TextFormatter.renderSettings(settings, device: device))
        }
    case .failure(let err):
        fputs("错误：\(err.localizedDescription)\n", stderr)
        exit(1)
    }
}

func printHelp() {
    print("""
    xiaomi-mouse — macOS 全品牌鼠标与键盘外设监控与配置工具（原生零依赖）

    设备扫描与监听（支持所有 USB / 2.4G / 蓝牙鼠标与键盘）:
      xiaomi-mouse [scan] [--mice-only|--keyboards-only|--xiaomi-only] [-v|--verbose] [--json]
          扫描所有外接鼠标与键盘（自动识别 60+ 品牌、电量、回报率、固件、HID 接口）。

      xiaomi-mouse watch [--interval 秒] [--mice-only|--keyboards-only] [-v]
          持续轮询刷新（默认 5 秒一次，Ctrl+C 退出）。

      xiaomi-mouse listen [--seconds 秒] [--all]
          被动监听所有外接鼠标的原始 Input Report（纯只读）。

      xiaomi-mouse diff-listen [--seconds 秒]
          两阶段被动对比监听：对比插拔充电线/切换开关前后的 HID 字节差异。

    通用系统级鼠标调参（100% 适用于所有品牌鼠标，实时生效）:
      xiaomi-mouse system-settings [--json]
          读取当前 macOS 指针速度、线性模式、滚轮速度、双击间隔、左右键模式。

      xiaomi-mouse set-system [--speed <0..3>] [--linear <on|off>] [--scroll <0..1>]
                              [--double-click <0.2..1.0>] [--handed <right|left>] [--reset]
          实时修改并持久化 macOS 通用鼠标参数。

    板载硬件参数读写（小米 X1/X2、狼蛛 AULA SC580、小米电竞鼠标 2、罗技 HID++ 2.0、雷蛇 OpenRazer，写入后自动回读校验）:
      xiaomi-mouse settings [--vid 0x.... --pid 0x....] [--json]
      xiaomi-mouse set-rate <125..8000> [--vid 0x.... --pid 0x....]
      xiaomi-mouse set-stage <1..6>
      xiaomi-mouse set-dpi <50..26000> [--y <50..26000>] [--stage <1..6>]
      xiaomi-mouse set-dpi-color <1..5> <RRGGBB>
          设置 X1 板载 DPI 档位指示灯 RGB 颜色（如 FF0000 / 00FFFF）。
      xiaomi-mouse set-button <2..5> <left|right|middle|back|forward|disable>
          重映射 X1 板载按键（左键 1 安全锁定，防止误禁用）。
      xiaomi-mouse reset-buttons
          一键恢复 X1 全部板载按键默认值。
      xiaomi-mouse set-sleep [--on|--off] [--seconds <10..3600>]
      xiaomi-mouse set-sensor [--lod <1|2>] [--motion-sync <on|off>] [--angle-snap <on|off>] [--ripple <on|off>]

    通用系统级键盘键位与手感调参（100% 适用于所有外接键盘，免辅助功能权限）:
      xiaomi-mouse keyboard-settings [--vid 0x.... --pid 0x....] [--json]
      xiaomi-mouse set-keyboard [--swap-alt-cmd <on|off>] [--caps <default|control|escape|disable>]
                                [--repeat <1..12>] [--delay <10..68>]
                                [--hold-repeat <on|off>] [--fn-standard <on|off>] [--reset]

    电量历史记录与续航估算:
      xiaomi-mouse battery-history [--vid 0x.... --pid 0x....] [--json]
    """)
}

let cmd = parseArgs(CommandLine.arguments)
switch cmd {
case .help:
    printHelp()
case .error(let msg):
    fputs("\(msg)\n", stderr)
    exit(2)
case .scan(let json, let verbose, let xiaomiOnly, let filter):
    let res = SystemScanner.scan(includeExperimentalProbe: false, xiaomiOnly: xiaomiOnly, filter: filter)
    for dev in res.devices {
        if let batt = dev.battery, let pct = batt.percent {
            let isCharging = (batt.chargeState == .charging || batt.chargeState == .full)
            BatteryHistoryStore.record(
                vid: dev.vid,
                pid: dev.pid,
                percent: pct,
                isCharging: isCharging,
                pollingRateHz: dev.currentPollingRateHz ?? dev.interfaces.compactMap(\.pollingRateHz).max(),
                fallbackID: dev.serialNumber ?? dev.displayName
            )
        }
    }
    if json {
        printEncodableJson(res)
    } else {
        print(TextFormatter.render(res, verbose: verbose))
    }
case .watch(let interval, let verbose, let xiaomiOnly, let filter):
    print("进入监控模式（每 \(interval) 秒刷新，按 Ctrl+C 停止）...")
    while true {
        let res = SystemScanner.scan(includeExperimentalProbe: false, xiaomiOnly: xiaomiOnly, filter: filter)
        print("\u{001B}[2J\u{001B}[H", terminator: "")
        print(TextFormatter.render(res, verbose: verbose))
        fflush(stdout)
        sleep(UInt32(interval))
    }
case .listen(let seconds, let all):
    SystemScanner.listen(seconds: seconds, includeStandardMouse: all)
case .diffListen(let seconds):
    print("[1/2] 正在采集基准状态（\(seconds) 秒，请先保持当前连接不变）...")
    let baseline = SystemScanner.capturePackets(seconds: seconds)
    print("基准采集完成（\(baseline.count) 条）。现在请插上/拔下充电线或切换鼠标开关，按回车开始第二阶段...")
    _ = readLine()
    print("[2/2] 正在采集操作后状态（\(seconds) 秒）...")
    let after = SystemScanner.capturePackets(seconds: seconds)
    let diff = CaptureDiffAnalyzer.compare(baseline: baseline, after: after)
    print("")
    print(CaptureDiffAnalyzer.format(diff))
case .probeExperimental(let confirmed, let json):
    guard confirmed else {
        fputs("安全提示：probe-experimental 会向未知协议设备发送已知只读查询帧。\n如确认继续，请显式加上 --yes：\n  xiaomi-mouse probe-experimental --yes\n", stderr)
        exit(2)
    }
    let res = SystemScanner.scan(includeExperimentalProbe: true)
    if json {
        printEncodableJson(res)
    } else {
        print(TextFormatter.render(res, verbose: true))
    }
case .systemSettings(let json):
    let s = SystemMousePrefs.read()
    if json {
        printEncodableJson(s)
    } else {
        print(TextFormatter.renderSystemSettings(s))
    }
case .setSystem(let speed, let linear, let scroll, let dbl, let swap, let reset, let json):
    var cur = SystemMousePrefs.read()
    if reset {
        cur = SystemMousePrefs.resetToMacOSDefaults()
    } else {
        if let speed {
            cur = SystemMousePrefs.setTrackingSpeed(speed)
        }
        if let linear {
            cur = SystemMousePrefs.setDisableAcceleration(linear, fallbackSpeed: speed ?? cur.trackingSpeed)
        }
        if let scroll {
            cur = SystemMousePrefs.setScrollSpeed(scroll)
        }
        if let dbl {
            cur = SystemMousePrefs.setDoubleClickInterval(dbl)
        }
        if let swap {
            cur = SystemMousePrefs.setSwapLeftRightButtons(swap)
        }
    }
    if json {
        printEncodableJson(cur)
    } else {
        print("✓ macOS 系统鼠标参数已实时生效")
        print("")
        print(TextFormatter.renderSystemSettings(cur))
    }
case .keyboardSettings(let vid, let pid, let json):
    let scanRes = SystemScanner.scan(includeExperimentalProbe: false, filter: .keyboardsOnly)
    let kb = (vid != nil && pid != nil)
        ? scanRes.devices.first(where: { $0.vid == vid && $0.pid == pid })
        : scanRes.devices.first
    let prefs = AppPreferencesStore.load()
    let key = kb.map { BatteryHistoryStore.deviceKey(vid: $0.vid, pid: $0.pid, fallbackID: $0.serialNumber ?? $0.displayName) }
    let mod = key.flatMap { prefs.keyboardModifiersByDeviceKey[$0] } ?? .macOSDefault
    let sys = SystemKeyboardPrefs.readSystem()
    if json {
        struct KBOut: Encodable {
            let device: String?
            let modifiers: KeyboardModifierProfile
            let system: SystemKeyboardSettings
        }
        printEncodableJson(KBOut(device: kb?.displayName, modifiers: mod, system: sys))
    } else {
        print(TextFormatter.renderKeyboardSettings(sys, modifiers: mod, deviceName: kb?.displayName))
    }
case .setKeyboard(let swapAltCmd, let caps, let repeatRate, let delay, let holdRepeat, let fnStandard, let reset, let vid, let pid, let json):
    let scanRes = SystemScanner.scan(includeExperimentalProbe: false, filter: .keyboardsOnly)
    let kb = (vid != nil && pid != nil)
        ? scanRes.devices.first(where: { $0.vid == vid && $0.pid == pid })
        : scanRes.devices.first
    var prefs = AppPreferencesStore.load()
    let targetVid = vid ?? kb?.vid
    let targetPid = pid ?? kb?.pid
    let key = kb.map { BatteryHistoryStore.deviceKey(vid: $0.vid, pid: $0.pid, fallbackID: $0.serialNumber ?? $0.displayName) }
        ?? ((targetVid != nil && targetPid != nil) ? BatteryHistoryStore.deviceKey(vid: targetVid!, pid: targetPid!) : "GLOBAL_KB")
    var mod = prefs.keyboardModifiersByDeviceKey[key] ?? .macOSDefault
    var sys = SystemKeyboardPrefs.readSystem()

    if reset {
        mod = .macOSDefault
        sys = SystemKeyboardPrefs.resetSystemDefaults()
        prefs.keyboardModifiersByDeviceKey.removeValue(forKey: key)
        _ = SystemKeyboardPrefs.applyModifierProfile(mod, vid: targetVid, pid: targetPid)
    } else {
        if let swapAltCmd { mod.swapOptionAndCommand = swapAltCmd }
        if let caps { mod.capsLockAction = caps }
        if swapAltCmd != nil || caps != nil {
            if mod.isDefault {
                prefs.keyboardModifiersByDeviceKey.removeValue(forKey: key)
            } else {
                prefs.keyboardModifiersByDeviceKey[key] = mod
            }
            _ = SystemKeyboardPrefs.applyModifierProfile(mod, vid: targetVid, pid: targetPid)
        }
        if let repeatRate { sys = SystemKeyboardPrefs.setKeyRepeat(repeatRate) }
        if let delay { sys = SystemKeyboardPrefs.setInitialKeyRepeat(delay) }
        if let holdRepeat { sys = SystemKeyboardPrefs.setPressAndHoldRepeat(holdRepeat) }
        if let fnStandard { sys = SystemKeyboardPrefs.setFnStandardFunctionKeys(fnStandard) }
    }
    AppPreferencesStore.save(prefs)
    if json {
        struct KBOut: Encodable {
            let device: String?
            let modifiers: KeyboardModifierProfile
            let system: SystemKeyboardSettings
        }
        printEncodableJson(KBOut(device: kb?.displayName, modifiers: mod, system: sys))
    } else {
        print("✓ macOS 键盘参数与键位映射已实时生效")
        print("")
        print(TextFormatter.renderKeyboardSettings(sys, modifiers: mod, deviceName: kb?.displayName))
    }
case .settings(let vid, let pid, let json):
    guard let dev = resolveConfigurableDevice(vid: vid, pid: pid) else {
        fputs("未检测到支持板载硬件读写的鼠标（目前支持小米 X1/X2、狼蛛 AULA SC580 有线/2.4G、小米电竞鼠标 2、罗技 HID++ 2.0、雷蛇 OpenRazer）；蓝牙模式与通用调参请用 xiaomi-mouse system-settings。\n", stderr)
        exit(1)
    }
    let res = SystemScanner.readSettings(vid: dev.vid, pid: dev.pid, locationID: dev.locationID)
    handleSettingsResult(res, device: dev, json: json)
case .setRate(let hz, let vid, let pid, let json):
    guard let dev = resolveConfigurableDevice(vid: vid, pid: pid) else {
        fputs("未检测到支持板载回报率修改的鼠标。\n", stderr)
        exit(1)
    }
    let res = SystemScanner.setPollingRate(vid: dev.vid, pid: dev.pid, locationID: dev.locationID, hz: hz)
    handleSettingsResult(res, device: dev, json: json, prefix: "已写入并回读确认：回报率 \(hz) Hz")
case .setStage(let stage, let vid, let pid, let json):
    guard let dev = resolveConfigurableDevice(vid: vid, pid: pid) else {
        fputs("未检测到支持板载切档的鼠标。\n", stderr)
        exit(1)
    }
    let res = SystemScanner.setActiveDpiStage(vid: dev.vid, pid: dev.pid, locationID: dev.locationID, stage: stage)
    handleSettingsResult(res, device: dev, json: json, prefix: "已写入并回读确认：当前激活第 \(stage) 档 DPI")
case .setDpi(let dpiX, let dpiY, let stage, let vid, let pid, let json):
    guard let dev = resolveConfigurableDevice(vid: vid, pid: pid) else {
        fputs("未检测到支持板载 DPI 修改的鼠标。\n", stderr)
        exit(1)
    }
    var targetStage = stage
    if targetStage == nil {
        if case .success(let cur) = SystemScanner.readSettings(vid: dev.vid, pid: dev.pid, locationID: dev.locationID) {
            targetStage = cur.activeDpiStage ?? cur.dpiStages.first?.stage ?? 1
        } else {
            targetStage = 1
        }
    }
    let yVal = dpiY ?? dpiX
    let st = targetStage!
    let res = SystemScanner.setDpiStageValue(vid: dev.vid, pid: dev.pid, locationID: dev.locationID, stage: st, dpiX: dpiX, dpiY: yVal)
    let label = dpiX == yVal ? "\(dpiX)" : "\(dpiX)x\(yVal)"
    handleSettingsResult(res, device: dev, json: json, prefix: "已写入并回读确认：档位 \(st) = \(label) DPI")
case .setDpiColor(let stage, let r, let g, let b, let vid, let pid, let json):
    guard let dev = resolveConfigurableDevice(vid: vid, pid: pid) else {
        fputs("未检测到支持板载 DPI 指示灯颜色设置的鼠标（目前支持 XiaoMi Mouse X1 / X2 系列）。\n", stderr)
        exit(1)
    }
    let res = SystemScanner.setDpiStageColor(vid: dev.vid, pid: dev.pid, locationID: dev.locationID, stage: stage, r: r, g: g, b: b)
    handleSettingsResult(res, device: dev, json: json, prefix: String(format: "已写入并回读确认：档位 %d 指示灯设为 #%02X%02X%02X", stage, r, g, b))
case .setButton(let buttonIndex, let actionType, let code1, let label, let vid, let pid, let json):
    guard let dev = resolveConfigurableDevice(vid: vid, pid: pid) else {
        fputs("未检测到支持板载按键重映射的鼠标（目前支持 XiaoMi Mouse X1 / X2 系列）。\n", stderr)
        exit(1)
    }
    let res = SystemScanner.setOnboardButton(vid: dev.vid, pid: dev.pid, locationID: dev.locationID, buttonIndex: buttonIndex, actionType: actionType, code1: code1)
    handleSettingsResult(res, device: dev, json: json, prefix: "已写入并回读确认：按键 \(buttonIndex) -> \(label)")
case .resetButtons(let vid, let pid, let json):
    guard let dev = resolveConfigurableDevice(vid: vid, pid: pid) else {
        fputs("未检测到支持板载按键恢复默认的鼠标。\n", stderr)
        exit(1)
    }
    let res = SystemScanner.resetOnboardButtons(vid: dev.vid, pid: dev.pid, locationID: dev.locationID)
    handleSettingsResult(res, device: dev, json: json, prefix: "已恢复板载按键默认值")
case .batteryHistory(let vid, let pid, let json):
    let all = BatteryHistoryStore.loadAll()
    let filterKey: String? = (vid != nil && pid != nil) ? BatteryHistoryStore.deviceKey(vid: vid!, pid: pid!) : nil
    if json {
        if let filterKey {
            printEncodableJson([filterKey: all[filterKey] ?? []])
        } else {
            printEncodableJson(all)
        }
    } else {
        print(TextFormatter.renderBatteryHistory(all, filterKey: filterKey))
    }
case .setSleep(let autoSleep, let seconds, let vid, let pid, let json):
    guard let dev = resolveConfigurableDevice(vid: vid, pid: pid) else {
        fputs("未检测到支持板载休眠设置的鼠标。\n", stderr)
        exit(1)
    }
    let res = SystemScanner.setSleepSettings(vid: dev.vid, pid: dev.pid, locationID: dev.locationID, autoSleep: autoSleep, seconds: seconds)
    handleSettingsResult(res, device: dev, json: json, prefix: "已写入并回读确认：休眠设置已更新")
case .setSensor(let lod, let angleSnap, let motionSync, let ripple, let vid, let pid, let json):
    guard let dev = resolveConfigurableDevice(vid: vid, pid: pid) else {
        fputs("未检测到支持板载传感器设置的鼠标。\n", stderr)
        exit(1)
    }
    let res = SystemScanner.setSensorSettings(vid: dev.vid, pid: dev.pid, locationID: dev.locationID, liftOffMm: lod, angleSnap: angleSnap, motionSync: motionSync, rippleControl: ripple)
    handleSettingsResult(res, device: dev, json: json, prefix: "已写入并回读确认：传感器设置已更新")
case .validateProtocols(let path):
    let url = path.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
    let results = CustomProtocolStore.validateAll(from: url)
    if results.isEmpty {
        print("未找到自定义协议规则（默认搜索 ~/.config/mac-mouse-center/protocols.json）。")
    } else {
        var anyErr = false
        for (rule, issues) in results {
            let status = issues.isEmpty ? "OK" : "ERROR"
            print("[\(status)] \(rule.id) (\(rule.name))  VID=\(rule.vidHex) PID=\(rule.pidHex) UP=\(rule.usagePageHex) checksum=\(rule.checksumType ?? "none")")
            for issue in issues {
                anyErr = true
                print("    - \(issue)")
            }
        }
        if anyErr { exit(1) }
    }
case .listDrivers:
    let drivers = DriverRegistry.shared.drivers
    print("已注册的品牌驱动插件（共 \(drivers.count) 个）：")
    for (idx, d) in drivers.enumerated() {
        print("  [\(idx + 1)] \(d.id) — \(d.displayName) (\(d.protocolSupport.rawValue))")
    }
}
