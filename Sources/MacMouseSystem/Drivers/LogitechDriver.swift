import Foundation
import IOKit
import IOKit.hid
import MacMouseCore

extension SystemScanner {
    // MARK: - Logitech HID++ 2.0 (Public Official Spec)

    static func findLogitechHidppDevice(vid: Int, pid: Int, locationID: Int?) -> (IOHIDDevice, Bool)? {
        for dev in enumerateHidDevices() {
            let entry = extractEntry(dev)
            guard entry.vid == vid, entry.pid == pid,
                  entry.primaryUsagePage == 0xFF00,
                  (entry.maxOutputSize >= 20 || entry.maxInputSize >= 20) else { continue }
            if let locationID, let devLoc = entry.locationID, devLoc != locationID { continue }
            let lower = "\(entry.manufacturer) \(entry.product)".lowercased()
            let isReceiver = lower.contains("receiver") || lower.contains("unifying") || lower.contains("bolt") || lower.contains("lightspeed")
            return (dev, isReceiver)
        }
        return nil
    }

    static func logitechRoundTrip(
        _ dev: IOHIDDevice,
        tx: [UInt8],
        devIndex: UInt8,
        featureIndex: UInt8,
        functionID: UInt8,
        timeoutSec: Double = 0.25
    ) -> [UInt8]? {
        final class HidppReplyBox {
            let devIndex: UInt8
            let featureIndex: UInt8
            let functionID: UInt8
            var reply: [UInt8]? = nil
            var failed = false
            var buffer = [UInt8](repeating: 0, count: 64)
            init(devIndex: UInt8, featureIndex: UInt8, functionID: UInt8) {
                self.devIndex = devIndex
                self.featureIndex = featureIndex
                self.functionID = functionID
            }
        }
        guard let runLoop = CFRunLoopGetCurrent() else { return nil }
        let box = HidppReplyBox(devIndex: devIndex, featureIndex: featureIndex, functionID: functionID)
        IOHIDDeviceScheduleWithRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
        let ctx = Unmanaged.passUnretained(box).toOpaque()
        box.buffer.withUnsafeMutableBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            IOHIDDeviceRegisterInputReportCallback(dev, base, ptr.count, { context, _, _, _, _, report, length in
                guard let context else { return }
                let box = Unmanaged<HidppReplyBox>.fromOpaque(context).takeUnretainedValue()
                let slice = Array(UnsafeBufferPointer(start: report, count: length))
                if slice.count >= 4 && slice[1] == box.devIndex && LogitechHidppProtocol.isErrorReply(slice) {
                    box.failed = true
                    CFRunLoopStop(CFRunLoopGetCurrent())
                    return
                }
                if LogitechHidppProtocol.matchesReply(slice, devIndex: box.devIndex, featureIndex: box.featureIndex, functionID: box.functionID) {
                    box.reply = slice
                    CFRunLoopStop(CFRunLoopGetCurrent())
                }
            }, ctx)
        }
        defer {
            IOHIDDeviceUnscheduleFromRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
        }

        let setRes = tx.withUnsafeBufferPointer { ptr -> IOReturn in
            guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(LogitechHidppProtocol.reportIDLong), base, tx.count)
        }
        guard setRes == kIOReturnSuccess else { return nil }
        CFRunLoopRunInMode(.defaultMode, timeoutSec, false)
        return box.failed ? nil : box.reply
    }

    static func discoverLogitechDevIndex(_ dev: IOHIDDevice, isReceiver: Bool) -> UInt8? {
        let candidates: [UInt8] = isReceiver ? [0x01, 0x02, 0x03, 0xFF] : [0xFF, 0x01]
        for idx in candidates {
            let ping = LogitechHidppProtocol.makeLongRequest(devIndex: idx, featureIndex: 0x00, functionID: 0x01, params: [0x00, 0x00, 0xAA])
            if let rx = logitechRoundTrip(dev, tx: ping, devIndex: idx, featureIndex: 0x00, functionID: 0x01, timeoutSec: 0.16),
               rx.count >= 7, rx[6] == 0xAA {
                return idx
            }
        }
        return nil
    }

    static func resolveLogitechFeature(_ dev: IOHIDDevice, devIndex: UInt8, featureID: UInt16) -> UInt8? {
        let tx = LogitechHidppProtocol.makeGetFeatureIndex(devIndex: devIndex, featureID: featureID)
        guard let rx = logitechRoundTrip(dev, tx: tx, devIndex: devIndex, featureIndex: 0x00, functionID: 0x00) else {
            return nil
        }
        return LogitechHidppProtocol.parseFeatureIndex(rx, devIndex: devIndex)
    }

    static func queryLogitechHidpp(
        _ dev: IOHIDDevice,
        isReceiver: Bool
    ) -> (battery: BatteryReading?, pollingHz: Int?, dpi: Int?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, nil, nil, "无法打开罗技 HID++ 接口（可能被 Logi Options+ 独占）。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        guard let devIdx = discoverLogitechDevIndex(dev, isReceiver: isReceiver) else {
            return (nil, nil, nil, "未收到罗技 HID++ 2.0 应答（鼠标可能处于休眠或为旧版 HID++ 1.0）。")
        }

        var battery: BatteryReading? = nil
        if let fUnified = resolveLogitechFeature(dev, devIndex: devIdx, featureID: LogitechHidppProtocol.featUnifiedBattery) {
            let tx = LogitechHidppProtocol.makeLongRequest(devIndex: devIdx, featureIndex: fUnified, functionID: 0x01)
            if let rx = logitechRoundTrip(dev, tx: tx, devIndex: devIdx, featureIndex: fUnified, functionID: 0x01) {
                battery = LogitechHidppProtocol.parseUnifiedBattery(rx, devIndex: devIdx, featureIndex: fUnified)
            }
        }
        if battery == nil, let fBatt = resolveLogitechFeature(dev, devIndex: devIdx, featureID: LogitechHidppProtocol.featBatteryStatus) {
            let tx = LogitechHidppProtocol.makeLongRequest(devIndex: devIdx, featureIndex: fBatt, functionID: 0x00)
            if let rx = logitechRoundTrip(dev, tx: tx, devIndex: devIdx, featureIndex: fBatt, functionID: 0x00) {
                battery = LogitechHidppProtocol.parseBatteryStatus(rx, devIndex: devIdx, featureIndex: fBatt)
            }
        }
        if battery == nil, let fVolt = resolveLogitechFeature(dev, devIndex: devIdx, featureID: LogitechHidppProtocol.featBatteryVoltage) {
            let tx = LogitechHidppProtocol.makeLongRequest(devIndex: devIdx, featureIndex: fVolt, functionID: 0x00)
            if let rx = logitechRoundTrip(dev, tx: tx, devIndex: devIdx, featureIndex: fVolt, functionID: 0x00) {
                battery = LogitechHidppProtocol.parseBatteryVoltage(rx, devIndex: devIdx, featureIndex: fVolt)
            }
        }

        var dpi: Int? = nil
        if let fDpi = resolveLogitechFeature(dev, devIndex: devIdx, featureID: LogitechHidppProtocol.featAdjustableDpi) {
            let tx = LogitechHidppProtocol.makeLongRequest(devIndex: devIdx, featureIndex: fDpi, functionID: 0x02, params: [0x00])
            if let rx = logitechRoundTrip(dev, tx: tx, devIndex: devIdx, featureIndex: fDpi, functionID: 0x02) {
                dpi = LogitechHidppProtocol.parseCurrentDpi(rx, devIndex: devIdx, featureIndex: fDpi)
            }
        }

        var hz: Int? = nil
        if let fRate = resolveLogitechFeature(dev, devIndex: devIdx, featureID: LogitechHidppProtocol.featReportRate) {
            let tx = LogitechHidppProtocol.makeLongRequest(devIndex: devIdx, featureIndex: fRate, functionID: 0x01)
            if let rx = logitechRoundTrip(dev, tx: tx, devIndex: devIdx, featureIndex: fRate, functionID: 0x01) {
                hz = LogitechHidppProtocol.parseReportRateHz(rx, devIndex: devIdx, featureIndex: fRate)
            }
        }

        return (battery, hz, dpi, battery != nil ? "已通过罗技 HID++ 2.0 读取。" : "已连接罗技 HID++ 2.0 设备。")
    }

    static func readLogitechSettings(vid: Int, pid: Int, locationID: Int?) -> Result<MouseSettings, SettingsError> {
        guard let (dev, isReceiver) = findLogitechHidppDevice(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
        return readLogitechSettingsOpened(dev, isReceiver: isReceiver)
    }

    static func readLogitechSettingsOpened(_ dev: IOHIDDevice, isReceiver: Bool) -> Result<MouseSettings, SettingsError> {
        guard let devIdx = discoverLogitechDevIndex(dev, isReceiver: isReceiver) else {
            return .failure(.readFailed("未能与罗技 HID++ 2.0 鼠标建立通信（请轻移鼠标唤醒）"))
        }

        var dpiMin = 200, dpiMax = 8000, dpiStep = 50
        var curDpi: Int? = nil
        var supportsDpi = false
        if let fDpi = resolveLogitechFeature(dev, devIndex: devIdx, featureID: LogitechHidppProtocol.featAdjustableDpi) {
            supportsDpi = true
            let listTx = LogitechHidppProtocol.makeLongRequest(devIndex: devIdx, featureIndex: fDpi, functionID: 0x01, params: [0x00])
            if let rx = logitechRoundTrip(dev, tx: listTx, devIndex: devIdx, featureIndex: fDpi, functionID: 0x01),
               let parsed = LogitechHidppProtocol.parseDpiList(rx, devIndex: devIdx, featureIndex: fDpi) {
                dpiMin = parsed.min; dpiMax = parsed.max; dpiStep = parsed.step
            }
            let getTx = LogitechHidppProtocol.makeLongRequest(devIndex: devIdx, featureIndex: fDpi, functionID: 0x02, params: [0x00])
            if let rx = logitechRoundTrip(dev, tx: getTx, devIndex: devIdx, featureIndex: fDpi, functionID: 0x02) {
                curDpi = LogitechHidppProtocol.parseCurrentDpi(rx, devIndex: devIdx, featureIndex: fDpi)
            }
        }

        var supportedRates: [Int] = []
        var curHz: Int? = nil
        if let fRate = resolveLogitechFeature(dev, devIndex: devIdx, featureID: LogitechHidppProtocol.featReportRate) {
            let listTx = LogitechHidppProtocol.makeLongRequest(devIndex: devIdx, featureIndex: fRate, functionID: 0x00)
            if let rx = logitechRoundTrip(dev, tx: listTx, devIndex: devIdx, featureIndex: fRate, functionID: 0x00) {
                supportedRates = LogitechHidppProtocol.parseReportRateList(rx, devIndex: devIdx, featureIndex: fRate)
            }
            let getTx = LogitechHidppProtocol.makeLongRequest(devIndex: devIdx, featureIndex: fRate, functionID: 0x01)
            if let rx = logitechRoundTrip(dev, tx: getTx, devIndex: devIdx, featureIndex: fRate, functionID: 0x01) {
                curHz = LogitechHidppProtocol.parseReportRateHz(rx, devIndex: devIdx, featureIndex: fRate)
            }
        }

        let stages: [DpiStageEntry] = curDpi.map { [DpiStageEntry(stage: 1, dpiX: $0, dpiY: $0)] } ?? []
        let caps = SettingsCapabilities.logitechHidpp(
            supportedRates: supportedRates,
            supportsDpi: supportsDpi,
            dpiMin: dpiMin,
            dpiMax: dpiMax,
            dpiStep: dpiStep
        )
        return .success(MouseSettings(
            protocolSupport: .logitechHidpp,
            profileId: 1,
            pollingRateHz: curHz,
            activeDpiStage: stages.isEmpty ? nil : 1,
            activeDpiX: curDpi,
            activeDpiY: curDpi,
            dpiStages: stages,
            capabilities: caps
        ))
    }

    static func setLogitechPollingRate(vid: Int, pid: Int, locationID: Int?, hz: Int) -> Result<MouseSettings, SettingsError> {
        guard let (dev, isReceiver) = findLogitechHidppDevice(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
        guard let devIdx = discoverLogitechDevIndex(dev, isReceiver: isReceiver),
              let fRate = resolveLogitechFeature(dev, devIndex: devIdx, featureID: LogitechHidppProtocol.featReportRate) else {
            return .failure(.unsupportedProtocol("该罗技鼠标未开放 HID++ 2.0 回报率特征 (0x8060)"))
        }
        guard let tx = LogitechHidppProtocol.makeSetReportRate(devIndex: devIdx, featureIndex: fRate, hz: hz) else {
            return .failure(.invalidParameter("罗技 HID++ 0x8060 仅支持 125/250/500/1000 Hz"))
        }
        guard logitechRoundTrip(dev, tx: tx, devIndex: devIdx, featureIndex: fRate, functionID: 0x02) != nil else {
            return .failure(.writeFailed("罗技鼠标未确认回报率写入"))
        }
        usleep(50_000)
        return readLogitechSettingsOpened(dev, isReceiver: isReceiver)
    }

    static func setLogitechDpi(vid: Int, pid: Int, locationID: Int?, dpi: Int) -> Result<MouseSettings, SettingsError> {
        guard let (dev, isReceiver) = findLogitechHidppDevice(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
        guard let devIdx = discoverLogitechDevIndex(dev, isReceiver: isReceiver),
              let fDpi = resolveLogitechFeature(dev, devIndex: devIdx, featureID: LogitechHidppProtocol.featAdjustableDpi) else {
            return .failure(.unsupportedProtocol("该罗技鼠标未开放 HID++ 2.0 DPI 调节特征 (0x2201)"))
        }
        guard let tx = LogitechHidppProtocol.makeSetDpi(devIndex: devIdx, featureIndex: fDpi, dpi: dpi) else {
            return .failure(.invalidParameter("DPI 数值超出范围"))
        }
        guard logitechRoundTrip(dev, tx: tx, devIndex: devIdx, featureIndex: fDpi, functionID: 0x03) != nil else {
            return .failure(.writeFailed("罗技鼠标未确认 DPI 写入"))
        }
        usleep(50_000)
        return readLogitechSettingsOpened(dev, isReceiver: isReceiver)
    }

}
