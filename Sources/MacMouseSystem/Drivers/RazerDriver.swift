import Foundation
import IOKit
import IOKit.hid
import MacMouseCore

extension SystemScanner {
    // MARK: - Razer OpenRazer (90B Feature Report), CompX/VGN, SteelSeries

    static func findRazerDevice(vid: Int, pid: Int, locationID: Int?) -> IOHIDDevice? {
        var fallback: IOHIDDevice? = nil
        for dev in enumerateHidDevices() {
            let entry = extractEntry(dev)
            guard entry.vid == vid, entry.pid == pid else { continue }
            if let locationID, let devLoc = entry.locationID, devLoc != locationID { continue }
            if entry.maxFeatureSize >= 90 { return dev }
            if entry.primaryUsagePage >= 0xFF00 { fallback = dev }
        }
        return fallback
    }

    static func razerRoundTrip(_ dev: IOHIDDevice, tx: [UInt8]) -> [UInt8]? {
        let sr = tx.withUnsafeBufferPointer { ptr -> IOReturn in
            guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, base, tx.count)
        }
        guard sr == kIOReturnSuccess else { return nil }
        for _ in 0..<3 {
            usleep(35_000)
            var rx = [UInt8](repeating: 0, count: RazerProtocol.reportLength)
            var len = rx.count
            guard IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 0, &rx, &len) == kIOReturnSuccess,
                  len >= RazerProtocol.reportLength else { return nil }
            if rx[0] == 0x01 { continue } // busy
            return Array(rx.prefix(RazerProtocol.reportLength))
        }
        return nil
    }

    static func queryRazer(_ dev: IOHIDDevice) -> (battery: BatteryReading?, firmware: String?, pollingHz: Int?, dpi: (x: Int, y: Int)?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, nil, nil, nil, "无法打开雷蛇 HID 接口。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        var chosenTxID: UInt8 = 0x1F
        var pct: Int? = nil
        for txID: UInt8 in [0x1F, 0xFF] {
            if let rx = razerRoundTrip(dev, tx: RazerProtocol.makeGetBattery(txID: txID)),
               let p = RazerProtocol.parseBatteryPercent(rx) {
                pct = p
                chosenTxID = txID
                break
            }
        }
        let isCharging = razerRoundTrip(dev, tx: RazerProtocol.makeGetCharging(txID: chosenTxID))
            .flatMap { RazerProtocol.parseIsCharging($0) }
        let fw = razerRoundTrip(dev, tx: RazerProtocol.makeGetFirmware(txID: chosenTxID))
            .flatMap { RazerProtocol.parseFirmware($0) }
        let hz = razerRoundTrip(dev, tx: RazerProtocol.makeGetPollingRate(txID: chosenTxID))
            .flatMap { RazerProtocol.parsePollingRateHz($0) }
        let dpi = razerRoundTrip(dev, tx: RazerProtocol.makeGetDpi(txID: chosenTxID))
            .flatMap { RazerProtocol.parseDpi($0) }

        var batt: BatteryReading? = nil
        if let pct {
            let state: ChargeState = (isCharging == true) ? (pct >= 100 ? .full : .charging) : (pct <= 15 ? .lowDischarging : .discharging)
            batt = BatteryReading(percent: pct, chargeState: state, source: "OpenRazer 90B Feature (0x07/0x80)")
        }
        return (batt, fw, hz, dpi, batt != nil ? "已通过 OpenRazer 协议读取。" : "已识别雷蛇设备。")
    }

    static func readRazerSettings(vid: Int, pid: Int, locationID: Int?) -> Result<MouseSettings, SettingsError> {
        guard let dev = findRazerDevice(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        var hz: Int? = nil
        var dpi: (x: Int, y: Int)? = nil
        for txID: UInt8 in [0x1F, 0xFF] {
            if hz == nil, let rx = razerRoundTrip(dev, tx: RazerProtocol.makeGetPollingRate(txID: txID)) {
                hz = RazerProtocol.parsePollingRateHz(rx)
            }
            if dpi == nil, let rx = razerRoundTrip(dev, tx: RazerProtocol.makeGetDpi(txID: txID)) {
                dpi = RazerProtocol.parseDpi(rx)
            }
            if hz != nil || dpi != nil { break }
        }
        guard hz != nil || dpi != nil else {
            return .failure(.readFailed("未能通过 OpenRazer 协议读取雷蛇鼠标参数"))
        }
        let stages = dpi.map { [DpiStageEntry(stage: 1, dpiX: $0.x, dpiY: $0.y)] } ?? []
        return .success(MouseSettings(
            protocolSupport: .razerHid,
            profileId: 1,
            pollingRateHz: hz,
            activeDpiStage: stages.isEmpty ? nil : 1,
            activeDpiX: dpi?.x,
            activeDpiY: dpi?.y,
            dpiStages: stages,
            capabilities: .razerHid
        ))
    }

    static func setRazerPollingRate(vid: Int, pid: Int, locationID: Int?, hz: Int) -> Result<MouseSettings, SettingsError> {
        guard let dev = findRazerDevice(vid: vid, pid: pid, locationID: locationID) else { return .failure(.deviceNotFound) }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return .failure(.openFailed) }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
        var ok = false
        for txID: UInt8 in [0x1F, 0xFF] {
            if let tx = RazerProtocol.makeSetPollingRate(hz: hz, txID: txID),
               let rx = razerRoundTrip(dev, tx: tx),
               RazerProtocol.isSuccess(rx, commandClass: 0x00, commandID: 0x05) {
                ok = true; break
            }
        }
        guard ok else { return .failure(.writeFailed("雷蛇鼠标未确认回报率写入")) }
        usleep(40_000)
        return readRazerSettings(vid: vid, pid: pid, locationID: locationID)
    }

    static func setRazerDpi(vid: Int, pid: Int, locationID: Int?, dpiX: Int, dpiY: Int) -> Result<MouseSettings, SettingsError> {
        guard let dev = findRazerDevice(vid: vid, pid: pid, locationID: locationID) else { return .failure(.deviceNotFound) }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return .failure(.openFailed) }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
        var ok = false
        for txID: UInt8 in [0x1F, 0xFF] {
            if let tx = RazerProtocol.makeSetDpi(dpiX: dpiX, dpiY: dpiY, txID: txID),
               let rx = razerRoundTrip(dev, tx: tx),
               RazerProtocol.isSuccess(rx, commandClass: 0x04, commandID: 0x05) {
                ok = true; break
            }
        }
        guard ok else { return .failure(.writeFailed("雷蛇鼠标未确认 DPI 写入")) }
        usleep(40_000)
        return readRazerSettings(vid: vid, pid: pid, locationID: locationID)
    }

}
