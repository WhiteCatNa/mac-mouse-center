import Foundation
import Testing
import MacMouseCore
import MacMouseSystem

@Suite("MacMouseCore & MacMouseSystem Integration Suite")
struct MacMouseCenterTests {

    @Test("Xiaomi X1 protocol framing & battery parse")
    func testXiaomiX1Protocol() {
        let req = XiaomiX1Protocol.makeFrame(
            category: XiaomiX1Protocol.catPower,
            cmd: XiaomiX1Protocol.cmdBatteryLevel,
            lenField: 0x01,
            isDongle: true
        )
        #expect(req.count == 64)
        #expect(XiaomiX1Protocol.isValidChecksum(req))

        var rx = [UInt8](repeating: 0, count: 64)
        rx[0] = 0x01; rx[1] = 0x08; rx[2] = 0x81; rx[6] = 92
        let sum = XiaomiX1Protocol.checksum(rx)
        rx[62] = UInt8(sum & 0xFF); rx[63] = UInt8((sum >> 8) & 0xFF)
        #expect(XiaomiX1Protocol.isAckOk(rx, category: 0x08, cmd: 0x81))
        #expect(XiaomiX1Protocol.parseBatteryLevel(rx) == 92)
    }

    @Test("Combo 2.4G receiver & brand classification")
    func testComboClassification() {
        #expect(MouseVendorCatalog.classifyDeviceCategory(
            vid: 0x3151, pid: 0x3020, manufacturer: "YICHIP", product: "Wireless Device",
            hasMouseInterface: true, hasKeyboardInterface: true, hasPrimaryKeyboardInterface: true, isKnownXiaomiMouse: false
        ) == .keyboard)
        #expect(MouseVendorCatalog.classifyDeviceCategory(
            vid: 0x2717, pid: 0x50A5, manufacturer: "XiaoMi", product: "XiaoMi Mouse X1",
            hasMouseInterface: true, hasKeyboardInterface: true, hasPrimaryKeyboardInterface: false, isKnownXiaomiMouse: true
        ) == .mouse)
        #expect(MouseVendorCatalog.brandName(vid: 0x04E8, manufacturer: "YiChip", product: "5.2 Qwerty") == "易兆无线 (YICHIP)")
    }

    @Test("Declarative JSON v2 checksums, encodings, and schema validation")
    func testCustomProtocolV2() {
        let rule = CustomProtocolRule(
            id: "compx_test", name: "CompX", vidHex: "0x3554", pidHex: "0xF5D5", usagePageHex: "0xFF02",
            reportType: "output_input", reportID: 8, reportLength: 17, queryHex: "08 04",
            checksumType: "compx_0x55", checksumRange: [0, 15], checksumOffset: 16,
            matchOffset: 1, matchValueHex: "0x04", percentOffset: 6, percentEncoding: "u8_mask", percentMask: 0x7F,
            chargeStateOffset: 6, chargingBitMask: 0x80
        )
        #expect(rule.validate().isEmpty)
        let frame = rule.buildQueryFrame()
        #expect(frame.count == 17)
        #expect(frame[16] == UInt8((0x55 - 0x0C) & 0xFF))
        let reading = rule.parseReply([0x08, 0x04, 0, 0, 0, 0, 0x80 | 64, 0])
        #expect(reading?.percent == 64)
        #expect(reading?.chargeState == .charging)
    }

    @Test("Per-App Exclusion List & L10n runtime switch")
    func testAppExclusionsAndL10n() {
        let enh = EventEnhancementSettings(reverseMouseWheel: true, excludedAppBundleIDs: ["org.blenderfoundation.blender"])
        #expect(enh.isAppExcluded("org.blenderfoundation.blender"))
        #expect(enh.isAppExcluded("ORG.BLENDERFOUNDATION.BLENDER"))
        #expect(!enh.isAppExcluded("com.apple.Safari"))

        let prev = L10n.language
        L10n.language = .en
        #expect(L10n.t("中文", "English") == "English")
        L10n.language = .zhHans
        #expect(L10n.t("中文", "English") == "中文")
        L10n.language = prev
    }

    @Test("DriverRegistry + MockHidTransport end-to-end integration")
    func testMockDriverRegistryIntegration() {
        let registry = DriverRegistry(drivers: DriverRegistry.builtInDrivers())

        // ASUS ROG wake-retry
        let mockAsus = MockHidTransport(
            vid: 0x0B05, pid: 0x1B2C, manufacturer: "ASUSTeK", product: "ROG Harpe II Ace",
            interfaceInfo: HidInterfaceInfo(interfaceNumber: 2, primaryUsagePage: 0xFF00, primaryUsage: 0x01, maxInputSize: 64, maxOutputSize: 64, reportIDs: [3])
        )
        mockAsus.outputResponder = { _, _, idx in
            idx == 0 ? [0x03, 0xFF, 0xAA, 0, 0, 0] : [0x03, 0x12, 0x07, 0, 0, 0x35, 0x02, 0x14, 0xFD, 0x0E, 0, 0]
        }
        let asusRes = registry.queryFirstMatch(context: DriverQueryContext(
            vid: 0x0B05, pid: 0x1B2C, category: .mouse, connection: .receiver24G,
            manufacturer: "ASUSTeK", product: "ROG Harpe II Ace", transports: [mockAsus]
        ))
        #expect(asusRes?.battery?.percent == 53)
        #expect(mockAsus.sentOutputReports.count == 2)

        // Corsair Bragi double-read
        let mockCorsair = MockHidTransport(
            vid: 0x1B1C, pid: 0x1BA8, manufacturer: "Corsair", product: "Dark Core",
            interfaceInfo: HidInterfaceInfo(interfaceNumber: 1, primaryUsagePage: 0xFF42, primaryUsage: 0x0001, maxInputSize: 64, maxOutputSize: 64)
        )
        mockCorsair.outputResponder = { _, tx, _ in
            tx[2] == CorsairBragiProtocol.propBatteryLevel ? [0x01, 0x02, 0x00, 0x26, 0x02, 0x00] : [0x01, 0x02, 0x00, 0x03, 0x00, 0x00]
        }
        let corsairRes = registry.queryFirstMatch(context: DriverQueryContext(
            vid: 0x1B1C, pid: 0x1BA8, category: .mouse, connection: .receiver24G,
            manufacturer: "Corsair", product: "Dark Core", transports: [mockCorsair]
        ))
        #expect(corsairRes?.battery?.percent == 55)
        #expect(corsairRes?.battery?.chargeState == .full)
    }
}
