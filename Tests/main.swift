import Foundation
import MacMouseCore
import MacMouseSystem

var passed = 0
var failed = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if condition() {
        passed += 1
    } else {
        failed += 1
        fputs("FAIL: \(message)\n", stderr)
    }
}

func hexBytes(_ s: String) -> [UInt8] {
    s.split(separator: " ").compactMap { UInt8($0, radix: 16) }
}

// 1. Catalog tests
expect(XiaomiCatalog.lookup(vid: 0x2717, pid: 0x50A5)?.displayName == "XiaoMi Mouse X1", "X1 2.4G lookup")
expect(XiaomiCatalog.lookup(vid: 0x2717, pid: 0x50A5)?.protocolSupport == .xiaomiX1, "X1 2.4G official protocol")
expect(XiaomiCatalog.lookup(vid: 0x2717, pid: 0x50A6)?.protocolSupport == .xiaomiX1, "X1 wired official protocol")
expect(XiaomiCatalog.lookup(vid: 0x2717, pid: 0x50A7)?.protocolSupport == .xiaomiX1, "X1/X2 dongle official protocol")
expect(XiaomiCatalog.lookup(vid: 0x3282, pid: 0x0006)?.protocolSupport == .xiaomiX1, "X1 OEM official protocol")
expect(XiaomiCatalog.lookup(vid: 0x2717, pid: 0x5111)?.protocolSupport == .yuemiFFEF, "Gaming Mouse 2 receiver protocol")
expect(XiaomiCatalog.lookup(vid: 0x2717, pid: 0x5110)?.protocolSupport == .yuemiFFEF, "Gaming Mouse 2 wired protocol")
expect(XiaomiCatalog.lookup(vid: 0x2717, pid: 0x50FC)?.protocolSupport == .yuemiFF03, "4 Pro protocol")
expect(XiaomiCatalog.lookup(vid: 0x1234, pid: 0x50A5) == nil, "Non-Xiaomi VID must not match catalog")
expect(XiaomiCatalog.isLikelyXiaomiMouse(vid: 0x046D, pid: 0x0001, manufacturer: "Logitech", product: "MX Master", isMouseLike: true) == false, "Logitech excluded")
expect(XiaomiCatalog.isLikelyXiaomiMouse(vid: 0x04E8, pid: 0x7021, manufacturer: "XiaoMi", product: "Mi Dual Mode Mouse", isMouseLike: true) == true, "Xiaomi BT mouse included")
expect(XiaomiCatalog.isLikelyXiaomiMouse(vid: 0x04E8, pid: 0x7021, manufacturer: "XiaoMi", product: "Mi Keyboard", isMouseLike: false) == false, "Non-mouse BT name excluded")

// 2. Yuemi 0xFFEF (Mi Gaming Mouse 2) reply parser — real hardware frames from issue #1080
let busyReply = [0x05, 0x11, 0x16, 0x01, 0x00, 0x00, 0x00] as [UInt8]
expect(YuemiFFEFProtocol.parseBatteryReply(busyReply) == .busy, "FFEF busy reply")

let offlineReply = [0x05, 0x21, 0x16, 0x01, 0x00, 0x00, 0x00] as [UInt8]
expect(YuemiFFEFProtocol.parseBatteryReply(offlineReply) == .offline, "FFEF offline reply")

let errReply = [0x05, 0x30, 0x16, 0x00, 0x00, 0x00, 0x00] as [UInt8]
expect(YuemiFFEFProtocol.parseBatteryReply(errReply) == .invalid, "FFEF status 3 invalid")

let dischargeReply = [0x05, 0x01, 0x16, 0x03, 0x01, 0x3B, 0x19] as [UInt8]
if case .ok(let r1) = YuemiFFEFProtocol.parseBatteryReply(dischargeReply) {
    expect(r1.percent == 59, "FFEF discharge percent 59")
    expect(r1.chargeState == .discharging, "FFEF discharge state")
    expect(r1.temperatureC == 25, "FFEF temperature 25C")
} else {
    expect(false, "FFEF discharge should parse ok")
}

let chargingReply = [0x05, 0x01, 0x16, 0x03, 0x02, 0x3B, 0x1E] as [UInt8]
if case .ok(let r2) = YuemiFFEFProtocol.parseBatteryReply(chargingReply) {
    expect(r2.percent == 59, "FFEF charging percent 59")
    expect(r2.chargeState == .charging, "FFEF charging state")
    expect(r2.temperatureC == 30, "FFEF charging temp 30C")
} else {
    expect(false, "FFEF charging should parse ok")
}

let fullReply = [0x05, 0x01, 0x16, 0x03, 0x04, 0x64, 0x1B] as [UInt8]
if case .ok(let r3) = YuemiFFEFProtocol.parseBatteryReply(fullReply) {
    expect(r3.percent == 100 && r3.chargeState == .full, "FFEF full state")
} else {
    expect(false, "FFEF full should parse ok")
}

// 3. Yuemi 0xFF03 (Xiaomi Wireless Mouse 4 Pro)
var m4Reply = [UInt8](repeating: 0, count: 32)
m4Reply[0] = 0x00; m4Reply[1] = 0x16; m4Reply[2] = 0x02; m4Reply[3] = 0x01; m4Reply[4] = 84
let m4Parsed = YuemiFF03Protocol.parseBatteryReply(m4Reply)
expect(m4Parsed?.percent == 84 && m4Parsed?.chargeState == .discharging, "FF03 32B parse")

var m4WithId = [UInt8](repeating: 0, count: 33)
m4WithId[1] = 0x00; m4WithId[2] = 0x16; m4WithId[3] = 0x02; m4WithId[4] = 0x02; m4WithId[5] = 63
let m4WithIdParsed = YuemiFF03Protocol.parseBatteryReply(m4WithId)
expect(m4WithIdParsed?.percent == 63 && m4WithIdParsed?.chargeState == .charging, "FF03 33B parse")

// 4. NearLink BS25 reference parser
var bs25Reply = [UInt8](repeating: 0, count: 64)
bs25Reply[0] = 0xA1; bs25Reply[1] = 0x02; bs25Reply[20] = 0x02; bs25Reply[21] = 0x25; bs25Reply[22] = 73
expect(NearLinkBS25Probe.parseBatteryReply(bs25Reply)?.percent == 73, "NearLink BS25 reply parse")
expect(NearLinkBS25Probe.parseBatteryReply([UInt8](repeating: 0, count: 64)) == nil, "NearLink zero reply rejected")

// 5. HID Report Descriptor Parser on real XiaoMi Mouse X1 descriptors captured from this Mac
let x1If2 = hexBytes("06 ff ff 09 01 a1 03 09 01 15 81 25 7f 75 08 95 40 b1 82 c0")
let parsedIf2 = HidDescriptorParser.parse(x1If2)
expect(parsedIf2.count == 1, "X1 if2 single collection")
expect(parsedIf2.first?.reportID == nil && parsedIf2.first?.featureBytes == 64 && parsedIf2.first?.usagePage == 0xFFFF, "X1 if2 64B unnumbered vendor feature")

let x1If1 = hexBytes("05 01 09 06 a1 01 85 01 05 07 19 e0 29 e7 15 00 25 01 75 01 95 08 81 02 95 0e 75 08 15 00 26 ff 00 19 00 2a ff 00 81 00 c0 05 01 09 80 a1 01 85 02 15 81 25 7f 95 08 75 05 81 01 19 81 29 83 15 00 25 01 95 03 75 01 81 02 95 01 75 05 81 01 c0 05 0c 09 01 a1 01 85 03 19 00 2a ff 1f 15 00 26 ff 1f 75 10 95 01 81 00 c0 06 ff ff 09 01 a1 03 85 04 09 01 15 81 25 7f 75 08 95 3f b1 82 c0 05 01 09 00 a1 01 09 03 85 05 15 00 26 ff 00 35 00 46 ff 00 75 08 95 17 81 00 c0")
let parsedIf1 = HidDescriptorParser.parse(x1If1)
expect(parsedIf1.contains(where: { $0.reportID == 4 && $0.usagePage == 0xFFFF && $0.featureBytes == 64 }), "X1 if1 RID=4 64B vendor feature")
expect(parsedIf1.contains(where: { $0.reportID == 5 && $0.inputBytes == 24 }), "X1 if1 RID=5 24B input (1B ID + 23B payload)")

// 6. CustomProtocolRule tests
let customRule = CustomProtocolRule(
    id: "test_x1",
    name: "Test X1",
    vidHex: "0x2717",
    pidHex: "0x50A5",
    usagePageHex: "0xFFFF",
    reportType: "feature",
    reportID: 0,
    reportLength: 64,
    queryHex: "AA 01",
    matchOffset: 0,
    matchValueHex: "0xBB",
    percentOffset: 5,
    chargeStateOffset: 4,
    chargingValues: [2],
    fullValues: [4],
    dischargingValues: [1, 3],
    tempOffset: 6
)
expect(customRule.vid == 0x2717 && customRule.pid == 0x50A5, "Custom rule hex VID/PID")
expect(customRule.queryBytes == [0xAA, 0x01], "Custom rule query bytes")
var customReply = [UInt8](repeating: 0, count: 64)
customReply[0] = 0xBB; customReply[4] = 2; customReply[5] = 88; customReply[6] = 29
let customParsed = customRule.parseReply(customReply)
expect(customParsed?.percent == 88 && customParsed?.chargeState == .charging && customParsed?.temperatureC == 29, "Custom rule parse charging reply")
customReply[0] = 0xCC
expect(customRule.parseReply(customReply) == nil, "Custom rule rejects wrong match byte")
expect(customRule.parseReply([UInt8](repeating: 0, count: 64)) == nil, "Custom rule rejects all-zero reply")
let templateRule = CustomProtocolRule(
    id: "example_x1_template",
    name: "Template",
    enabled: false,
    vidHex: "0x2717",
    pidHex: "0x50A5",
    usagePageHex: "0xFFFF",
    reportType: "feature",
    reportID: 0,
    reportLength: 64,
    queryHex: "00 00",
    matchOffset: 0,
    matchValueHex: "0x00",
    percentOffset: 5
)
expect(templateRule.isEnabled == false, "Example template rule is disabled by default")

// 7. CaptureDiffAnalyzer tests
let basePkts = [
    CapturedPacket(channel: "if0 TAIL(last5B)", bytes: [0x03, 0x00, 0x00, 0x00, 0x00]),
    CapturedPacket(channel: "if1 RID=5 len=24", bytes: [0x05, 0x01, 0x00, 0x00])
]
let afterPkts = [
    CapturedPacket(channel: "if0 TAIL(last5B)", bytes: [0x03, 0x01, 0x00, 0x00, 0x00]),
    CapturedPacket(channel: "if1 RID=5 len=24", bytes: [0x05, 0x01, 0x00, 0x00]),
    CapturedPacket(channel: "if1 RID=4 len=64", bytes: [0x04, 0x02])
]
let diff = CaptureDiffAnalyzer.compare(baseline: basePkts, after: afterPkts)
expect(diff.hasMeaningfulChange, "Diff detects change")
expect(diff.newChannels == ["if1 RID=4 len=64"], "Diff detects new channel")
expect(diff.changedBytes.count == 1 && diff.changedBytes.first?.index == 1, "Diff detects exact changed byte index")

// 8. Official Xiaomi X1 protocol tests (verified with real live hardware frames)
let x1BattTx = XiaomiX1Protocol.makeQuery(category: XiaomiX1Protocol.catPower, cmd: XiaomiX1Protocol.cmdBatteryLevel, lenField: 0x01, isDongle: true)
expect(x1BattTx.count == 64 && x1BattTx[1] == 0x08 && x1BattTx[2] == 0x81 && x1BattTx[4] == 0x02, "X1 battery TX header")
expect(x1BattTx[62] == 0x8C && x1BattTx[63] == 0x00, "X1 battery TX checksum 0x008C")

let x1ChgTx = XiaomiX1Protocol.makeQuery(category: XiaomiX1Protocol.catPower, cmd: XiaomiX1Protocol.cmdChargerStatus, lenField: 0x01, isDongle: true)
expect(x1ChgTx[62] == 0x8E && x1ChgTx[63] == 0x00, "X1 charger TX checksum 0x008E")

func makeX1Reply(_ prefix: [UInt8]) -> [UInt8] {
    var f = [UInt8](repeating: 0, count: 64)
    for (i, b) in prefix.enumerated() { f[i] = b }
    let s = XiaomiX1Protocol.checksum(f)
    f[62] = UInt8(s & 0xFF)
    f[63] = UInt8((s >> 8) & 0xFF)
    return f
}

let realBattRx = makeX1Reply([0x01, 0x08, 0x81, 0x01, 0x02, 0x00, 0x11])
expect(realBattRx[62] == 0x9E && realBattRx[63] == 0x00, "X1 real battery RX checksum")
expect(XiaomiX1Protocol.parseBatteryLevel(realBattRx) == 17, "X1 real battery 17%")

var badChecksum = realBattRx
badChecksum[62] ^= 0xFF
expect(XiaomiX1Protocol.parseBatteryLevel(badChecksum) == nil, "X1 rejects bad checksum")

let realChgRx1 = makeX1Reply([0x01, 0x08, 0x83, 0x01, 0x02, 0x00, 0x01])
expect(XiaomiX1Protocol.parseChargerRaw(realChgRx1) == 1, "X1 charger raw 1")
expect(XiaomiX1Protocol.decodeChargeState(raw: 1, percent: 17, isWired: false).0 == .discharging, "X1 raw 1 discharging")
expect(XiaomiX1Protocol.decodeChargeState(raw: 2, percent: 50, isWired: true).0 == .charging, "X1 raw 2 charging")
expect(XiaomiX1Protocol.decodeChargeState(raw: 4, percent: 100, isWired: true).0 == .full, "X1 raw 4 at 100% full")
expect(XiaomiX1Protocol.decodeChargeState(raw: 4, percent: 16, isWired: false).0 == .charging, "X1 raw 4 at 16% charging/external power")

let realFwRx = makeX1Reply([0x01, 0x01, 0x87, 0x04, 0x02, 0x00, 0x12, 0x10])
expect(XiaomiX1Protocol.parseFirmwareVersion(realFwRx) == "0x1012 (v10.12)", "X1 real fw 0x1012")

let realRateRx = makeX1Reply([0x01, 0x01, 0x89, 0x02, 0x02, 0x00, 0x01, 0x08])
expect(XiaomiX1Protocol.parsePollingRateHz(realRateRx) == 1000, "X1 real polling rate 1000Hz")

let realDpiRx = makeX1Reply([0x01, 0x05, 0x82, 0x05, 0x02, 0x00, 0x01, 0x40, 0x06, 0x40, 0x06])
let parsedDpi = XiaomiX1Protocol.parseActiveDPI(realDpiRx)
expect(parsedDpi?.x == 1600 && parsedDpi?.y == 1600, "X1 real DPI 1600x1600")

// 9. Official Xiaomi X1 settings read/write frame tests (using real live-captured frames)
let realProfileRx = makeX1Reply([0x01, 0x02, 0x86, 0x01, 0x02, 0x00, 0x01])
expect(XiaomiX1Protocol.parseActiveProfileID(realProfileRx) == 1, "X1 active profile 1")

let realDpiAllRx = makeX1Reply([
    0x01, 0x05, 0x84, 0x1c, 0x02, 0x00, 0x01, 0x03, 0x05,
    0x01, 0x90, 0x01, 0x90, 0x01,
    0x02, 0x20, 0x03, 0x20, 0x03,
    0x03, 0x40, 0x06, 0x40, 0x06,
    0x04, 0x80, 0x0c, 0x80, 0x0c,
    0x05, 0x00, 0x19, 0x00, 0x19
])
let parsedAll = XiaomiX1Protocol.parseDpiAllData(realDpiAllRx)
expect(parsedAll?.activeStage == 3 && parsedAll?.stages.count == 5, "X1 GetDPIAllData stage=3 count=5")
expect(parsedAll?.stages[0].dpiX == 400 && parsedAll?.stages[2].dpiX == 1600 && parsedAll?.stages[4].dpiX == 6400, "X1 GetDPIAllData values 400/1600/6400")

let realAutoSleepRx = makeX1Reply([0x01, 0x08, 0x84, 0x02, 0x02, 0x00, 0x01, 0x01])
expect(XiaomiX1Protocol.parseAutoSleep(realAutoSleepRx) == true, "X1 auto sleep ON")

let realSleepTimeRx = makeX1Reply([0x01, 0x08, 0x85, 0x03, 0x02, 0x00, 0x01, 0x2c, 0x01])
expect(XiaomiX1Protocol.parseSleepTimeSeconds(realSleepTimeRx) == 300, "X1 sleep time 300s")

let realLod1Rx = makeX1Reply([0x01, 0x07, 0x82, 0x03, 0x02, 0x00, 0x01, 0x00, 0x00])
let realLod2Rx = makeX1Reply([0x01, 0x07, 0x82, 0x03, 0x02, 0x00, 0x01, 0x01, 0x00])
expect(XiaomiX1Protocol.parseSensorLiftMm(realLod1Rx) == 1, "X1 LOD 1mm from raw 0")
expect(XiaomiX1Protocol.parseSensorLiftMm(realLod2Rx) == 2, "X1 LOD 2mm from raw 1")

let realMotionSyncRx = makeX1Reply([0x01, 0x07, 0x85, 0x02, 0x02, 0x00, 0x01, 0x01])
expect(XiaomiX1Protocol.parseSensorBool(realMotionSyncRx, cmd: XiaomiX1Protocol.cmdSensorMotionSync) == true, "X1 motion sync ON")
let realAngleRx = makeX1Reply([0x01, 0x07, 0x84, 0x02, 0x02, 0x00, 0x01, 0x00])
expect(XiaomiX1Protocol.parseSensorBool(realAngleRx, cmd: XiaomiX1Protocol.cmdSensorAngleSnap) == false, "X1 angle snap OFF")
let realRippleRx = makeX1Reply([0x01, 0x07, 0x83, 0x02, 0x02, 0x00, 0x01, 0x00])
expect(XiaomiX1Protocol.parseSensorBool(realRippleRx, cmd: XiaomiX1Protocol.cmdSensorRipple) == false, "X1 ripple OFF")

// X1 Set builders & strict range checks
let setRateTx = XiaomiX1Protocol.makeSetPollingRate(profileId: 1, hz: 2000, isDongle: true)
expect(setRateTx != nil && setRateTx![1] == 0x01 && setRateTx![2] == 0x09 && setRateTx![6] == 1 && setRateTx![7] == 16 && XiaomiX1Protocol.isValidChecksum(setRateTx!), "X1 SetPollingRate 2000Hz")
expect(XiaomiX1Protocol.makeSetPollingRate(profileId: 1, hz: 750, isDongle: true) == nil, "X1 rejects unsupported polling rate 750Hz")

let setStageTx = XiaomiX1Protocol.makeSetDpiStage(profileId: 1, stage: 4, isDongle: true)
expect(setStageTx != nil && setStageTx![1] == 0x05 && setStageTx![2] == 0x01 && setStageTx![7] == 4 && XiaomiX1Protocol.isValidChecksum(setStageTx!), "X1 SetDPIStage 4")
expect(XiaomiX1Protocol.makeSetDpiStage(profileId: 1, stage: 7, isDongle: true) == nil, "X1 rejects stage 7")

let setDpiValTx = XiaomiX1Protocol.makeSetDpiValue(profileId: 1, stage: 3, dpiX: 1600, dpiY: 1800, isDongle: false)
expect(setDpiValTx != nil && setDpiValTx![1] == 0x05 && setDpiValTx![2] == 0x03 && setDpiValTx![4] == 0x00 && setDpiValTx![7] == 3 && setDpiValTx![8] == 0x40 && setDpiValTx![9] == 0x06 && setDpiValTx![10] == 0x08 && setDpiValTx![11] == 0x07, "X1 SetDPIValue 1600x1800 wired")
expect(XiaomiX1Protocol.makeSetDpiValue(profileId: 1, stage: 3, dpiX: 1625, dpiY: 1625, isDongle: true) == nil, "X1 rejects non-50-step DPI 1625")
expect(XiaomiX1Protocol.makeSetDpiValue(profileId: 1, stage: 3, dpiX: 30000, dpiY: 30000, isDongle: true) == nil, "X1 rejects out-of-range DPI 30000")

let setSleepTx = XiaomiX1Protocol.makeSetSleepTime(profileId: 1, seconds: 600, isDongle: true)
expect(setSleepTx != nil && setSleepTx![1] == 0x08 && setSleepTx![2] == 0x05 && setSleepTx![7] == 0x58 && setSleepTx![8] == 0x02 && XiaomiX1Protocol.isValidChecksum(setSleepTx!), "X1 SetSleepTime 600s")
expect(XiaomiX1Protocol.makeSetSleepTime(profileId: 1, seconds: 5, isDongle: true) == nil, "X1 rejects too-short sleep 5s")

let setLodTx = XiaomiX1Protocol.makeSetSensorLift(profileId: 1, liftOffMm: 2, isDongle: true)
expect(setLodTx != nil && setLodTx![1] == 0x07 && setLodTx![2] == 0x02 && setLodTx![6] == 1 && setLodTx![7] == 0 && setLodTx![8] == 1 && XiaomiX1Protocol.isValidChecksum(setLodTx!), "X1 SetSensorLift 2mm")
expect(XiaomiX1Protocol.makeSetSensorLift(profileId: 1, liftOffMm: 3, isDongle: true) == nil, "X1 rejects invalid LOD 3mm")

// 10. Gaming Mouse 2 (Yuemi 0xFFEF) settings read/write tests
let m2RateRx: [UInt8] = [0x05, 0x01, 0x25, 0x07, 0x01, 0x07, 0x08, 0x00, 0x00, 0x02, 0x01]
let m2RateParsed = YuemiFFEFProtocol.parsePollingRateReply(m2RateRx)
expect(m2RateParsed?.hz == 1000 && m2RateParsed?.mode == 2 && m2RateParsed?.motionSync == true, "FFEF parse polling rate 1000Hz + motionSync")
let m2SetRateTx = YuemiFFEFProtocol.makeSetPollingRate(devID: 1, profileId: 1, hz: 4000, mode: 2, motionSync: false)
expect(m2SetRateTx != nil && m2SetRateTx![2] == 0x26 && m2SetRateTx![6] == 32 && m2SetRateTx![9] == 2 && m2SetRateTx![10] == 0, "FFEF makeSetPollingRate 4000Hz")

let m2DpiRx: [UInt8] = [0x05, 0x01, 0x2D, 0x0A, 0x01, 0x02, 0x40, 0x06, 0x10, 0x20, 0x30, 0x00, 0x40, 0x06]
let m2DpiParsed = YuemiFFEFProtocol.parseDpiEntryReply(m2DpiRx)
expect(m2DpiParsed?.stage == 3 && m2DpiParsed?.dpiX == 1600 && m2DpiParsed?.colorRGB == [0x10, 0x20, 0x30], "FFEF parse DPI stage 3")
let m2SetDpiTx = YuemiFFEFProtocol.makeSetDpiEntry(devID: 1, profileId: 1, stageOneBased: 3, dpiX: 2400, dpiY: 2400, colorRGB: [0x10, 0x20, 0x30], enableSeparateY: false)
expect(m2SetDpiTx != nil && m2SetDpiTx![2] == 0x2E && m2SetDpiTx![5] == 2 && m2SetDpiTx![6] == 0x60 && m2SetDpiTx![7] == 0x09, "FFEF makeSetDpiEntry 2400")
expect(YuemiFFEFProtocol.makeSetDpiEntry(devID: 1, profileId: 1, stageOneBased: 3, dpiX: 8000, dpiY: 8000, colorRGB: [0, 0, 0], enableSeparateY: false) == nil, "FFEF rejects out-of-range DPI 8000")

// 11. Universal multi-brand catalog + Logitech HID++ 2.0 tests
expect(MouseVendorCatalog.brandName(vid: 0x046D, manufacturer: "") == "罗技 (Logitech)", "Vendor catalog Logitech")
expect(MouseVendorCatalog.brandName(vid: 0x05AC, manufacturer: "") == "Apple", "Vendor catalog Apple")
expect(MouseVendorCatalog.brandName(vid: 0x1532, manufacturer: "") == "雷蛇 (Razer)", "Vendor catalog Razer")
expect(MouseVendorCatalog.brandName(vid: 0x3151, manufacturer: "YICHIP") == "易兆无线 (YICHIP)", "Vendor catalog YICHIP")
expect(MouseVendorCatalog.brandName(vid: 0x088D, manufacturer: "ll TECH") == "狼蛛 (AULA)", "Vendor catalog AULA SC580 wired")
expect(MouseVendorCatalog.brandName(vid: 0x089D, manufacturer: "llTECH") == "狼蛛 (AULA)", "Vendor catalog AULA SC580 dongle")
expect(MouseVendorCatalog.brandName(vid: 0x0000, manufacturer: "Manufacturer", product: "AULA-SC580 ") == "狼蛛 (AULA)", "Vendor catalog AULA SC580 BLE")

let logiFeatReq = LogitechHidppProtocol.makeGetFeatureIndex(devIndex: 0x01, featureID: LogitechHidppProtocol.featUnifiedBattery)
expect(logiFeatReq.count == 20 && logiFeatReq[0] == 0x11 && logiFeatReq[1] == 0x01 && logiFeatReq[4] == 0x10 && logiFeatReq[5] == 0x04, "Logitech HID++ getFeature 0x1004")

var logiFeatRx = [UInt8](repeating: 0, count: 20)
logiFeatRx[0] = 0x11; logiFeatRx[1] = 0x01; logiFeatRx[2] = 0x00; logiFeatRx[3] = 0x0A; logiFeatRx[4] = 0x07
expect(LogitechHidppProtocol.parseFeatureIndex(logiFeatRx, devIndex: 0x01) == 0x07, "Logitech HID++ resolved index 7")

var logiUnifiedRx = [UInt8](repeating: 0, count: 20)
logiUnifiedRx[0] = 0x11; logiUnifiedRx[1] = 0x01; logiUnifiedRx[2] = 0x07; logiUnifiedRx[3] = 0x1A; logiUnifiedRx[4] = 85; logiUnifiedRx[6] = 1
let logiBatt = LogitechHidppProtocol.parseUnifiedBattery(logiUnifiedRx, devIndex: 0x01, featureIndex: 0x07)
expect(logiBatt?.percent == 85 && logiBatt?.chargeState == .charging, "Logitech HID++ unified battery 85% charging")

var logiDpiRx = [UInt8](repeating: 0, count: 20)
logiDpiRx[0] = 0x11; logiDpiRx[1] = 0xFF; logiDpiRx[2] = 0x0B; logiDpiRx[3] = 0x2A; logiDpiRx[5] = 0x06; logiDpiRx[6] = 0x40
expect(LogitechHidppProtocol.parseCurrentDpi(logiDpiRx, devIndex: 0xFF, featureIndex: 0x0B) == 1600, "Logitech HID++ current DPI 1600")

var logiRateListRx = [UInt8](repeating: 0, count: 20)
logiRateListRx[0] = 0x11; logiRateListRx[1] = 0x01; logiRateListRx[2] = 0x0C; logiRateListRx[3] = 0x0A; logiRateListRx[4] = 0x8B
expect(LogitechHidppProtocol.parseReportRateList(logiRateListRx, devIndex: 0x01, featureIndex: 0x0C) == [125, 250, 500, 1000], "Logitech HID++ report rate list")

let logiSetDpiTx = LogitechHidppProtocol.makeSetDpi(devIndex: 0xFF, featureIndex: 0x0B, dpi: 2400)
expect(logiSetDpiTx != nil && logiSetDpiTx![3] == 0x3A && logiSetDpiTx![5] == 0x09 && logiSetDpiTx![6] == 0x60, "Logitech HID++ set DPI 2400")

// 12. OpenRazer, CompX/VGN, SteelSeries protocol tests
let razerBattTx = RazerProtocol.makeGetBattery(txID: 0x1F)
expect(razerBattTx.count == 90 && razerBattTx[6] == 0x07 && razerBattTx[7] == 0x80 && RazerProtocol.isValidChecksum(razerBattTx), "Razer getBattery CRC valid")
var razerBattRx = RazerProtocol.makeReport(transactionID: 0x1F, commandClass: 0x07, commandID: 0x80, dataSize: 0x02, args: [0x00, 0xCC])
razerBattRx[0] = 0x02; razerBattRx[88] = RazerProtocol.crc(razerBattRx)
expect(RazerProtocol.parseBatteryPercent(razerBattRx) == 80, "Razer 0xCC/255 = 80%")
let razerDpiTx = RazerProtocol.makeSetDpi(dpiX: 1600, dpiY: 1600)
expect(razerDpiTx != nil && razerDpiTx![9] == 0x06 && razerDpiTx![10] == 0x40 && RazerProtocol.isValidChecksum(razerDpiTx!), "Razer setDPI 1600 CRC valid")

let vgnTx = CompxVgnProtocol.makeBatteryQuery()
expect(vgnTx.count == 17 && vgnTx[0] == 0x08 && vgnTx[1] == 0x04 && vgnTx[16] == CompxVgnProtocol.checksum(vgnTx), "CompX/VGN battery query checksum")
var vgnRx = [UInt8](repeating: 0, count: 17)
vgnRx[0] = 0x08; vgnRx[1] = 0x04; vgnRx[6] = 95; vgnRx[7] = 1; vgnRx[16] = CompxVgnProtocol.checksum(vgnRx)
let vgnParsed = CompxVgnProtocol.parseBatteryReply(vgnRx)
expect(vgnParsed?.percent == 95 && vgnParsed?.chargeState == .charging, "CompX/VGN reply 95% charging")

var ssRx = [UInt8](repeating: 0, count: 64)
ssRx[0] = 0xD2; ssRx[1] = 0x80 | 17 // charging + (17-1)*5 = 80%
let ssParsed = SteelSeriesProtocol.parseBatteryReply(ssRx, expectedCmd: 0xD2)
expect(ssParsed?.percent == 80 && ssParsed?.chargeState == .charging, "SteelSeries Aerox 80% charging")

// 13. X1 DPI Stage LED Color & On-Board Button Remap tests
let realColorRx = makeX1Reply([0x01, 0x05, 0x85, 0x05, 0x02, 0x00, 0x01, 0x03, 0x00, 0x00, 0xFF])
let parsedColor = XiaomiX1Protocol.parseDpiStageColor(realColorRx)
expect(parsedColor?.stage == 3 && parsedColor?.rgb == [0x00, 0x00, 0xFF], "X1 DPI Stage 3 Blue color")
let setColorTx = XiaomiX1Protocol.makeSetDpiStageColor(profileId: 1, stage: 5, r: 0x00, g: 0xFF, b: 0xFF, isDongle: true)
expect(setColorTx != nil && setColorTx![1] == 0x05 && setColorTx![2] == 0x05 && setColorTx![8] == 0x00 && setColorTx![9] == 0xFF && setColorTx![10] == 0xFF && XiaomiX1Protocol.isValidChecksum(setColorTx!), "X1 SetDPIStageColor cyan")

let realBtnRx = makeX1Reply([0x01, 0x04, 0x81, 0x06, 0x02, 0x00, 0x01, 0x05, 0x01, 0x05, 0x00, 0x00])
let parsedBtn = XiaomiX1Protocol.parseSingleButton(realBtnRx)
expect(parsedBtn?.buttonIndex == 5 && parsedBtn?.actionType == 0x01 && parsedBtn?.code1 == 0x05, "X1 parse Button 5 Forward")
expect(XiaomiX1Protocol.makeSetSingleButton(profileId: 1, buttonIndex: 1, actionType: 0x00, code1: 0, isDongle: true) == nil, "X1 safety lock refuses disabling Left Click")
let setBtnTx = XiaomiX1Protocol.makeSetSingleButton(profileId: 1, buttonIndex: 5, actionType: 0x01, code1: 0x04, isDongle: true)
expect(setBtnTx != nil && setBtnTx![1] == 0x04 && setBtnTx![2] == 0x01 && setBtnTx![7] == 5 && setBtnTx![8] == 1 && setBtnTx![9] == 4 && XiaomiX1Protocol.isValidChecksum(setBtnTx!), "X1 SetSingleButton 5 -> Back")

// 14. BatteryHistory runtime estimator & AppPreferences tests
let estBaseline = BatteryHistoryStore.estimateRuntime(currentPercent: 50, isCharging: false, pollingRateHz: 8000, samples: [])
expect(estBaseline.isMeasured == false && (estBaseline.hours ?? 0) > 8.5 && (estBaseline.hours ?? 0) < 9.5, "Battery 8000Hz 50% baseline ~9h")
let t0: TimeInterval = 1_700_000_000
let measuredSamples = [
    BatterySample(timestamp: t0, percent: 50, isCharging: false, pollingRateHz: 8000),
    BatterySample(timestamp: t0 + 3600, percent: 45, isCharging: false, pollingRateHz: 8000)
]
let estMeasured = BatteryHistoryStore.estimateRuntime(currentPercent: 45, isCharging: false, pollingRateHz: 8000, samples: measuredSamples)
expect(estMeasured.isMeasured == true && abs((estMeasured.hours ?? 0) - 9.0) < 0.01, "Battery measured 5%/h -> 9.0h remaining")

var enh = EventEnhancementSettings.default
expect(enh.requiresEventTap == false, "Default enhancement requires no EventTap")
enh.reverseMouseWheel = true
expect(enh.requiresEventTap == true, "Reverse wheel activates EventTap")

// 15. AULA SC580 tri-mode protocol & BLE device key tests (verified hardware traces)
var scInfoRx = [UInt8](repeating: 0, count: 32)
// Real trace: 30 00 01 0b 4d 31 33 37 01 16 11 aa 00 48 01 ... chk=0x03
let scInfoPrefix: [UInt8] = [0x30, 0x00, 0x01, 0x0B, 0x4D, 0x31, 0x33, 0x37, 0x01, 0x16, 0x11, 0xAA, 0x00, 0x48, 0x01]
for (i, b) in scInfoPrefix.enumerated() { scInfoRx[i] = b }
scInfoRx[31] = AulaSC580Protocol.checksum(scInfoRx)
expect(scInfoRx[31] == 0x03, "SC580 real GetDeviceInfo checksum 0x03")
let scInfo = AulaSC580Protocol.parseDeviceInfo(scInfoRx)
expect(scInfo?.identity == "M137" && scInfo?.firmware == "0x1601" && scInfo?.sensorName == "PAW3311" && scInfo?.battery.percent == 72 && scInfo?.battery.chargeState == .discharging && scInfo?.online == true, "SC580 parse real 0x30 device info")

// Real trace: 13 00 01 19 16 10 00 00 00 20 00 00 00 30 00 00 00 40 00 00 00 80 00 00 00 dc 00 00 00 00 00 12
let scDpiRx: [UInt8] = [
    0x13, 0x00, 0x01, 0x19, 0x16,
    0x10, 0x00, 0x00, 0x00,
    0x20, 0x00, 0x00, 0x00,
    0x30, 0x00, 0x00, 0x00,
    0x40, 0x00, 0x00, 0x00,
    0x80, 0x00, 0x00, 0x00,
    0xDC, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x12
]
expect(AulaSC580Protocol.isValidReply(scDpiRx, expectedCmd: 0x13), "SC580 real GetDPI checksum 0x12")
let scDpi = AulaSC580Protocol.parseDpiConfig(scDpiRx)
expect(scDpi?.activeStage == 2 && scDpi?.stages.map(\.dpiX) == [800, 1600, 2400, 3200, 6400, 12000], "SC580 parse real 6 DPI stages + active stage 2")

expect(AulaSC580Protocol.dpiValueToIndex(800) == 0x10 && AulaSC580Protocol.dpiValueToIndex(12000) == 0xDC, "SC580 DPI encode 800/12000")
expect(AulaSC580Protocol.snapDpi(10550) == 10600 && AulaSC580Protocol.snapDpi(1625) == 1650, "SC580 DPI dual-range snap")
let scSetRate = AulaSC580Protocol.makeSetPollingRate(hz: 500)
expect(scSetRate != nil && scSetRate![0] == 0x02 && scSetRate![4] == 0x02 && scSetRate![31] == 0x02, "SC580 SetRate 500Hz packet")
expect(AulaSC580Protocol.makeSetPollingRate(hz: 2000) == nil, "SC580 rejects unsupported 2000Hz")
let scSetDpi = AulaSC580Protocol.makeSetDpi(stages: [800, 1600, 2400, 3200, 6400, 12000], activeStageOneBased: 2)
expect(scSetDpi != nil && scSetDpi![0] == 0x03 && scSetDpi![5] == 0x16 && scSetDpi![6] == 0x10 && scSetDpi![26] == 0xDC && scSetDpi![31] == AulaSC580Protocol.checksum(scSetDpi!), "SC580 SetDPI 6 stages packet")
let scSetSleep = AulaSC580Protocol.makeSetSleep(seconds: 360)
expect(scSetSleep != nil && scSetSleep![0] == 0x07 && scSetSleep![4] == 6 && scSetSleep![5] == 1 && scSetSleep![7] == 8, "SC580 SetSleep 6 min")
expect(AulaSC580Protocol.makeSetSleep(seconds: 60) == nil, "SC580 rejects <3min sleep")
expect(BatteryHistoryStore.deviceKey(vid: 0, pid: 0, fallbackID: "E4:03:56:2F:56:16") == "BLE:E4:03:56:2F:56:16", "BLE VID/PID 0000:0000 unique key")

// 16. ASUS ROG, Corsair Bragi, HyperX NGENUITY, WLmouse/G-Wolves protocol tests (verified traces)
// ASUS ROG Harpe II Ace confirmed trace: 03 12 07 00 00 35 02 14 fd 0e 00 00 -> 53% not charging
let asusRx: [UInt8] = [0x03, 0x12, 0x07, 0x00, 0x00, 0x35, 0x02, 0x14, 0xFD, 0x0E, 0x00, 0x00]
let asusParsed = AsusRogProtocol.parseBatteryReply(asusRx)
expect(asusParsed?.percent == 53 && asusParsed?.chargeState == .discharging, "ASUS ROG Harpe II Ace 53% discharging")
expect(AsusRogProtocol.isWakeRefusal([0x03, 0xFF, 0xAA, 0x00]) == true, "ASUS ROG FF AA wake refusal detected")
expect(AsusRogProtocol.parseBatteryReply([0x12, 0x07, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]) == nil, "ASUS ROG standby 0% ignored")

// Corsair Bragi confirmed trace: 01 02 00 26 02 -> 550 tenths = 55%
let corsairLevelRx: [UInt8] = [0x01, 0x02, 0x00, 0x26, 0x02, 0x00]
expect(CorsairBragiProtocol.parseBatteryTenths(corsairLevelRx) == 550, "Corsair Bragi 0x0226 = 550 tenths (55%)")
expect(CorsairBragiProtocol.parseChargeStatus([0x01, 0x02, 0x00, 0x01, 0x00]) == .charging, "Corsair Bragi charge state 1 = charging")
expect(CorsairBragiProtocol.parseChargeStatus([0x01, 0x02, 0x00, 0x03, 0x00]) == .full, "Corsair Bragi charge state 3 = full")

// HyperX Haste 2 S confirmed trace: 51 02 2f 00 1c 00 e8 0e -> 47%, discharging, 28C
let hxRx: [UInt8] = [0x51, 0x02, 0x2F, 0x00, 0x1C, 0x00, 0xE8, 0x0E]
let hxParsed = HyperXNgenuityProtocol.parseNgenuityBatteryReply(hxRx)
expect(hxParsed?.percent == 47 && hxParsed?.chargeState == .discharging && hxParsed?.temperatureC == 28, "HyperX Haste 2 S 47% 28C")
let hxLegacy = HyperXNgenuityProtocol.parseLegacyHasteReply([0x51, 0x00, 0x00, 0x00, 0x5A, 0x01])
expect(hxLegacy?.percent == 90 && hxLegacy?.chargeState == .charging, "HyperX Haste 1 legacy 90% charging")

// WLmouse / G-Wolves 64B Feature trace: A1 00 02 02 00 83 01 50 -> 80% charging
var wlRx = [UInt8](repeating: 0, count: 64)
wlRx[0] = 0xA1; wlRx[2] = 0x02; wlRx[3] = 0x02; wlRx[5] = 0x83; wlRx[6] = 0x01; wlRx[7] = 0x50
let wlParsed = WlmouseFeatureProtocol.parseBatteryReply(wlRx)
expect(wlParsed?.percent == 80 && wlParsed?.chargeState == .charging, "WLmouse/G-Wolves 64B Feature 80% charging")

expect(MouseVendorCatalog.isCompxVgn(0x3057) && MouseVendorCatalog.isCompxVgn(0x3770) && MouseVendorCatalog.isAsusRog(0x0B05) && MouseVendorCatalog.isCorsair(0x1B1C), "Expanded multi-brand catalog flags")

// 17. Keyboard discovery, hidutil modifier mappings, backward-compatible preferences & ASUS keyboard battery tests
let winKb = KeyboardModifierProfile(swapOptionAndCommand: true, capsLockAction: .escape)
let hidMap = winKb.buildHidutilMappings()
expect(hidMap.count == 5, "Windows layout + Caps->Esc produces 5 hidutil entries")
expect(hidMap.first?["HIDKeyboardModifierMappingSrc"] == 0x7000000E2 && hidMap.first?["HIDKeyboardModifierMappingDst"] == 0x7000000E3, "Left Option -> Left Command")
expect(hidMap.last?["HIDKeyboardModifierMappingSrc"] == 0x700000039 && hidMap.last?["HIDKeyboardModifierMappingDst"] == 0x700000029, "Caps Lock -> Escape")
expect(KeyboardModifierProfile.macOSDefault.buildHidutilMappings().isEmpty, "Default keyboard profile emits empty hidutil array")

// ASUS ROG Strix Scope keyboard battery reply: 12 01 00 00 00 50 00 00 01 -> 80% charging
let asusKbRx: [UInt8] = [0x12, 0x01, 0x00, 0x00, 0x00, 0x50, 0x00, 0x00, 0x01, 0x00]
let asusKbParsed = AsusRogProtocol.parseKeyboardBatteryReply(asusKbRx)
expect(asusKbParsed?.percent == 80 && asusKbParsed?.chargeState == .charging, "ASUS ROG keyboard 0x12 0x01 80% charging")

// Backward-compatible AppPreferences decode (old v2.x JSON without keyboardModifiersByDeviceKey)
let oldPrefsJson = """
{"perMouseProfilesEnabled":true,"profilesByDeviceKey":{}}
""".data(using: .utf8)!
let decodedPrefs = try? JSONDecoder().decode(AppPreferences.self, from: oldPrefsJson)
expect(decodedPrefs != nil && decodedPrefs!.keyboardModifiersByDeviceKey.isEmpty && decodedPrefs!.perMouseProfilesEnabled == true, "AppPreferences backward-compatible decode")

expect(MouseVendorCatalog.brandName(vid: 0x19F5, manufacturer: "") == "NuPhy", "Keyboard brand NuPhy")
expect(MouseVendorCatalog.brandName(vid: 0x31E3, manufacturer: "") == "Wooting", "Keyboard brand Wooting")
expect(MouseVendorCatalog.brandName(vid: 0x0853, manufacturer: "") == "HHKB / Topre (PFU)", "Keyboard brand HHKB")
expect(MouseVendorCatalog.brandName(vid: 0xFEED, manufacturer: "") == "QMK / VIA 客制化键盘", "Keyboard brand QMK/VIA")

// 18. Combo 2.4G receiver classification (YICHIP 3151:3020) & YiChip BLE brand detection
expect(MouseVendorCatalog.brandName(vid: 0x04E8, manufacturer: "YiChip", product: "5.2 Qwerty") == "易兆无线 (YICHIP)", "5.2 Qwerty YiChip brand overrides spoofed Samsung VID")
expect(MouseVendorCatalog.brandName(vid: 0x04E8, manufacturer: "", product: "3.0 Qwerty  ") == "易兆无线 (YICHIP)", "3.0 Qwerty brand overrides spoofed Samsung VID")
expect(MouseVendorCatalog.brandName(vid: 0x0000, manufacturer: "", product: "Unknown BLE") == "蓝牙无线外设", "Generic BLE 0000:0000 brand neutral")

expect(
    MouseVendorCatalog.classifyDeviceCategory(
        vid: 0x3151, pid: 0x3020, manufacturer: "YICHIP", product: "Wireless Device",
        hasMouseInterface: true, hasKeyboardInterface: true, hasPrimaryKeyboardInterface: true, isKnownXiaomiMouse: false
    ) == .keyboard,
    "YICHIP 3151:3020 if0=Keyboard + if1=Mouse classified as keyboard"
)
expect(
    MouseVendorCatalog.classifyDeviceCategory(
        vid: 0x04E8, pid: 0x7021, manufacturer: "YiChip", product: "5.2 Qwerty",
        hasMouseInterface: false, hasKeyboardInterface: true, hasPrimaryKeyboardInterface: true, isKnownXiaomiMouse: false
    ) == .keyboard,
    "5.2 Qwerty BLE classified as keyboard"
)
expect(
    MouseVendorCatalog.classifyDeviceCategory(
        vid: 0x2717, pid: 0x50A5, manufacturer: "XiaoMi", product: "XiaoMi Mouse X1",
        hasMouseInterface: true, hasKeyboardInterface: true, hasPrimaryKeyboardInterface: false, isKnownXiaomiMouse: true
    ) == .mouse,
    "XiaoMi X1 with macro keyboard interface stays mouse"
)
expect(
    MouseVendorCatalog.classifyDeviceCategory(
        vid: 0x17EF, pid: 0x617D, manufacturer: "Lenovo", product: "Legion M5 Wireless Gaming Mouse_wired",
        hasMouseInterface: true, hasKeyboardInterface: true, hasPrimaryKeyboardInterface: false, isKnownXiaomiMouse: false
    ) == .mouse,
    "Lenovo Legion M5 stays mouse"
)
expect(
    MouseVendorCatalog.classifyDeviceCategory(
        vid: 0x046D, pid: 0xC548, manufacturer: "Logitech", product: "USB Receiver",
        hasMouseInterface: true, hasKeyboardInterface: true, hasPrimaryKeyboardInterface: true, isKnownXiaomiMouse: false
    ) == .mouse,
    "Logitech Bolt/Unifying receiver stays mouse"
)
expect(
    MouseVendorCatalog.classifyDeviceCategory(
        vid: 0x046D, pid: 0xB35B, manufacturer: "Logitech", product: "MX Keys",
        hasMouseInterface: false, hasKeyboardInterface: true, hasPrimaryKeyboardInterface: true, isKnownXiaomiMouse: false
    ) == .keyboard,
    "Logitech MX Keys Bluetooth stays keyboard"
)
expect(
    MouseVendorCatalog.classifyDeviceCategory(
        vid: 0x1532, pid: 0x00B7, manufacturer: "Razer", product: "Razer Viper V3 Pro",
        hasMouseInterface: true, hasKeyboardInterface: true, hasPrimaryKeyboardInterface: false, isKnownXiaomiMouse: false
    ) == .mouse,
    "Razer gaming mouse with if1 macro keyboard stays mouse"
)

// 19. Declarative JSON Protocol v2 (checksums, bitmask, u16 tenths, mV curve, schema validation)
let sum16Rule = CustomProtocolRule(
    id: "test_sum16", name: "Sum16 Test", vidHex: "0x2717", pidHex: "0x50A5", usagePageHex: "0xFFFF",
    reportType: "feature", reportID: 0, reportLength: 64, queryHex: "00 08 81 01 02 00",
    checksumType: "sum16_le", checksumRange: [0, 61], checksumOffset: 62,
    matchOffset: 0, matchValueHex: "0x01", percentOffset: 6, percentEncoding: "u8"
)
let builtSum16 = sum16Rule.buildQueryFrame()
expect(builtSum16.count == 64 && builtSum16[62] == 0x8C && builtSum16[63] == 0x00, "JSON v2 sum16_le checksum computed accurately")
expect(sum16Rule.validate().isEmpty, "Valid v2 rule passes schema validator")

let compxRule = CustomProtocolRule(
    id: "test_compx", name: "CompX v2", vidHex: "0x3554", pidHex: "0xF5D5", usagePageHex: "0xFF02",
    reportType: "output_input", reportID: 8, reportLength: 17, queryHex: "08 04",
    checksumType: "compx_0x55", checksumRange: [0, 15], checksumOffset: 16,
    matchOffset: 1, matchValueHex: "0x04", percentOffset: 6, percentEncoding: "u8_mask", percentMask: 0x7F,
    chargeStateOffset: 6, chargingBitMask: 0x80
)
let builtCompx = compxRule.buildQueryFrame()
expect(builtCompx.count == 17 && builtCompx[16] == UInt8((0x55 - 0x0C) & 0xFF), "JSON v2 compx_0x55 checksum computed")
let parsedBitmask = compxRule.parseReply([0x08, 0x04, 0, 0, 0, 0, 0x80 | 78, 0])
expect(parsedBitmask?.percent == 78 && parsedBitmask?.chargeState == .charging, "JSON v2 u8_mask + chargingBitMask extracts 78% charging")

let tenthsRule = CustomProtocolRule(
    id: "test_tenths", name: "Tenths", vidHex: "0x1B1C", pidHex: "0x1B99", usagePageHex: "0xFF42",
    reportType: "output_input", reportID: 0, reportLength: 16, queryHex: "08 02 0F",
    percentOffset: 3, percentEncoding: "u16_le_tenths"
)
let parsedTenths = tenthsRule.parseReply([0x01, 0x02, 0x00, 0x26, 0x02, 0x00])
expect(parsedTenths?.percent == 55, "JSON v2 u16_le_tenths parses 550 -> 55%")

let mvRule = CustomProtocolRule(
    id: "test_mv", name: "LiPo mV", vidHex: "0x1234", pidHex: "0x5678", usagePageHex: "0xFF00",
    reportType: "feature", reportID: 0, reportLength: 16, queryHex: "01",
    percentOffset: 2, percentEncoding: "mv_u16_le"
)
// 3980 mV = 0x0F8C -> LE [0x8C, 0x0F] -> 80%
let parsedMv = mvRule.parseReply([0x01, 0x00, 0x8C, 0x0F, 0x00])
expect(parsedMv?.percent == 80, "JSON v2 mv_u16_le 3980mV -> 80%")

let badRule = CustomProtocolRule(
    id: "", name: "Bad", vidHex: "ZZ", pidHex: "0x01", usagePageHex: "0xFF00",
    reportType: "invalid", reportID: 999, reportLength: 4, queryHex: "",
    checksumType: "unknown_algo", percentOffset: 10
)
expect(badRule.validate().count >= 5, "Schema validator catches invalid fields")

// 20. Per-App Exclusion List & Localization (L10n)
let enhExcl = EventEnhancementSettings(reverseMouseWheel: true, excludedAppBundleIDs: ["org.blenderfoundation.blender", "com.autodesk.AutoCAD"])
expect(enhExcl.isAppExcluded("org.blenderfoundation.blender"), "Exact Bundle ID excluded")
expect(enhExcl.isAppExcluded("COM.AUTODESK.AUTOCAD"), "Case-insensitive Bundle ID excluded")
expect(!enhExcl.isAppExcluded("com.apple.Safari"), "Non-excluded app passes")

MouseEventEngine.shared.setFrontmostBundleID("org.blenderfoundation.blender")
_ = MouseEventEngine.shared.configure(EventEnhancementSettings(reverseMouseWheel: false, excludedAppBundleIDs: ["org.blenderfoundation.blender"]))
expect(MouseEventEngine.shared.shouldBypassCurrentApp(), "MouseEventEngine bypasses excluded frontmost app")
MouseEventEngine.shared.setFrontmostBundleID("com.apple.Finder")
expect(!MouseEventEngine.shared.shouldBypassCurrentApp(), "MouseEventEngine active for non-excluded app")

let savedLang = L10n.language
L10n.language = .en
expect(L10n.isEnglish && L10n.t("中文", "English") == "English", "L10n English mode")
L10n.language = .zhHans
expect(!L10n.isEnglish && L10n.t("中文", "English") == "中文", "L10n Simplified Chinese mode")
L10n.language = savedLang

// 21. System-Layer MockHidTransport + DriverRegistry Integration Tests
let registry = DriverRegistry(drivers: DriverRegistry.builtInDrivers())
expect(registry.drivers.count >= 9, "DriverRegistry ships 9+ modular brand drivers")

// 21a. Mock ASUS ROG mouse with 0xFF 0xAA wake refusal on attempt 0 -> 53% on attempt 1
let mockAsus = MockHidTransport(
    vid: 0x0B05, pid: 0x1B2C, manufacturer: "ASUSTeK", product: "ROG Harpe II Ace",
    interfaceInfo: HidInterfaceInfo(interfaceNumber: 2, primaryUsagePage: 0xFF00, primaryUsage: 0x01, maxInputSize: 64, maxOutputSize: 64, reportIDs: [3])
)
mockAsus.outputResponder = { _, _, callIdx in
    if callIdx == 0 { return [0x03, 0xFF, 0xAA, 0x00, 0x00, 0x00] }
    return [0x03, 0x12, 0x07, 0x00, 0x00, 0x35, 0x02, 0x14, 0xFD, 0x0E, 0x00, 0x00]
}
let asusRes = registry.queryFirstMatch(context: DriverQueryContext(
    vid: 0x0B05, pid: 0x1B2C, category: .mouse, connection: .receiver24G,
    manufacturer: "ASUSTeK", product: "ROG Harpe II Ace", transports: [mockAsus]
))
expect(asusRes?.battery?.percent == 53 && mockAsus.sentOutputReports.count == 2, "Mock ASUS ROG retries after FF AA wake refusal and reads 53%")

// 21b. Mock Corsair Bragi double-read (level 550 tenths = 55% + charge status 1 = charging)
let mockCorsair = MockHidTransport(
    vid: 0x1B1C, pid: 0x1BA8, manufacturer: "Corsair", product: "Dark Core RGB PRO",
    interfaceInfo: HidInterfaceInfo(interfaceNumber: 1, primaryUsagePage: 0xFF42, primaryUsage: 0x0001, maxInputSize: 64, maxOutputSize: 64)
)
mockCorsair.outputResponder = { _, tx, _ in
    if tx.count > 2 && tx[2] == CorsairBragiProtocol.propBatteryLevel {
        return [0x01, 0x02, 0x00, 0x26, 0x02, 0x00]
    }
    return [0x01, 0x02, 0x00, 0x01, 0x00, 0x00]
}
let corsairRes = registry.queryFirstMatch(context: DriverQueryContext(
    vid: 0x1B1C, pid: 0x1BA8, category: .mouse, connection: .receiver24G,
    manufacturer: "Corsair", product: "Dark Core RGB PRO", transports: [mockCorsair]
))
expect(corsairRes?.battery?.percent == 55 && corsairRes?.battery?.chargeState == .charging, "Mock Corsair Bragi double-read returns 55% charging")

// 21c. Mock HyperX NGENUITY (47% discharging, 28C)
let mockHyperX = MockHidTransport(
    vid: 0x03F0, pid: 0x098F, manufacturer: "HP", product: "HyperX Pulsefire Haste 2 S",
    interfaceInfo: HidInterfaceInfo(interfaceNumber: 2, primaryUsagePage: 0xFF90, primaryUsage: 0x0001, maxInputSize: 64, maxOutputSize: 64)
)
mockHyperX.outputResponder = { _, _, _ in
    [0x51, 0x02, 0x2F, 0x00, 0x1C, 0x00, 0xE8, 0x0E]
}
let hxRes = registry.queryFirstMatch(context: DriverQueryContext(
    vid: 0x03F0, pid: 0x098F, category: .mouse, connection: .receiver24G,
    manufacturer: "HP", product: "HyperX Pulsefire Haste 2 S", transports: [mockHyperX]
))
expect(hxRes?.battery?.percent == 47 && hxRes?.battery?.temperatureC == 28, "Mock HyperX NGENUITY returns 47% & 28C")

// 21d. Mock CompX / VGN / ATK (88% charging)
let mockCompx = MockHidTransport(
    vid: 0x3554, pid: 0xF5D5, manufacturer: "CompX", product: "VGN Dragonfly F1 Pro",
    interfaceInfo: HidInterfaceInfo(interfaceNumber: 1, primaryUsagePage: 0xFF02, primaryUsage: 0x0001, maxInputSize: 17, maxOutputSize: 17, reportIDs: [8])
)
mockCompx.outputResponder = { _, _, _ in
    var rx = [UInt8](repeating: 0, count: 17)
    rx[0] = 0x08; rx[1] = 0x04; rx[6] = 88; rx[7] = 1
    rx[16] = CompxVgnProtocol.checksum(rx)
    return rx
}
let compxRes = registry.queryFirstMatch(context: DriverQueryContext(
    vid: 0x3554, pid: 0xF5D5, category: .mouse, connection: .receiver24G,
    manufacturer: "CompX", product: "VGN Dragonfly F1 Pro", transports: [mockCompx]
))
expect(compxRes?.battery?.percent == 88 && compxRes?.battery?.chargeState == .charging, "Mock CompX/VGN driver returns 88% charging")

// 21e. Mock AULA SC580 (84% discharging + PAW3311 + 1600 DPI)
let mockAula = MockHidTransport(
    vid: 0x089D, pid: 0x062F, manufacturer: "AULA", product: "SC580",
    interfaceInfo: HidInterfaceInfo(interfaceNumber: 1, primaryUsagePage: 0xFF02, primaryUsage: 0x0000, maxInputSize: 32, maxOutputSize: 32)
)
mockAula.outputResponder = { _, tx, _ in
    if tx[0] == AulaSC580Protocol.cmdGetInfo {
        var rx = [UInt8](repeating: 0, count: 32)
        rx[0] = 0x30; rx[1] = 0x00; rx[2] = 0x01; rx[3] = 0x0B
        rx[4] = 0x41; rx[5] = 0x55; rx[6] = 0x4C; rx[7] = 0x41
        rx[8] = 0x04; rx[9] = 0x03; rx[10] = 0x11; rx[12] = 0x00; rx[13] = 84; rx[14] = 0x01
        rx[31] = AulaSC580Protocol.checksum(rx)
        return rx
    }
    var rx = [UInt8](repeating: 0, count: 32)
    rx[0] = 0x13; rx[1] = 0x00; rx[2] = 0x01; rx[3] = 0x19
    rx[4] = 0x16 // active stage 2 (index 1), 6 stages
    let idx800 = UInt8(AulaSC580Protocol.dpiValueToIndex(800) ?? 15)
    let idx1600 = UInt8(AulaSC580Protocol.dpiValueToIndex(1600) ?? 31)
    rx[5] = idx800
    rx[9] = idx1600
    rx[13] = idx1600; rx[17] = idx1600; rx[21] = idx1600; rx[25] = idx1600
    rx[31] = AulaSC580Protocol.checksum(rx)
    return rx
}
let aulaRes = registry.queryFirstMatch(context: DriverQueryContext(
    vid: 0x089D, pid: 0x062F, category: .mouse, connection: .receiver24G,
    manufacturer: "AULA", product: "SC580", transports: [mockAula]
))
expect(aulaRes?.battery?.percent == 84 && aulaRes?.dpiX == 1600, "Mock AULA SC580 driver reads 84% & 1600 DPI")

// 21f. Mock Custom JSON v2 plugin via DriverRegistry
let mockCustom = MockHidTransport(
    vid: 0x1234, pid: 0x5678, manufacturer: "CustomLab", product: "TestMouse",
    interfaceInfo: HidInterfaceInfo(interfaceNumber: 0, primaryUsagePage: 0xFF00, primaryUsage: 0x01, maxFeatureSize: 16)
)
mockCustom.featureResponder = { _, _ in [0x01, 0x00, 0x8C, 0x0F, 0x00] }
let customRes = registry.queryFirstMatch(context: DriverQueryContext(
    vid: 0x1234, pid: 0x5678, category: .mouse, connection: .receiver24G,
    manufacturer: "CustomLab", product: "TestMouse", transports: [mockCustom], customRules: [mvRule]
))
expect(customRes?.battery?.percent == 80, "Mock Custom JSON v2 driver reads 80% from mV curve")

print("Tests finished: \(passed) passed, \(failed) failed")
if failed > 0 { exit(1) }
