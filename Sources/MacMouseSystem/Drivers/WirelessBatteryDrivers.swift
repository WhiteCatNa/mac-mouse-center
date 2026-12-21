import Foundation
import MacMouseCore

// MARK: - Xiaomi X1 Transport Driver (64B Feature, 0xFFFF)

public struct XiaomiX1TransportDriver: PeripheralDriver {
    public let id = "xiaomi_x1"
    public let displayName = "Xiaomi G-HUB X1/X2"
    public let protocolSupport: ProtocolSupport = .xiaomiX1

    public init() {}

    public func matches(context: DriverQueryContext) -> Bool {
        guard context.category == .mouse,
              let model = XiaomiCatalog.lookup(vid: context.vid, pid: context.pid),
              model.protocolSupport == .xiaomiX1 else {
            return false
        }
        return targetTransport(in: context.transports) != nil
    }

    public func query(context: DriverQueryContext) -> DriverQueryResult? {
        guard let target = targetTransport(in: context.transports), target.open() else { return nil }
        defer { target.close() }

        let isDongle = context.connection == .receiver24G || context.pid == 0x50A5 || context.pid == 0x50A7
        let isWired = context.connection == .usbWired || context.pid == 0x50A6 || context.pid == 0x50A8

        func roundTrip(cat: UInt8, cmd: UInt8, lenField: UInt8, args: [UInt8] = [], waitUs: UInt32? = nil) -> [UInt8]? {
            let tx = XiaomiX1Protocol.makeFrame(category: cat, cmd: cmd, lenField: lenField, isDongle: isDongle, args: args)
            guard target.setFeatureReport(reportID: 0, data: tx) else { return nil }
            let delay = waitUs ?? (isDongle ? 55_000 : 25_000)
            if delay > 0 && !(target is MockHidTransport) {
                usleep(delay)
            }
            guard let rx = target.getFeatureReport(reportID: 0, length: XiaomiX1Protocol.reportLength),
                  XiaomiX1Protocol.isAckOk(rx, category: cat, cmd: cmd) else {
                return nil
            }
            return rx
        }

        var batteryPct: Int?
        var rawStatus: Int?
        var batteryRawHex: String?
        var fwVersion: String?
        var pollingHz: Int?
        var dpiX: Int?
        var dpiY: Int?

        if let rxVer = roundTrip(cat: XiaomiX1Protocol.catSystem, cmd: XiaomiX1Protocol.cmdFwVersion, lenField: 0x04) {
            fwVersion = XiaomiX1Protocol.parseFirmwareVersion(rxVer)
        }
        if let rxBat = roundTrip(cat: XiaomiX1Protocol.catPower, cmd: XiaomiX1Protocol.cmdBatteryLevel, lenField: 0x01) {
            batteryPct = XiaomiX1Protocol.parseBatteryLevel(rxBat)
            batteryRawHex = HexUtil.format(Array(rxBat.prefix(16)))
        }
        if let rxChg = roundTrip(cat: XiaomiX1Protocol.catPower, cmd: XiaomiX1Protocol.cmdChargerStatus, lenField: 0x01) {
            rawStatus = XiaomiX1Protocol.parseChargerRaw(rxChg)
        }
        let profileId: UInt8 = {
            if let rxP = roundTrip(cat: XiaomiX1Protocol.catProfile, cmd: XiaomiX1Protocol.cmdActiveProfile, lenField: 0x06),
               let pid = XiaomiX1Protocol.parseActiveProfileID(rxP) {
                return UInt8(pid)
            }
            return 1
        }()
        if let rxRate = roundTrip(cat: XiaomiX1Protocol.catSystem, cmd: XiaomiX1Protocol.cmdPollingRate, lenField: 0x02, args: [profileId]) {
            pollingHz = XiaomiX1Protocol.parsePollingRateHz(rxRate)
        }
        if let rxDpi = roundTrip(cat: XiaomiX1Protocol.catDPI, cmd: XiaomiX1Protocol.cmdActiveDPI, lenField: 0x05, args: [profileId]) {
            if let dpi = XiaomiX1Protocol.parseActiveDPI(rxDpi) {
                dpiX = dpi.x
                dpiY = dpi.y
            }
        }

        if let pct = batteryPct {
            let (chargeState, statusNote) = XiaomiX1Protocol.decodeChargeState(raw: rawStatus, percent: pct, isWired: isWired)
            let reading = BatteryReading(
                percent: pct,
                chargeState: chargeState,
                rawStatus: rawStatus,
                source: "Xiaomi X1 官方只读协议 (MI_02 0x08/0x81+0x83)",
                rawHex: batteryRawHex,
                note: statusNote
            )
            return DriverQueryResult(
                battery: reading,
                firmware: fwVersion,
                pollingHz: pollingHz,
                dpiX: dpiX,
                dpiY: dpiY,
                statusMessage: "已通过 Xiaomi X1 官方只读协议读取。",
                protocolSupport: .xiaomiX1
            )
        }
        return DriverQueryResult(
            firmware: fwVersion,
            pollingHz: pollingHz,
            dpiX: dpiX,
            dpiY: dpiY,
            statusMessage: isDongle
                ? "已连接 X1 接收器，但鼠标当前可能休眠或未开机（移动一下鼠标再刷新即可读取电量）。"
                : "已打开 X1 0xFFFF 接口，但暂未收到有效电量应答。",
            protocolSupport: .xiaomiX1
        )
    }

    private func targetTransport(in transports: [HidDeviceTransport]) -> HidDeviceTransport? {
        transports.first { $0.interfaceInfo.primaryUsagePage == 0xFFFF && $0.interfaceInfo.maxFeatureSize >= 64 }
    }
}

// MARK: - AULA SC580 Transport Driver (32B Output/Input, 0xFF02)

public struct AulaSC580TransportDriver: PeripheralDriver {
    public let id = "aula_sc580"
    public let displayName = "AULA SC580"
    public let protocolSupport: ProtocolSupport = .aulaSC580

    public init() {}

    public func matches(context: DriverQueryContext) -> Bool {
        guard context.category == .mouse, MouseVendorCatalog.isAulaSC580(vid: context.vid, pid: context.pid) else {
            return false
        }
        return targetTransport(in: context.transports) != nil
    }

    public func query(context: DriverQueryContext) -> DriverQueryResult? {
        guard let target = targetTransport(in: context.transports), target.open() else { return nil }
        defer { target.close() }

        let txInfo = AulaSC580Protocol.makeGetInfo()
        guard let rxInfo = target.sendOutputAndReceiveInput(
            reportID: 0,
            data: txInfo,
            inputLength: AulaSC580Protocol.reportLength,
            timeoutMs: 250,
            matcher: { $0.count >= 16 && $0[0] == AulaSC580Protocol.cmdGetInfo }
        ), let info = AulaSC580Protocol.parseDeviceInfo(rxInfo) else {
            return DriverQueryResult(
                statusMessage: "已连接狼蛛 AULA SC580，但设备可能处于休眠状态（动一下鼠标再刷新）。",
                protocolSupport: .aulaSC580
            )
        }

        var activeDpi: Int?
        let txDpi = AulaSC580Protocol.makeGetDpi()
        if let rxDpi = target.sendOutputAndReceiveInput(
            reportID: 0,
            data: txDpi,
            inputLength: AulaSC580Protocol.reportLength,
            timeoutMs: 250,
            matcher: { $0.count >= 28 && $0[0] == AulaSC580Protocol.cmdGetDpi }
        ), let parsedDpi = AulaSC580Protocol.parseDpiConfig(rxDpi) {
            let idx = max(0, min(parsedDpi.activeStage - 1, parsedDpi.stages.count - 1))
            activeDpi = parsedDpi.stages[idx].dpiX
        }

        return DriverQueryResult(
            battery: info.battery,
            firmware: "\(info.firmware) (\(info.sensorName))",
            dpiX: activeDpi,
            dpiY: activeDpi,
            statusMessage: "已通过狼蛛 AULA SC580 硬件协议（0xFF02）读取。",
            protocolSupport: .aulaSC580
        )
    }

    private func targetTransport(in transports: [HidDeviceTransport]) -> HidDeviceTransport? {
        transports.first {
            $0.interfaceInfo.primaryUsagePage == 0xFF02
                && $0.interfaceInfo.maxOutputSize >= 32
                && $0.interfaceInfo.maxInputSize >= 32
        }
    }
}

// MARK: - ASUS ROG / TUF Driver (0x0B05, 0x12 0x07 mouse / 0x12 0x01 keyboard)

public struct AsusRogDriver: PeripheralDriver {
    public let id = "asus_rog"
    public let displayName = "ASUS ROG / TUF"
    public let protocolSupport: ProtocolSupport = .asusRog

    public init() {}

    public func matches(context: DriverQueryContext) -> Bool {
        MouseVendorCatalog.isAsusRog(context.vid) && targetTransport(in: context.transports) != nil
    }

    public func query(context: DriverQueryContext) -> DriverQueryResult? {
        guard let target = targetTransport(in: context.transports), target.open() else { return nil }
        defer { target.close() }

        let rid: UInt8 = target.interfaceInfo.reportIDs.contains(3) ? 3 : 0
        let isKb = (context.category == .keyboard)
        let tx = isKb
            ? AsusRogProtocol.makeKeyboardBatteryQuery(reportID: rid)
            : AsusRogProtocol.makeBatteryQuery(reportID: rid)
        let expectedSub: UInt8 = isKb ? 0x01 : 0x07

        for attempt in 0..<2 {
            guard let rx = target.sendOutputAndReceiveInput(
                reportID: Int(rid),
                data: tx,
                inputLength: 64,
                timeoutMs: 280,
                matcher: { bytes in
                    bytes.count >= 6 && (
                        (bytes[0] == 0x12 && bytes[1] == expectedSub) ||
                        (bytes[1] == 0x12 && bytes[2] == expectedSub) ||
                        AsusRogProtocol.isWakeRefusal(bytes)
                    )
                }
            ) else {
                continue
            }
            if AsusRogProtocol.isWakeRefusal(rx) && attempt == 0 {
                if !(target is MockHidTransport) { usleep(60_000) }
                continue
            }
            let parsed = isKb
                ? AsusRogProtocol.parseKeyboardBatteryReply(rx)
                : AsusRogProtocol.parseBatteryReply(rx)
            if let batt = parsed {
                return DriverQueryResult(
                    battery: batt,
                    statusMessage: isKb ? "已通过华硕 ROG 键盘协议（0x12 0x01）读取。" : "已通过华硕 ROG 协议（0x12 0x07）读取。",
                    protocolSupport: .asusRog
                )
            }
        }
        return DriverQueryResult(
            statusMessage: "已识别华硕 ROG 无线通道，设备可能休眠或待机中（动一下外设再刷新）。",
            protocolSupport: .asusRog
        )
    }

    private func targetTransport(in transports: [HidDeviceTransport]) -> HidDeviceTransport? {
        transports.first {
            $0.interfaceInfo.primaryUsagePage >= 0xFF00
                && ($0.interfaceInfo.maxOutputSize >= 64 || $0.interfaceInfo.maxInputSize >= 64)
        }
    }
}

// MARK: - Corsair Slipstream / Bragi Driver (0x1B1C, 0xFF42)

public struct CorsairBragiDriver: PeripheralDriver {
    public let id = "corsair_bragi"
    public let displayName = "Corsair Slipstream / Bragi"
    public let protocolSupport: ProtocolSupport = .corsairBragi

    public init() {}

    public func matches(context: DriverQueryContext) -> Bool {
        MouseVendorCatalog.isCorsair(context.vid) && targetTransport(in: context.transports) != nil
    }

    public func query(context: DriverQueryContext) -> DriverQueryResult? {
        guard let target = targetTransport(in: context.transports), target.open() else { return nil }
        defer { target.close() }

        let targetIDs: [UInt8] = context.connection == .receiver24G ? [0x09, 0x08] : [0x08, 0x09]
        for tid in targetIDs {
            let txLevel = CorsairBragiProtocol.makeGetProperty(target: tid, property: CorsairBragiProtocol.propBatteryLevel)
            guard let rxLevel = target.sendOutputAndReceiveInput(
                reportID: 0,
                data: txLevel,
                inputLength: 64,
                timeoutMs: 250,
                matcher: { $0.count >= 5 && $0[1] == 0x02 }
            ), let tenths = CorsairBragiProtocol.parseBatteryTenths(rxLevel) else {
                continue
            }

            var state: ChargeState = .discharging
            let txChg = CorsairBragiProtocol.makeGetProperty(target: tid, property: CorsairBragiProtocol.propBatteryStatus)
            if let rxChg = target.sendOutputAndReceiveInput(
                reportID: 0,
                data: txChg,
                inputLength: 64,
                timeoutMs: 220,
                matcher: { $0.count >= 5 && $0[1] == 0x02 }
            ), let parsedState = CorsairBragiProtocol.parseChargeStatus(rxChg) {
                state = parsedState
            }

            let pct = Int((Double(tenths) / 10.0).rounded())
            let batt = BatteryReading(
                percent: min(max(pct, 0), 100),
                chargeState: state,
                source: "Corsair Bragi / Slipstream 协议 (0xFF42)",
                rawHex: HexUtil.format(Array(rxLevel.prefix(12))),
                note: String(format: "高精度读数 %.1f%%", Double(tenths) / 10.0)
            )
            return DriverQueryResult(
                battery: batt,
                statusMessage: "已通过海盗船 Bragi 协议读取。",
                protocolSupport: .corsairBragi
            )
        }
        return DriverQueryResult(
            statusMessage: "已识别海盗船 0xFF42 通道，但设备未响应（可能休眠或非 Bragi 固件）。",
            protocolSupport: .corsairBragi
        )
    }

    private func targetTransport(in transports: [HidDeviceTransport]) -> HidDeviceTransport? {
        transports.first { $0.interfaceInfo.primaryUsagePage == 0xFF42 && $0.interfaceInfo.primaryUsage == 0x0001 }
            ?? transports.first {
                $0.interfaceInfo.primaryUsagePage == 0xFF42
                    && ($0.interfaceInfo.maxOutputSize >= 64 || $0.interfaceInfo.maxInputSize >= 64)
            }
    }
}

// MARK: - HyperX NGENUITY Driver (0x03F0 / 0x0951)

public struct HyperXDriver: PeripheralDriver {
    public let id = "hyperx_ngenuity"
    public let displayName = "HyperX NGENUITY"
    public let protocolSupport: ProtocolSupport = .hyperxNgenuity

    public init() {}

    public func matches(context: DriverQueryContext) -> Bool {
        MouseVendorCatalog.isHyperX(vid: context.vid, product: context.product)
            && targetTransport(in: context.transports) != nil
    }

    public func query(context: DriverQueryContext) -> DriverQueryResult? {
        guard let target = targetTransport(in: context.transports), target.open() else { return nil }
        defer { target.close() }

        let txModern = HyperXNgenuityProtocol.makeBatteryQuery()
        if let rx = target.sendOutputAndReceiveInput(
            reportID: 0,
            data: txModern,
            inputLength: 64,
            timeoutMs: 260,
            matcher: { $0.count >= 4 && $0[0] == 0x51 && $0[1] == 0x02 }
        ), let batt = HyperXNgenuityProtocol.parseNgenuityBatteryReply(rx) {
            return DriverQueryResult(
                battery: batt,
                statusMessage: "已通过 HyperX NGENUITY 协议读取。",
                protocolSupport: .hyperxNgenuity
            )
        }

        let txLegacy = HyperXNgenuityProtocol.makeLegacyHasteQuery()
        if let rx = target.sendOutputAndReceiveInput(
            reportID: 0,
            data: txLegacy,
            inputLength: 64,
            timeoutMs: 260,
            matcher: { $0.count >= 6 && $0[0] == 0x51 }
        ), let batt = HyperXNgenuityProtocol.parseLegacyHasteReply(rx) {
            return DriverQueryResult(
                battery: batt,
                statusMessage: "已通过 HyperX Haste 协议读取。",
                protocolSupport: .hyperxNgenuity
            )
        }

        return DriverQueryResult(
            statusMessage: "已识别 HyperX 私有接口，但未收到有效电量应答（请唤醒鼠标再试）。",
            protocolSupport: .hyperxNgenuity
        )
    }

    private func targetTransport(in transports: [HidDeviceTransport]) -> HidDeviceTransport? {
        transports.first {
            ($0.interfaceInfo.primaryUsagePage == 0xFF00 || $0.interfaceInfo.primaryUsagePage == 0xFF90)
                && ($0.interfaceInfo.maxOutputSize >= 64 || $0.interfaceInfo.maxInputSize >= 64)
        }
    }
}

// MARK: - CompX / VGN / ATK / MCHOSE / Pulsar / Lamzu / Hitscan Driver

public struct CompxVgnDriver: PeripheralDriver {
    public let id = "compx_vgn"
    public let displayName = "CompX Unified Wireless"
    public let protocolSupport: ProtocolSupport = .compxVgn

    public init() {}

    public func matches(context: DriverQueryContext) -> Bool {
        MouseVendorCatalog.isCompxVgn(context.vid) && targetTransport(in: context.transports) != nil
    }

    public func query(context: DriverQueryContext) -> DriverQueryResult? {
        guard let target = targetTransport(in: context.transports), target.open() else { return nil }
        defer { target.close() }

        let tx = CompxVgnProtocol.makeBatteryQuery()
        guard let rx = target.sendOutputAndReceiveInput(
            reportID: Int(CompxVgnProtocol.reportID),
            data: tx,
            inputLength: CompxVgnProtocol.reportLength,
            timeoutMs: 280,
            matcher: { $0.count >= 8 && $0[0] == CompxVgnProtocol.reportID && $0[1] == 0x04 }
        ), let batt = CompxVgnProtocol.parseBatteryReply(rx) else {
            return DriverQueryResult(
                statusMessage: "已识别 CompX 生态鼠标，但未收到有效电量应答（鼠标可能休眠中）。",
                protocolSupport: .compxVgn
            )
        }
        return DriverQueryResult(
            battery: batt,
            statusMessage: "已通过 CompX 公开协议读取。",
            protocolSupport: .compxVgn
        )
    }

    private func targetTransport(in transports: [HidDeviceTransport]) -> HidDeviceTransport? {
        transports.first {
            $0.interfaceInfo.primaryUsagePage == 0xFF02
                && ($0.interfaceInfo.maxOutputSize >= 16 || $0.interfaceInfo.maxInputSize >= 16)
        }
    }
}

// MARK: - WLmouse / G-Wolves 64B Feature Driver

public struct WlmouseFeatureDriver: PeripheralDriver {
    public let id = "wlmouse_feature"
    public let displayName = "WLmouse / G-Wolves"
    public let protocolSupport: ProtocolSupport = .wlmouseFeature

    public init() {}

    public func matches(context: DriverQueryContext) -> Bool {
        MouseVendorCatalog.isWlmouseOrGWolves(context.vid) && targetTransport(in: context.transports) != nil
    }

    public func query(context: DriverQueryContext) -> DriverQueryResult? {
        guard let target = targetTransport(in: context.transports), target.open() else { return nil }
        defer { target.close() }

        let tx = WlmouseFeatureProtocol.makeBatteryQuery()
        guard target.setFeatureReport(reportID: 0, data: tx) else {
            return DriverQueryResult(statusMessage: "写入 WLmouse/G-Wolves 64B Feature 失败。", protocolSupport: .wlmouseFeature)
        }
        if !(target is MockHidTransport) { usleep(45_000) }
        guard let rx = target.getFeatureReport(reportID: 0, length: WlmouseFeatureProtocol.reportLength),
              let batt = WlmouseFeatureProtocol.parseBatteryReply(rx) else {
            return DriverQueryResult(
                statusMessage: "已识别 WLmouse / G-Wolves 通道，但未读到有效电量应答。",
                protocolSupport: .wlmouseFeature
            )
        }
        return DriverQueryResult(
            battery: batt,
            statusMessage: "已通过 WLmouse / G-Wolves 64B Feature 协议读取。",
            protocolSupport: .wlmouseFeature
        )
    }

    private func targetTransport(in transports: [HidDeviceTransport]) -> HidDeviceTransport? {
        transports.first { $0.interfaceInfo.primaryUsagePage >= 0xFF00 && $0.interfaceInfo.maxFeatureSize >= 64 }
    }
}

// MARK: - SteelSeries Driver (0x1038)

public struct SteelSeriesDriver: PeripheralDriver {
    public let id = "steelseries"
    public let displayName = "SteelSeries Wireless"
    public let protocolSupport: ProtocolSupport = .steelseriesHid

    public init() {}

    public func matches(context: DriverQueryContext) -> Bool {
        MouseVendorCatalog.isSteelSeries(context.vid) && targetTransport(in: context.transports) != nil
    }

    public func query(context: DriverQueryContext) -> DriverQueryResult? {
        guard let target = targetTransport(in: context.transports), target.open() else { return nil }
        defer { target.close() }

        for cmd: UInt8 in [0xD2, 0x92] {
            let tx = SteelSeriesProtocol.makeBatteryQuery(cmd: cmd)
            guard let rx = target.sendOutputAndReceiveInput(
                reportID: 0,
                data: tx,
                inputLength: SteelSeriesProtocol.reportLength,
                timeoutMs: 250,
                matcher: { $0.count >= 2 && $0[0] == cmd }
            ), let batt = SteelSeriesProtocol.parseBatteryReply(rx, expectedCmd: cmd) else {
                continue
            }
            return DriverQueryResult(
                battery: batt,
                statusMessage: "已通过赛睿公开无线协议读取。",
                protocolSupport: .steelseriesHid
            )
        }
        return DriverQueryResult(
            statusMessage: "已识别赛睿私有接口，但未收到有效电量应答。",
            protocolSupport: .steelseriesHid
        )
    }

    private func targetTransport(in transports: [HidDeviceTransport]) -> HidDeviceTransport? {
        transports.first {
            $0.interfaceInfo.primaryUsagePage >= 0xFF00
                && ($0.interfaceInfo.maxOutputSize >= 32 || $0.interfaceInfo.maxInputSize >= 32)
        }
    }
}

// MARK: - Declarative Custom JSON Protocol Driver (v2)

public struct CustomJsonProtocolDriver: PeripheralDriver {
    public let id = "custom_json"
    public let displayName = "Declarative JSON Plugin"
    public let protocolSupport: ProtocolSupport = .unknown

    public init() {}

    public func matches(context: DriverQueryContext) -> Bool {
        matchingRule(in: context) != nil
    }

    public func query(context: DriverQueryContext) -> DriverQueryResult? {
        guard let (rule, target) = matchingRule(in: context), target.open() else { return nil }
        defer { target.close() }

        let tx = rule.buildQueryFrame()
        let len = max(rule.reportLength, tx.count)

        if rule.reportType == "feature" {
            guard target.setFeatureReport(reportID: rule.reportID, data: tx) else { return nil }
            if !(target is MockHidTransport) { usleep(45_000) }
            guard let rx = target.getFeatureReport(reportID: rule.reportID, length: len),
                  let parsed = rule.parseReply(rx) else {
                return nil
            }
            return DriverQueryResult(
                battery: parsed,
                statusMessage: "已通过自定义 JSON 协议「\(rule.name)」读取。",
                protocolSupport: .unknown
            )
        } else if rule.reportType == "output_input" {
            guard let rx = target.sendOutputAndReceiveInput(
                reportID: rule.reportID,
                data: tx,
                inputLength: len,
                timeoutMs: 300,
                matcher: { bytes in
                    if let mOff = rule.matchOffset, let mVal = rule.matchByte {
                        return bytes.count > mOff && bytes[mOff] == mVal
                    }
                    return bytes.contains(where: { $0 != 0 })
                }
            ), let parsed = rule.parseReply(rx) else {
                return nil
            }
            return DriverQueryResult(
                battery: parsed,
                statusMessage: "已通过自定义 JSON 协议「\(rule.name)」读取。",
                protocolSupport: .unknown
            )
        }
        return nil
    }

    private func matchingRule(in context: DriverQueryContext) -> (CustomProtocolRule, HidDeviceTransport)? {
        for rule in context.customRules where rule.isEnabled {
            guard rule.vid == context.vid, rule.pid == context.pid, let up = rule.usagePage else { continue }
            if let t = context.transports.first(where: { $0.interfaceInfo.primaryUsagePage == up }) {
                return (rule, t)
            }
        }
        return nil
    }
}
