import Foundation
import IOKit
import IOKit.hid
import MacMouseCore

extension SystemScanner {
    static func queryXiaomiX1(
        _ dev: IOHIDDevice,
        isDongle: Bool,
        isWired: Bool
    ) -> (battery: BatteryReading?, firmware: String?, pollingHz: Int?, dpiX: Int?, dpiY: Int?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, nil, nil, nil, nil, "无法打开 X1 MI_02 (0xFFFF) 接口，请检查是否被其他程序独占。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        func roundTrip(cat: UInt8, cmd: UInt8, lenField: UInt8, args: [UInt8] = [], waitUs: UInt32? = nil) -> [UInt8]? {
            let tx = XiaomiX1Protocol.makeFrame(category: cat, cmd: cmd, lenField: lenField, isDongle: isDongle, args: args)
            let delayUs = waitUs ?? (isDongle ? 55_000 : 12_000)
            for attempt in 0..<3 {
                let sr = tx.withUnsafeBufferPointer { ptr -> IOReturn in
                    guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
                    return IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, base, tx.count)
                }
                guard sr == kIOReturnSuccess else { return nil }
                usleep(delayUs)
                var rx = [UInt8](repeating: 0, count: XiaomiX1Protocol.reportLength)
                var len = rx.count
                let gr = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 0, &rx, &len)
                guard gr == kIOReturnSuccess, len >= 64 else { return nil }
                let slice = Array(rx.prefix(len))
                if XiaomiX1Protocol.isAckOk(slice, category: cat, cmd: cmd) {
                    return slice
                }
                if attempt < 2 {
                    usleep(45_000)
                }
            }
            return nil
        }

        let profileReply = roundTrip(cat: XiaomiX1Protocol.catProfile, cmd: XiaomiX1Protocol.cmdActiveProfile, lenField: 0x06)
        let profileByte = UInt8(profileReply.flatMap { XiaomiX1Protocol.parseActiveProfileID($0) } ?? 1)
        let battReply = roundTrip(cat: XiaomiX1Protocol.catPower, cmd: XiaomiX1Protocol.cmdBatteryLevel, lenField: 0x01)
        let chgReply = roundTrip(cat: XiaomiX1Protocol.catPower, cmd: XiaomiX1Protocol.cmdChargerStatus, lenField: 0x01)
        let fwReply = roundTrip(cat: XiaomiX1Protocol.catSystem, cmd: XiaomiX1Protocol.cmdFwVersion, lenField: 0x04)
        let rateReply = roundTrip(cat: XiaomiX1Protocol.catSystem, cmd: XiaomiX1Protocol.cmdPollingRate, lenField: 0x02, args: [profileByte])
        let dpiReply = roundTrip(cat: XiaomiX1Protocol.catDPI, cmd: XiaomiX1Protocol.cmdActiveDPI, lenField: 0x05, args: [profileByte])

        let pct = battReply.flatMap { XiaomiX1Protocol.parseBatteryLevel($0) }
        let chgRaw = chgReply.flatMap { XiaomiX1Protocol.parseChargerRaw($0) }
        let fw = fwReply.flatMap { XiaomiX1Protocol.parseFirmwareVersion($0) }
        let hz = rateReply.flatMap { XiaomiX1Protocol.parsePollingRateHz($0) }
        let dpi = dpiReply.flatMap { XiaomiX1Protocol.parseActiveDPI($0) }

        if let pct {
            let (chargeState, note) = XiaomiX1Protocol.decodeChargeState(raw: chgRaw, percent: pct, isWired: isWired)
            let rawSummary = [
                battReply.map { "0x81:" + HexUtil.format(Array($0.prefix(8))) },
                chgReply.map { "0x83:" + HexUtil.format(Array($0.prefix(8))) },
            ].compactMap { $0 }.joined(separator: " | ")
            let reading = BatteryReading(
                percent: pct,
                chargeState: chargeState,
                rawStatus: chgRaw,
                temperatureC: nil,
                source: "Xiaomi X1 官方只读协议 (MI_02 0x08/0x81+0x83)",
                rawHex: rawSummary,
                note: note
            )
            return (reading, fw, hz, dpi?.x, dpi?.y, "读取成功。")
        }

        let offlineMsg = isDongle
            ? "2.4G 接收器在线，但鼠标未响应电量查询（可能已关机/休眠或当前正走 USB 有线连接）。"
            : "未能从 X1 有线接口读取到有效电量响应。"
        return (nil, fw, hz, dpi?.x, dpi?.y, offlineMsg)
    }

    static func queryYuemiFFEF(_ dev: IOHIDDevice, preferredDev: UInt8) -> (battery: BatteryReading?, firmware: String?, serial: String?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, nil, nil, "无法打开 0xFFEF 接口（请检查权限或是否有其他程序占用）。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let devOrder: [UInt8] = preferredDev == 0 ? [0, 1] : [1, 0]
        var lastMessage = "接收器未返回有效电量（可能鼠标关机/休眠）。"
        var chosenDev: UInt8? = nil
        var battery: BatteryReading? = nil

        for devID in devOrder {
            let tx = YuemiFFEFProtocol.makeQuery(devID: devID, cmd: YuemiFFEFProtocol.cmdBattery)
            let setRes = tx.withUnsafeBufferPointer { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
                return IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, CFIndex(YuemiFFEFProtocol.reportID), base, tx.count)
            }
            guard setRes == kIOReturnSuccess else {
                lastMessage = String(format: "发送 0xFFEF 查询失败 (0x%08X)。", setRes)
                continue
            }
            var gotOffline = false
            for _ in 0..<5 {
                usleep(50_000)
                var rx = [UInt8](repeating: 0, count: YuemiFFEFProtocol.reportLength)
                rx[0] = YuemiFFEFProtocol.reportID
                var len = rx.count
                let getRes = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, CFIndex(YuemiFFEFProtocol.reportID), &rx, &len)
                guard getRes == kIOReturnSuccess, len > 0 else { break }
                let slice = Array(rx.prefix(len))
                switch YuemiFFEFProtocol.parseBatteryReply(slice) {
                case .ok(let reading):
                    battery = reading
                    chosenDev = devID
                    lastMessage = "读取成功。"
                case .busy:
                    continue
                case .offline:
                    gotOffline = true
                    lastMessage = "接收器在线，但配对的鼠标当前离线/正在有线连接。"
                case .invalid:
                    lastMessage = "收到响应但格式不匹配。"
                }
                if battery != nil || gotOffline { break }
            }
            if battery != nil { break }
        }

        var firmware: String? = nil
        var serial: String? = nil
        if let devID = chosenDev {
            if let rx = roundTripFFEF(dev, devID: devID, cmd: YuemiFFEFProtocol.cmdVersion) {
                firmware = YuemiFFEFProtocol.parseVersionReply(rx)
            }
            if let rx = roundTripFFEF(dev, devID: devID, cmd: YuemiFFEFProtocol.cmdSerial) {
                serial = YuemiFFEFProtocol.parseSerialReply(rx)
            }
        }
        return (battery, firmware, serial, lastMessage)
    }

    static func roundTripFFEF(_ dev: IOHIDDevice, devID: UInt8, cmd: UInt8, payload: [UInt8] = [], waitUs: UInt32 = 50_000) -> [UInt8]? {
        let tx = YuemiFFEFProtocol.makeQuery(devID: devID, cmd: cmd, payload: payload)
        let setRes = tx.withUnsafeBufferPointer { ptr -> IOReturn in
            guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, CFIndex(YuemiFFEFProtocol.reportID), base, tx.count)
        }
        guard setRes == kIOReturnSuccess else { return nil }
        for _ in 0..<4 {
            usleep(waitUs)
            var rx = [UInt8](repeating: 0, count: YuemiFFEFProtocol.reportLength)
            rx[0] = YuemiFFEFProtocol.reportID
            var len = rx.count
            let getRes = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, CFIndex(YuemiFFEFProtocol.reportID), &rx, &len)
            guard getRes == kIOReturnSuccess, len >= 4 else { return nil }
            if (rx[1] >> 4) == 1 { continue }
            return Array(rx.prefix(len))
        }
        return nil
    }


    static func findX1Device(vid: Int, pid: Int, locationID: Int?) -> (IOHIDDevice, Bool)? {
        for dev in enumerateHidDevices() {
            let entry = extractEntry(dev)
            guard entry.vid == vid, entry.pid == pid, entry.primaryUsagePage == 0xFFFF, entry.maxFeatureSize >= 64 else {
                continue
            }
            if let locationID, let devLoc = entry.locationID, devLoc != locationID {
                continue
            }
            let isDongle = (pid == 0x50A5 || pid == 0x50A7)
            return (dev, isDongle)
        }
        return nil
    }

    static func findFFEFDevice(vid: Int, pid: Int, locationID: Int?) -> (IOHIDDevice, UInt8)? {
        for dev in enumerateHidDevices() {
            let entry = extractEntry(dev)
            guard entry.vid == vid, entry.pid == pid, entry.primaryUsagePage == 0xFFEF, entry.maxFeatureSize >= 64 else {
                continue
            }
            if let locationID, let devLoc = entry.locationID, devLoc != locationID {
                continue
            }
            let preferredDev: UInt8 = (pid == 0x5110) ? 0 : 1
            return (dev, preferredDev)
        }
        return nil
    }

    static func x1RoundTrip(
        _ dev: IOHIDDevice,
        category: UInt8,
        cmd: UInt8,
        lenField: UInt8,
        isDongle: Bool,
        args: [UInt8] = [],
        waitUs: UInt32? = nil
    ) -> [UInt8]? {
        let tx = XiaomiX1Protocol.makeFrame(category: category, cmd: cmd, lenField: lenField, isDongle: isDongle, args: args)
        let delayUs = waitUs ?? (isDongle ? 60_000 : 15_000)
        for attempt in 0..<3 {
            let sr = tx.withUnsafeBufferPointer { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
                return IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, base, tx.count)
            }
            guard sr == kIOReturnSuccess else { return nil }
            usleep(delayUs)
            var rx = [UInt8](repeating: 0, count: XiaomiX1Protocol.reportLength)
            var len = rx.count
            let gr = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 0, &rx, &len)
            guard gr == kIOReturnSuccess, len >= 64 else { return nil }
            let slice = Array(rx.prefix(len))
            if XiaomiX1Protocol.isAckOk(slice, category: category, cmd: cmd) {
                return slice
            }
            if attempt < 2 {
                usleep(45_000)
            }
        }
        return nil
    }

    static func x1WriteFrame(
        _ dev: IOHIDDevice,
        tx: [UInt8],
        category: UInt8,
        cmd: UInt8,
        isDongle: Bool
    ) -> Bool {
        let delayUs: UInt32 = isDongle ? 85_000 : 25_000
        for attempt in 0..<2 {
            let sr = tx.withUnsafeBufferPointer { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
                return IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, base, tx.count)
            }
            guard sr == kIOReturnSuccess else { return false }
            usleep(delayUs)
            var rx = [UInt8](repeating: 0, count: XiaomiX1Protocol.reportLength)
            var len = rx.count
            let gr = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 0, &rx, &len)
            guard gr == kIOReturnSuccess, len >= 64 else { return false }
            let slice = Array(rx.prefix(len))
            if XiaomiX1Protocol.isAckOk(slice, category: category, cmd: cmd) {
                return true
            }
            if attempt == 0 {
                usleep(60_000)
            }
        }
        return false
    }

    static func readX1SettingsOpened(_ dev: IOHIDDevice, isDongle: Bool) -> Result<MouseSettings, SettingsError> {
        let profileId = x1RoundTrip(dev, category: XiaomiX1Protocol.catProfile, cmd: XiaomiX1Protocol.cmdActiveProfile, lenField: 0x06, isDongle: isDongle)
            .flatMap { XiaomiX1Protocol.parseActiveProfileID($0) } ?? 1
        let p = UInt8(profileId)

        let rateHz = x1RoundTrip(dev, category: XiaomiX1Protocol.catSystem, cmd: XiaomiX1Protocol.cmdPollingRate, lenField: 0x02, isDongle: isDongle, args: [p])
            .flatMap { XiaomiX1Protocol.parsePollingRateHz($0) }
        let dpiAll = x1RoundTrip(dev, category: XiaomiX1Protocol.catDPI, cmd: XiaomiX1Protocol.cmdDpiAllData, lenField: 0x38, isDongle: isDongle, args: [p])
            .flatMap { XiaomiX1Protocol.parseDpiAllData($0) }
        let activeDpi = x1RoundTrip(dev, category: XiaomiX1Protocol.catDPI, cmd: XiaomiX1Protocol.cmdActiveDPI, lenField: 0x05, isDongle: isDongle, args: [p])
            .flatMap { XiaomiX1Protocol.parseActiveDPI($0) }
        let activeStage = dpiAll?.activeStage ?? x1RoundTrip(dev, category: XiaomiX1Protocol.catDPI, cmd: XiaomiX1Protocol.cmdDpiStage, lenField: 0x02, isDongle: isDongle, args: [p])
            .flatMap { XiaomiX1Protocol.parseDpiStage($0) }

        let autoSleep = x1RoundTrip(dev, category: XiaomiX1Protocol.catPower, cmd: XiaomiX1Protocol.cmdAutoSleep, lenField: 0x02, isDongle: isDongle, args: [p])
            .flatMap { XiaomiX1Protocol.parseAutoSleep($0) }
        let sleepSec = x1RoundTrip(dev, category: XiaomiX1Protocol.catPower, cmd: XiaomiX1Protocol.cmdSleepTime, lenField: 0x03, isDongle: isDongle, args: [p])
            .flatMap { XiaomiX1Protocol.parseSleepTimeSeconds($0) }
        let lodMm = x1RoundTrip(dev, category: XiaomiX1Protocol.catSensor, cmd: XiaomiX1Protocol.cmdSensorLift, lenField: 0x03, isDongle: isDongle, args: [p, 0x00])
            .flatMap { XiaomiX1Protocol.parseSensorLiftMm($0) }
        let ripple = x1RoundTrip(dev, category: XiaomiX1Protocol.catSensor, cmd: XiaomiX1Protocol.cmdSensorRipple, lenField: 0x02, isDongle: isDongle, args: [p])
            .flatMap { XiaomiX1Protocol.parseSensorBool($0, cmd: XiaomiX1Protocol.cmdSensorRipple) }
        let angleSnap = x1RoundTrip(dev, category: XiaomiX1Protocol.catSensor, cmd: XiaomiX1Protocol.cmdSensorAngleSnap, lenField: 0x02, isDongle: isDongle, args: [p, 0x00])
            .flatMap { XiaomiX1Protocol.parseSensorBool($0, cmd: XiaomiX1Protocol.cmdSensorAngleSnap) }
        let motionSync = x1RoundTrip(dev, category: XiaomiX1Protocol.catSensor, cmd: XiaomiX1Protocol.cmdSensorMotionSync, lenField: 0x02, isDongle: isDongle, args: [p])
            .flatMap { XiaomiX1Protocol.parseSensorBool($0, cmd: XiaomiX1Protocol.cmdSensorMotionSync) }

        guard rateHz != nil || dpiAll != nil || activeDpi != nil else {
            return .failure(.readFailed("鼠标未响应参数查询（请轻移鼠标唤醒后再试）"))
        }

        // Read DPI stage LED indicator colors (05 85)
        var stagesWithColors = dpiAll?.stages ?? []
        for idx in stagesWithColors.indices {
            let st = UInt8(stagesWithColors[idx].stage)
            if let rx = x1RoundTrip(dev, category: XiaomiX1Protocol.catDPI, cmd: XiaomiX1Protocol.cmdDpiColor, lenField: 0x06, isDongle: isDongle, args: [p, st]),
               let parsed = XiaomiX1Protocol.parseDpiStageColor(rx) {
                stagesWithColors[idx].colorRGB = parsed.rgb
            }
        }

        // Read X1 on-board button bindings 1..5 (04 81)
        var buttons: [OnboardButtonBinding] = []
        for btn: UInt8 in 1...5 {
            if let rx = x1RoundTrip(dev, category: XiaomiX1Protocol.catButton, cmd: XiaomiX1Protocol.cmdSingleButton, lenField: 0x06, isDongle: isDongle, args: [p, btn, 0]),
               let binding = XiaomiX1Protocol.parseSingleButton(rx) {
                buttons.append(binding)
            }
        }

        return .success(MouseSettings(
            protocolSupport: .xiaomiX1,
            profileId: profileId,
            pollingRateHz: rateHz,
            activeDpiStage: activeStage,
            activeDpiX: activeDpi?.x ?? stagesWithColors.first(where: { $0.stage == activeStage })?.dpiX,
            activeDpiY: activeDpi?.y ?? stagesWithColors.first(where: { $0.stage == activeStage })?.dpiY,
            dpiStages: stagesWithColors,
            autoSleepEnabled: autoSleep,
            sleepTimeSeconds: sleepSec,
            liftOffDistanceMm: lodMm,
            angleSnapping: angleSnap,
            motionSync: motionSync,
            rippleControl: ripple,
            onboardButtons: buttons,
            capabilities: .xiaomiX1
        ))
    }

    public static func setDpiStageColor(
        vid: Int,
        pid: Int,
        locationID: Int? = nil,
        stage: Int,
        r: UInt8,
        g: UInt8,
        b: UInt8
    ) -> Result<MouseSettings, SettingsError> {
        hidIoLock.lock()
        defer { hidIoLock.unlock() }

        guard let model = XiaomiCatalog.lookup(vid: vid, pid: pid), model.protocolSupport == .xiaomiX1 else {
            return .failure(.unsupportedProtocol("仅 XiaoMi Mouse X1/X2 支持板载 DPI 指示灯颜色修改"))
        }
        guard let (dev, isDongle) = findX1Device(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let beforeRes = readX1SettingsOpened(dev, isDongle: isDongle)
        guard case .success(let before) = beforeRes else { return beforeRes }
        guard let tx = XiaomiX1Protocol.makeSetDpiStageColor(profileId: before.profileId, stage: stage, r: r, g: g, b: b, isDongle: isDongle) else {
            return .failure(.invalidParameter("档位超出 1...6 范围"))
        }
        guard x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catDPI, cmd: XiaomiX1Protocol.cmdSetDpiColor, isDongle: isDongle) else {
            return .failure(.writeFailed("鼠标未确认指示灯颜色写入"))
        }
        usleep(55_000)
        let afterRes = readX1SettingsOpened(dev, isDongle: isDongle)
        guard case .success(let after) = afterRes else { return afterRes }
        if let updated = after.dpiStages.first(where: { $0.stage == stage }),
           updated.colorRGB == [r, g, b] {
            return .success(after)
        }
        return .failure(.verificationFailed("档位 \(stage) 指示灯颜色回读不一致"))
    }

    public static func setOnboardButton(
        vid: Int,
        pid: Int,
        locationID: Int? = nil,
        buttonIndex: Int,
        actionType: UInt8,
        code1: UInt8,
        code2: UInt8 = 0,
        code3: UInt8 = 0
    ) -> Result<MouseSettings, SettingsError> {
        hidIoLock.lock()
        defer { hidIoLock.unlock() }

        guard let model = XiaomiCatalog.lookup(vid: vid, pid: pid), model.protocolSupport == .xiaomiX1 else {
            return .failure(.unsupportedProtocol("仅 XiaoMi Mouse X1/X2 支持板载按键改键"))
        }
        guard buttonIndex != 1 || actionType != 0x00 else {
            return .failure(.invalidParameter("为防误锁，禁止禁用鼠标左键"))
        }
        guard let (dev, isDongle) = findX1Device(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let beforeRes = readX1SettingsOpened(dev, isDongle: isDongle)
        guard case .success(let before) = beforeRes else { return beforeRes }
        guard let tx = XiaomiX1Protocol.makeSetSingleButton(
            profileId: before.profileId,
            buttonIndex: buttonIndex,
            actionType: actionType,
            code1: code1,
            code2: code2,
            code3: code3,
            isDongle: isDongle
        ) else {
            return .failure(.invalidParameter("按键编号需在 1...5 之间"))
        }
        guard x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catButton, cmd: XiaomiX1Protocol.cmdSetSingleButton, isDongle: isDongle) else {
            return .failure(.writeFailed("鼠标未确认板载按键写入"))
        }
        usleep(55_000)
        let afterRes = readX1SettingsOpened(dev, isDongle: isDongle)
        guard case .success(let after) = afterRes else { return afterRes }
        if let updated = after.onboardButtons.first(where: { $0.buttonIndex == buttonIndex }),
           updated.actionType == actionType && updated.code1 == code1 {
            return .success(after)
        }
        return .failure(.verificationFailed("按键 \(buttonIndex) 写入后回读不一致"))
    }

    public static func resetOnboardButtons(vid: Int, pid: Int, locationID: Int? = nil) -> Result<MouseSettings, SettingsError> {
        hidIoLock.lock()
        defer { hidIoLock.unlock() }

        guard let model = XiaomiCatalog.lookup(vid: vid, pid: pid), model.protocolSupport == .xiaomiX1 else {
            return .failure(.unsupportedProtocol("仅 XiaoMi Mouse X1/X2 支持板载按键重置"))
        }
        guard let (dev, isDongle) = findX1Device(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let beforeRes = readX1SettingsOpened(dev, isDongle: isDongle)
        guard case .success(let before) = beforeRes else { return beforeRes }
        for btn in 1...5 {
            if let tx = XiaomiX1Protocol.makeSetSingleButton(
                profileId: before.profileId,
                buttonIndex: btn,
                actionType: 0x01,
                code1: UInt8(btn),
                isDongle: isDongle
            ) {
                _ = x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catButton, cmd: XiaomiX1Protocol.cmdSetSingleButton, isDongle: isDongle)
                usleep(35_000)
            }
        }
        usleep(50_000)
        return readX1SettingsOpened(dev, isDongle: isDongle)
    }

    static func ffefWriteFrame(_ dev: IOHIDDevice, tx: [UInt8]) -> Bool {
        let setRes = tx.withUnsafeBufferPointer { ptr -> IOReturn in
            guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, CFIndex(YuemiFFEFProtocol.reportID), base, tx.count)
        }
        guard setRes == kIOReturnSuccess else { return false }
        for _ in 0..<4 {
            usleep(60_000)
            var rx = [UInt8](repeating: 0, count: YuemiFFEFProtocol.reportLength)
            rx[0] = YuemiFFEFProtocol.reportID
            var len = rx.count
            let getRes = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, CFIndex(YuemiFFEFProtocol.reportID), &rx, &len)
            guard getRes == kIOReturnSuccess, len >= 4 else { return false }
            let slice = Array(rx.prefix(len))
            if YuemiFFEFProtocol.isWriteAck(slice) {
                return true
            }
        }
        return false
    }

    static func readFFEFSettingsOpened(_ dev: IOHIDDevice, preferredDev: UInt8) -> (MouseSettings, UInt8)? {
        let devOrder: [UInt8] = preferredDev == 0 ? [0, 1] : [1, 0]
        var activeDev: UInt8? = nil
        var profileId = 1
        for devID in devOrder {
            if let rx = roundTripFFEF(dev, devID: devID, cmd: YuemiFFEFProtocol.cmdProfileGet),
               let pidVal = YuemiFFEFProtocol.parseProfileReply(rx) {
                activeDev = devID
                profileId = pidVal
                break
            }
        }
        guard let devID = activeDev else { return nil }
        let p = UInt8(clamping: profileId)

        let rateInfo = roundTripFFEF(dev, devID: devID, cmd: YuemiFFEFProtocol.cmdPollingRate, payload: [p])
            .flatMap { YuemiFFEFProtocol.parsePollingRateReply($0) }
        let dpiModeInfo = roundTripFFEF(dev, devID: devID, cmd: YuemiFFEFProtocol.cmdDpiMode, payload: [p])
            .flatMap { YuemiFFEFProtocol.parseDpiModeReply($0) }

        var stages: [DpiStageEntry] = []
        let total = dpiModeInfo?.totalStages ?? 5
        for idx in 0..<total {
            if let rx = roundTripFFEF(dev, devID: devID, cmd: YuemiFFEFProtocol.cmdDpiGet, payload: [p, UInt8(idx)]),
               let entry = YuemiFFEFProtocol.parseDpiEntryReply(rx) {
                stages.append(entry)
            }
        }

        let settings = MouseSettings(
            protocolSupport: .yuemiFFEF,
            profileId: profileId,
            pollingRateHz: rateInfo?.hz,
            activeDpiStage: nil,
            activeDpiX: stages.first?.dpiX,
            activeDpiY: stages.first?.dpiY,
            dpiStages: stages,
            motionSync: rateInfo?.motionSync,
            m002RateMode: rateInfo?.mode,
            m002DpiMode: dpiModeInfo?.mode,
            capabilities: .yuemiFFEF
        )
        return (settings, devID)
    }


    static func queryYuemiFF03(_ dev: IOHIDDevice) -> (battery: BatteryReading?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, "无法打开 0xFF03 接口。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        final class ReplyBox {
            var payload: [UInt8]? = nil
            var buffer = [UInt8](repeating: 0, count: 64)
        }
        let box = ReplyBox()
        guard let runLoop = CFRunLoopGetCurrent() else {
            return (nil, "无法获取当前 RunLoop。")
        }
        IOHIDDeviceScheduleWithRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
        let ctx = Unmanaged.passUnretained(box).toOpaque()
        box.buffer.withUnsafeMutableBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            IOHIDDeviceRegisterInputReportCallback(dev, base, ptr.count, { context, _, _, _, _, report, length in
                guard let context else { return }
                let box = Unmanaged<ReplyBox>.fromOpaque(context).takeUnretainedValue()
                let slice = Array(UnsafeBufferPointer(start: report, count: length))
                if YuemiFF03Protocol.parseBatteryReply(slice) != nil {
                    box.payload = slice
                    CFRunLoopStop(CFRunLoopGetCurrent())
                }
            }, ctx)
        }
        defer {
            IOHIDDeviceUnscheduleFromRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
        }

        let tx = YuemiFF03Protocol.makeBatteryQuery()
        let setRes = tx.withUnsafeBufferPointer { ptr -> IOReturn in
            guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0, base, tx.count)
        }
        guard setRes == kIOReturnSuccess else {
            return (nil, String(format: "发送 0xFF03 查询失败 (0x%08X)。", setRes))
        }

        CFRunLoopRunInMode(.defaultMode, 0.45, false)
        if let payload = box.payload, let reading = YuemiFF03Protocol.parseBatteryReply(payload) {
            return (reading, "读取成功。")
        }
        return (nil, "0xFF03 未收到有效电量回复（鼠标可能休眠/关机）。")
    }

}
