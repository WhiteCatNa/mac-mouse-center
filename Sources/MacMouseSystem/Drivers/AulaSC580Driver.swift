import Foundation
import IOKit
import IOKit.hid
import MacMouseCore

extension SystemScanner {
    // MARK: - AULA SC580 (088D:062E Wired & 089D:062F 2.4G, 0xFF02 32B Output/Input)

    static func findAulaSC580Device(vid: Int, pid: Int, locationID: Int?) -> IOHIDDevice? {
        for dev in enumerateHidDevices() {
            let entry = extractEntry(dev)
            guard entry.vid == vid, entry.pid == pid else { continue }
            if let locationID, let devLoc = entry.locationID, devLoc != locationID { continue }
            if entry.primaryUsagePage == 0xFF02 && entry.maxInputSize >= 32 && entry.maxOutputSize >= 32 {
                return dev
            }
        }
        return nil
    }

    static func aulaSC580RoundTrip(_ dev: IOHIDDevice, tx: [UInt8], expectedCmd: UInt8, attempts: Int = 3) -> [UInt8]? {
        guard let runLoop = CFRunLoopGetCurrent() else { return nil }
        final class ReplyBox {
            let expectedCmd: UInt8
            var reply: [UInt8]? = nil
            var buffer = [UInt8](repeating: 0, count: 64)
            init(expectedCmd: UInt8) { self.expectedCmd = expectedCmd }
        }

        for attempt in 0..<attempts {
            let box = ReplyBox(expectedCmd: expectedCmd)
            IOHIDDeviceScheduleWithRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
            let ctx = Unmanaged.passUnretained(box).toOpaque()
            box.buffer.withUnsafeMutableBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                IOHIDDeviceRegisterInputReportCallback(dev, base, ptr.count, { context, _, _, _, _, report, length in
                    guard let context else { return }
                    let box = Unmanaged<ReplyBox>.fromOpaque(context).takeUnretainedValue()
                    var slice = Array(UnsafeBufferPointer(start: report, count: length))
                    // Tolerate optional leading reportID 0 byte if present
                    if slice.count == 33 && slice[0] == 0x00 && slice[1] == box.expectedCmd {
                        slice.removeFirst()
                    }
                    if AulaSC580Protocol.isValidReply(slice, expectedCmd: box.expectedCmd) {
                        box.reply = Array(slice.prefix(AulaSC580Protocol.reportLength))
                        CFRunLoopStop(CFRunLoopGetCurrent())
                    }
                }, ctx)
            }

            let sr = tx.withUnsafeBufferPointer { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
                return IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0, base, tx.count)
            }
            if sr == kIOReturnSuccess {
                CFRunLoopRunInMode(.defaultMode, 0.45, false)
            }
            IOHIDDeviceUnscheduleFromRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)

            if let rx = box.reply {
                let status = rx[1]
                if status == 0x00 { return rx }
                if status == 0x02 { return nil } // mouse offline / asleep
                if attempt + 1 < attempts {
                    usleep(150_000)
                    continue
                }
                return nil
            }
            if attempt + 1 < attempts {
                usleep(120_000)
            }
        }
        return nil
    }

    static func queryAulaSC580(_ dev: IOHIDDevice) -> (battery: BatteryReading?, firmware: String?, dpi: Int?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, nil, nil, "无法打开狼蛛 AULA SC580 0xFF02 接口。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        var batt: BatteryReading? = nil
        var fw: String? = nil
        var dpi: Int? = nil

        if let infoRx = aulaSC580RoundTrip(dev, tx: AulaSC580Protocol.makeGetInfo(), expectedCmd: AulaSC580Protocol.cmdGetInfo),
           let info = AulaSC580Protocol.parseDeviceInfo(infoRx) {
            batt = info.battery
            fw = "\(info.firmware) (\(info.sensorName))"
        }
        usleep(40_000)
        if let dpiRx = aulaSC580RoundTrip(dev, tx: AulaSC580Protocol.makeGetDpi(), expectedCmd: AulaSC580Protocol.cmdGetDpi),
           let parsed = AulaSC580Protocol.parseDpiConfig(dpiRx) {
            dpi = parsed.stages.first(where: { $0.stage == parsed.activeStage })?.dpiX
        }
        if batt != nil {
            return (batt, fw, dpi, "已通过狼蛛 AULA SC580 协议读取。")
        }
        return (nil, fw, dpi, "AULA SC580 接收器在线，未收到鼠标响应（请移动鼠标唤醒后重试）。")
    }

    static func readAulaSC580Settings(vid: Int, pid: Int, locationID: Int?) -> Result<MouseSettings, SettingsError> {
        guard let dev = findAulaSC580Device(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
        return readAulaSC580SettingsOpened(dev, vid: vid, pid: pid)
    }

    static func readAulaSC580SettingsOpened(_ dev: IOHIDDevice, vid: Int, pid: Int) -> Result<MouseSettings, SettingsError> {
        guard let dpiRx = aulaSC580RoundTrip(dev, tx: AulaSC580Protocol.makeGetDpi(), expectedCmd: AulaSC580Protocol.cmdGetDpi),
              let parsed = AulaSC580Protocol.parseDpiConfig(dpiRx) else {
            return .failure(.readFailed("未能读取 AULA SC580 当前 DPI 配置（请轻移鼠标唤醒后重试）"))
        }
        let cacheKey = BatteryHistoryStore.deviceKey(vid: vid, pid: pid)
        let usbHz: Int? = {
            let entry = extractEntry(dev)
            guard let us = entry.reportIntervalUs, us > 0 else { return nil }
            let hz = Int(round(1_000_000.0 / Double(us)))
            return [125, 250, 500, 1000].contains(hz) ? hz : 500
        }()
        let activeEntry = parsed.stages.first(where: { $0.stage == parsed.activeStage })
        return .success(MouseSettings(
            protocolSupport: .aulaSC580,
            profileId: 1,
            pollingRateHz: aulaLastPollingHz[cacheKey] ?? usbHz ?? 500,
            activeDpiStage: parsed.activeStage,
            activeDpiX: activeEntry?.dpiX,
            activeDpiY: activeEntry?.dpiY,
            dpiStages: parsed.stages,
            autoSleepEnabled: nil,
            sleepTimeSeconds: aulaLastSleepSeconds[cacheKey] ?? 360,
            capabilities: .aulaSC580
        ))
    }

    static func setAulaSC580PollingRate(vid: Int, pid: Int, locationID: Int?, hz: Int) -> Result<MouseSettings, SettingsError> {
        guard let tx = AulaSC580Protocol.makeSetPollingRate(hz: hz) else {
            return .failure(.invalidParameter("AULA SC580 回报率仅支持 125 / 250 / 500 / 1000 Hz"))
        }
        guard let dev = findAulaSC580Device(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        guard aulaSC580RoundTrip(dev, tx: tx, expectedCmd: AulaSC580Protocol.cmdSetRate) != nil else {
            return .failure(.writeFailed("AULA SC580 未确认回报率写入（请确认鼠标已唤醒）"))
        }
        let cacheKey = BatteryHistoryStore.deviceKey(vid: vid, pid: pid)
        aulaLastPollingHz[cacheKey] = hz
        usleep(60_000)
        return readAulaSC580SettingsOpened(dev, vid: vid, pid: pid)
    }

    static func setAulaSC580ActiveDpiStage(vid: Int, pid: Int, locationID: Int?, stage: Int) -> Result<MouseSettings, SettingsError> {
        guard let dev = findAulaSC580Device(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let beforeRes = readAulaSC580SettingsOpened(dev, vid: vid, pid: pid)
        guard case .success(let before) = beforeRes else { return beforeRes }
        let sorted = before.dpiStages.sorted { $0.stage < $1.stage }
        guard (1...sorted.count).contains(stage) else {
            return .failure(.invalidParameter("档位需在 1...\(sorted.count) 之间"))
        }
        guard let tx = AulaSC580Protocol.makeSetDpi(stages: sorted.map(\.dpiX), activeStageOneBased: stage) else {
            return .failure(.invalidParameter("DPI 档位数据无效"))
        }
        guard aulaSC580RoundTrip(dev, tx: tx, expectedCmd: AulaSC580Protocol.cmdSetDpi) != nil else {
            return .failure(.writeFailed("AULA SC580 未确认 DPI 档位切换"))
        }
        usleep(70_000)
        let afterRes = readAulaSC580SettingsOpened(dev, vid: vid, pid: pid)
        guard case .success(let after) = afterRes else { return afterRes }
        guard after.activeDpiStage == stage else {
            return .failure(.verificationFailed("目标第 \(stage) 档，回读为第 \(after.activeDpiStage.map(String.init) ?? "?") 档"))
        }
        return .success(after)
    }

    static func setAulaSC580DpiStageValue(vid: Int, pid: Int, locationID: Int?, stage: Int, dpi: Int) -> Result<MouseSettings, SettingsError> {
        let snapped = AulaSC580Protocol.snapDpi(dpi)
        guard let dev = findAulaSC580Device(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let beforeRes = readAulaSC580SettingsOpened(dev, vid: vid, pid: pid)
        guard case .success(let before) = beforeRes else { return beforeRes }
        var values = before.dpiStages.sorted { $0.stage < $1.stage }.map(\.dpiX)
        guard (1...values.count).contains(stage) else {
            return .failure(.invalidParameter("档位需在 1...\(values.count) 之间"))
        }
        values[stage - 1] = snapped
        let activeStage = before.activeDpiStage ?? stage
        guard let tx = AulaSC580Protocol.makeSetDpi(stages: values, activeStageOneBased: activeStage) else {
            return .failure(.invalidParameter("AULA SC580 DPI 需在 50–12000 之间"))
        }
        guard aulaSC580RoundTrip(dev, tx: tx, expectedCmd: AulaSC580Protocol.cmdSetDpi) != nil else {
            return .failure(.writeFailed("AULA SC580 未确认 DPI 写入"))
        }
        usleep(70_000)
        let afterRes = readAulaSC580SettingsOpened(dev, vid: vid, pid: pid)
        guard case .success(let after) = afterRes else { return afterRes }
        if let updated = after.dpiStages.first(where: { $0.stage == stage }), updated.dpiX == snapped {
            return .success(after)
        }
        return .failure(.verificationFailed("目标档位 \(stage) 为 \(snapped) DPI，回读不匹配"))
    }

    static func setAulaSC580Sleep(vid: Int, pid: Int, locationID: Int?, seconds: Int?) -> Result<MouseSettings, SettingsError> {
        guard let seconds else {
            return .failure(.invalidParameter("AULA SC580 请直接指定休眠时间（3–10 分钟 / 180–600 秒）"))
        }
        guard let tx = AulaSC580Protocol.makeSetSleep(seconds: seconds, wakeOnMove: true) else {
            return .failure(.invalidParameter("AULA SC580 休眠时间仅支持 180–600 秒（3–10 分钟）"))
        }
        guard let dev = findAulaSC580Device(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        guard aulaSC580RoundTrip(dev, tx: tx, expectedCmd: AulaSC580Protocol.cmdSetWireless) != nil else {
            return .failure(.writeFailed("AULA SC580 未确认休眠时间写入"))
        }
        let roundedSeconds = min(max((seconds + 30) / 60, AulaSC580Protocol.sleepMinMinutes), AulaSC580Protocol.sleepMaxMinutes) * 60
        let cacheKey = BatteryHistoryStore.deviceKey(vid: vid, pid: pid)
        aulaLastSleepSeconds[cacheKey] = roundedSeconds
        usleep(60_000)
        return readAulaSC580SettingsOpened(dev, vid: vid, pid: pid)
    }

}
