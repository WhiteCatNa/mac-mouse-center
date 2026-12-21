import Foundation
import IOKit
import IOKit.hid
import XiaomiMouseCore

private struct RawHidEntry {
    let device: IOHIDDevice
    let vid: Int
    let pid: Int
    let manufacturer: String
    let product: String
    let serialNumber: String?
    let transport: String
    let locationID: Int?
    let interfaceNumber: Int?
    let primaryUsagePage: Int
    let primaryUsage: Int
    let maxInputSize: Int
    let maxOutputSize: Int
    let maxFeatureSize: Int
    let reportIntervalUs: Int?
    let descriptor: [UInt8]
    let bcdDevice: Int?
    let usbLinkSpeedMbps: Int?
    let usbPowerAllocatedMa: Int?
    let builtIn: Bool
    let deviceAddress: String?
    let modelNumber: String?
}

private struct MacOSBluetoothBatteryInfo {
    let name: String
    let addressNormalized: String
    let vid: Int?
    let pid: Int?
    let batteryPercent: Int?
    let firmwareVersion: String?
}

public enum DeviceScanFilter {
    case all
    case miceOnly
    case keyboardsOnly
}

private struct DeviceGroupKey: Hashable {
    let vid: Int
    let pid: Int
    let locationID: Int
    let transport: String
}

public enum SettingsError: LocalizedError {
    case deviceNotFound
    case unsupportedProtocol(String)
    case openFailed
    case invalidParameter(String)
    case readFailed(String)
    case writeFailed(String)
    case verificationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .deviceNotFound:
            return "未找到目标鼠标的可配置 HID 接口，请确认鼠标已连接并处于唤醒状态。"
        case .unsupportedProtocol(let msg):
            return "该型号暂不支持参数修改：\(msg)"
        case .openFailed:
            return "无法打开鼠标配置接口，请确认没有其他驱动/程序独占该设备。"
        case .invalidParameter(let msg):
            return "参数超出安全范围：\(msg)"
        case .readFailed(let msg):
            return "读取鼠标当前设置失败：\(msg)"
        case .writeFailed(let msg):
            return "写入鼠标设置失败：\(msg)"
        case .verificationFailed(let msg):
            return "写入后回读校验不一致：\(msg)"
        }
    }
}

public final class SystemScanner {
    private static let hidIoLock = NSLock()
    private static var btCacheTimestamp: TimeInterval = 0
    private static var btCacheItems: [MacOSBluetoothBatteryInfo] = []
    private static var aulaLastPollingHz: [String: Int] = [:]
    private static var aulaLastSleepSeconds: [String: Int] = [:]

    private static func enumerateHidDevices() -> [IOHIDDevice] {
        var iter: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOHIDDeviceKey), &iter)
        guard kr == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iter) }

        var devices: [IOHIDDevice] = []
        while true {
            let svc = IOIteratorNext(iter)
            if svc == IO_OBJECT_NULL { break }
            defer { IOObjectRelease(svc) }
            if let dev = IOHIDDeviceCreate(kCFAllocatorDefault, svc) {
                devices.append(dev)
            }
        }
        return devices
    }

    public static func hasInputMonitoringAccess() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    @discardableResult
    public static func requestInputMonitoringAccess() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    public static func scan(
        includeExperimentalProbe: Bool = false,
        xiaomiOnly: Bool = false,
        filter: DeviceScanFilter = .all
    ) -> ScanResult {
        hidIoLock.lock()
        defer { hidIoLock.unlock() }
        return scanUnlocked(includeExperimentalProbe: includeExperimentalProbe, xiaomiOnly: xiaomiOnly, filter: filter)
    }

    private static func isInternalTransport(_ transport: String) -> Bool {
        let t = transport.uppercased()
        return t == "SPU" || t == "SPMI" || t == "FIFO" || t == "SPI" || t == "VIRTUAL"
    }

    private static func scanUnlocked(
        includeExperimentalProbe: Bool = false,
        xiaomiOnly: Bool = false,
        filter: DeviceScanFilter = .all
    ) -> ScanResult {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        let timestamp = formatter.string(from: Date())
        let customRules = CustomProtocolStore.load()

        let allDevices = enumerateHidDevices()
        var candidateGroups: [DeviceGroupKey: [RawHidEntry]] = [:]

        for dev in allDevices {
            let entry = extractEntry(dev)
            let isBleNamed = entry.transport.lowercased().contains("bluetooth")
                && !entry.product.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if entry.builtIn || isInternalTransport(entry.transport) || (entry.vid == 0 && entry.pid == 0 && !isBleNamed) {
                continue
            }
            let key = DeviceGroupKey(
                vid: entry.vid,
                pid: entry.pid,
                locationID: entry.locationID ?? 0,
                transport: entry.transport
            )
            candidateGroups[key, default: []].append(entry)
        }

        var reports: [DeviceReport] = []
        var otherReceivers: [String] = []

        for (key, entries) in candidateGroups {
            let hasMouseInterface = entries.contains { $0.primaryUsagePage == 0x01 && $0.primaryUsage == 0x02 }
            let hasKeyboardInterface = entries.contains { $0.primaryUsagePage == 0x01 && $0.primaryUsage == 0x06 }
            let isKnownXiaomi = XiaomiCatalog.lookup(vid: key.vid, pid: key.pid) != nil
            let isXiaomiMatch = entries.contains {
                XiaomiCatalog.isLikelyXiaomiMouse(
                    vid: $0.vid,
                    pid: $0.pid,
                    manufacturer: $0.manufacturer,
                    product: $0.product,
                    isMouseLike: hasMouseInterface
                )
            }
            guard hasMouseInterface || hasKeyboardInterface || isKnownXiaomi else { continue }

            let hasPrimaryKeyboardInterface = entries.contains {
                $0.primaryUsagePage == 0x01 && $0.primaryUsage == 0x06
                    && ($0.interfaceNumber == 0 || entries.count == 1)
            }
            let category = MouseVendorCatalog.classifyDeviceCategory(
                vid: key.vid,
                pid: key.pid,
                manufacturer: entries.first?.manufacturer ?? "",
                product: entries.first?.product ?? "",
                hasMouseInterface: hasMouseInterface,
                hasKeyboardInterface: hasKeyboardInterface,
                hasPrimaryKeyboardInterface: hasPrimaryKeyboardInterface,
                isKnownXiaomiMouse: isKnownXiaomi
            )
            if filter == .miceOnly && category != .mouse { continue }
            if filter == .keyboardsOnly && category != .keyboard { continue }

            // 排除内部虚拟触控板与内置键盘（保留外接 Apple Magic Mouse / Magic Keyboard）
            let firstProd = entries.first?.product.lowercased() ?? ""
            if key.vid == MouseVendorCatalog.appleVID {
                if firstProd.contains("trackpad") && !firstProd.contains("mouse") { continue }
                if firstProd.contains("apple internal") { continue }
            }

            if xiaomiOnly && !isXiaomiMatch {
                if let first = entries.first {
                    let label = String(
                        format: "%@ %@ (%04X:%04X, %@)",
                        first.manufacturer.isEmpty ? MouseVendorCatalog.brandName(vid: key.vid, manufacturer: "", product: first.product) : first.manufacturer,
                        first.product.isEmpty ? (category == .keyboard ? "HID 键盘" : "HID 鼠标") : first.product,
                        key.vid,
                        key.pid,
                        key.transport
                    )
                    otherReceivers.append(label)
                }
                continue
            }

            let sortedEntries = entries.sorted { ($0.interfaceNumber ?? 99, $0.primaryUsagePage) < ($1.interfaceNumber ?? 99, $1.primaryUsagePage) }
            reports.append(buildDeviceReport(
                key: key,
                category: category,
                entries: sortedEntries,
                customRules: customRules,
                includeExperimentalProbe: includeExperimentalProbe
            ))
        }

        reports.sort { lhs, rhs in
            func rank(_ d: DeviceReport) -> Int {
                var score = 0
                if d.category == .mouse { score += 5 }
                if d.supportsSettingsEdit { score += 100 }
                if d.battery?.percent != nil { score += 50 }
                if d.vid == XiaomiCatalog.xiaomiVID || d.vid == XiaomiCatalog.x1OemVID { score += 20 }
                if d.vid == MouseVendorCatalog.logitechVID || d.vid == MouseVendorCatalog.appleVID { score += 10 }
                return score
            }
            let r1 = rank(lhs), r2 = rank(rhs)
            if r1 != r2 { return r1 > r2 }
            return (lhs.vid, lhs.pid, lhs.locationID ?? 0) < (rhs.vid, rhs.pid, rhs.locationID ?? 0)
        }

        return ScanResult(
            timestamp: timestamp,
            devices: reports,
            otherMouseLikeReceivers: otherReceivers.sorted()
        )
    }

    public static func capturePackets(seconds: Int, includeStandardMouseTail: Bool = true) -> [CapturedPacket] {
        let allEntries = enumerateHidDevices().map(extractEntry).filter {
            !$0.builtIn && !isInternalTransport($0.transport) && !($0.vid == 0 && $0.pid == 0)
        }
        let mouseKeys = Set(allEntries.filter {
            ($0.primaryUsagePage == 0x01 && $0.primaryUsage == 0x02) || XiaomiCatalog.lookup(vid: $0.vid, pid: $0.pid) != nil
        }.map { DeviceGroupKey(vid: $0.vid, pid: $0.pid, locationID: $0.locationID ?? 0, transport: $0.transport) })
        let devs = allEntries.filter {
            mouseKeys.contains(DeviceGroupKey(vid: $0.vid, pid: $0.pid, locationID: $0.locationID ?? 0, transport: $0.transport))
        }.map(\.device)
        guard !devs.isEmpty else { return [] }
        guard let runLoop = CFRunLoopGetCurrent() else { return [] }

        final class CaptureState {
            var packets: [CapturedPacket] = []
            let includeTail: Bool
            init(includeTail: Bool) { self.includeTail = includeTail }
        }
        final class ContextBox {
            let state: CaptureState
            let ifLabel: String
            let isStdMouse: Bool
            let buffer: UnsafeMutablePointer<UInt8>
            let bufferLen: Int
            init(state: CaptureState, ifLabel: String, isStdMouse: Bool, bufferLen: Int) {
                self.state = state
                self.ifLabel = ifLabel
                self.isStdMouse = isStdMouse
                self.bufferLen = bufferLen
                self.buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferLen)
                self.buffer.initialize(repeating: 0, count: bufferLen)
            }
            deinit { buffer.deallocate() }
        }

        let state = CaptureState(includeTail: includeStandardMouseTail)
        var boxes: [ContextBox] = []
        var opened: [IOHIDDevice] = []

        for dev in devs {
            let entry = extractEntry(dev)
            guard entry.maxInputSize > 0 else { continue }
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { continue }
            opened.append(dev)
            let isStdMouse = entry.primaryUsagePage == 0x01 && entry.primaryUsage == 0x02
            let ifLabel = entry.interfaceNumber.map { String(format: "%04X:%04X if%d", entry.vid, entry.pid, $0) } ?? String(format: "%04X:%04X if?", entry.vid, entry.pid)
            let box = ContextBox(state: state, ifLabel: ifLabel, isStdMouse: isStdMouse, bufferLen: max(entry.maxInputSize, 64))
            boxes.append(box)
            let ctx = Unmanaged.passUnretained(box).toOpaque()
            IOHIDDeviceScheduleWithRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceRegisterInputReportCallback(dev, box.buffer, box.bufferLen, { context, _, _, _, reportID, report, reportLength in
                guard let context else { return }
                let box = Unmanaged<ContextBox>.fromOpaque(context).takeUnretainedValue()
                let slice = Array(UnsafeBufferPointer(start: report, count: reportLength))
                if !box.isStdMouse || reportID != 0 {
                    let ch = "\(box.ifLabel) RID=\(reportID) len=\(reportLength)"
                    box.state.packets.append(CapturedPacket(channel: ch, bytes: slice))
                } else if box.state.includeTail && slice.count >= 14 {
                    let ch = "\(box.ifLabel) TAIL(last5B)"
                    box.state.packets.append(CapturedPacket(channel: ch, bytes: Array(slice.suffix(5))))
                }
            }, ctx)
        }

        if opened.isEmpty { return [] }
        CFRunLoopRunInMode(.defaultMode, CFTimeInterval(max(1, seconds)), false)
        for dev in opened {
            IOHIDDeviceUnscheduleFromRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        _ = boxes.count
        return state.packets
    }

    public static func listen(seconds: Int, includeStandardMouse: Bool) {
        let allEntries = enumerateHidDevices().map(extractEntry).filter {
            !$0.builtIn && !isInternalTransport($0.transport) && !($0.vid == 0 && $0.pid == 0)
        }
        let mouseKeys = Set(allEntries.filter {
            ($0.primaryUsagePage == 0x01 && $0.primaryUsage == 0x02) || XiaomiCatalog.lookup(vid: $0.vid, pid: $0.pid) != nil
        }.map { DeviceGroupKey(vid: $0.vid, pid: $0.pid, locationID: $0.locationID ?? 0, transport: $0.transport) })
        let devs = allEntries.filter {
            mouseKeys.contains(DeviceGroupKey(vid: $0.vid, pid: $0.pid, locationID: $0.locationID ?? 0, transport: $0.transport))
        }.map(\.device)
        guard !devs.isEmpty else {
            print("未检测到外接鼠标 HID 设备。")
            return
        }

        final class ListenerState {
            var mouseEventCount = 0
            var vendorOrSpecialCount = 0
            var lastMouseTail: [UInt8]? = nil
            var tailChangeCount = 0
            let includeStandardMouse: Bool
            init(includeStandardMouse: Bool) {
                self.includeStandardMouse = includeStandardMouse
            }
        }
        final class ContextBox {
            let state: ListenerState
            let label: String
            let isStdMouse: Bool
            let buffer: UnsafeMutablePointer<UInt8>
            let bufferLen: Int
            init(state: ListenerState, label: String, isStdMouse: Bool, bufferLen: Int) {
                self.state = state
                self.label = label
                self.isStdMouse = isStdMouse
                self.bufferLen = bufferLen
                self.buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferLen)
                self.buffer.initialize(repeating: 0, count: bufferLen)
            }
            deinit {
                buffer.deallocate()
            }
        }

        let state = ListenerState(includeStandardMouse: includeStandardMouse)
        var boxes: [ContextBox] = []
        var openedDevices: [IOHIDDevice] = []
        guard let runLoop = CFRunLoopGetCurrent() else {
            fputs("无法获取当前 RunLoop\n", stderr)
            return
        }

        print("开始被动监听小米设备 Input Report，持续 \(seconds) 秒（纯只读，不发送任何命令）...")
        if !includeStandardMouse {
            print("提示：常规鼠标移动包仅计数（加 --all 可全部打印）；重点实时打印私有/状态/非零 ReportID 报文与扩展尾字节变化。")
            print("建议在此期间移动鼠标、切换开关或插拔充电线，观察是否出现状态报文。")
        }

        for dev in devs {
            let entry = extractEntry(dev)
            guard entry.maxInputSize > 0 else { continue }
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { continue }
            openedDevices.append(dev)
            let isStdMouse = entry.primaryUsagePage == 0x01 && entry.primaryUsage == 0x02
            let ifLabel = entry.interfaceNumber.map { "if\($0)" } ?? "if?"
            let label = String(format: "%04X:%04X %@ UP=0x%04X U=0x%04X", entry.vid, entry.pid, ifLabel, entry.primaryUsagePage, entry.primaryUsage)
            print("  已挂载: \(label) (maxIn=\(entry.maxInputSize)B)")

            let box = ContextBox(state: state, label: label, isStdMouse: isStdMouse, bufferLen: max(entry.maxInputSize, 64))
            boxes.append(box)
            let ctx = Unmanaged.passUnretained(box).toOpaque()
            IOHIDDeviceScheduleWithRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceRegisterInputReportCallback(dev, box.buffer, box.bufferLen, { context, _, _, _, reportID, report, reportLength in
                guard let context else { return }
                let box = Unmanaged<ContextBox>.fromOpaque(context).takeUnretainedValue()
                let slice = Array(UnsafeBufferPointer(start: report, count: reportLength))
                let isSpecial = !box.isStdMouse || reportID != 0
                var tailChanged = false
                if box.isStdMouse && slice.count >= 14 {
                    let tail = Array(slice.suffix(5))
                    if let prev = box.state.lastMouseTail, prev != tail {
                        tailChanged = true
                        box.state.tailChangeCount += 1
                    }
                    box.state.lastMouseTail = tail
                }
                if isSpecial || tailChanged || box.state.includeStandardMouse || box.state.mouseEventCount < 3 {
                    let hex = HexUtil.format(slice)
                    let tag = isSpecial ? "[SPECIAL]" : (tailChanged ? "[TAILCHG]" : "[MOUSE]  ")
                    print("\(tag) \(box.label) RID=\(reportID) len=\(reportLength): \(hex)")
                    if isSpecial {
                        box.state.vendorOrSpecialCount += 1
                    }
                }
                if box.isStdMouse {
                    box.state.mouseEventCount += 1
                }
            }, ctx)
        }

        if openedDevices.isEmpty {
            print("没有可打开的 Input Report 接口。")
            return
        }

        CFRunLoopRunInMode(.defaultMode, CFTimeInterval(seconds), false)

        for dev in openedDevices {
            IOHIDDeviceUnscheduleFromRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        _ = boxes.count
        print("监听结束：常规鼠标事件 \(state.mouseEventCount) 条，私有/特殊报告 \(state.vendorOrSpecialCount) 条，扩展尾字节变化 \(state.tailChangeCount) 次。")
    }

    private static func extractEntry(_ dev: IOHIDDevice) -> RawHidEntry {
        let vid = intProp(dev, kIOHIDVendorIDKey) ?? 0
        let pid = intProp(dev, kIOHIDProductIDKey) ?? 0
        let manufacturer = strProp(dev, kIOHIDManufacturerKey) ?? ""
        let product = strProp(dev, kIOHIDProductKey) ?? ""
        let serial = strProp(dev, kIOHIDSerialNumberKey)
        let transport = strProp(dev, kIOHIDTransportKey) ?? ""
        let locationID = intProp(dev, kIOHIDLocationIDKey)
        let primaryUP = intProp(dev, kIOHIDPrimaryUsagePageKey) ?? 0
        let primaryU = intProp(dev, kIOHIDPrimaryUsageKey) ?? 0
        let maxIn = intProp(dev, kIOHIDMaxInputReportSizeKey) ?? 0
        let maxOut = intProp(dev, kIOHIDMaxOutputReportSizeKey) ?? 0
        let maxFeat = intProp(dev, kIOHIDMaxFeatureReportSizeKey) ?? 0
        let interval = intProp(dev, kIOHIDReportIntervalKey)
        let descData = IOHIDDeviceGetProperty(dev, kIOHIDReportDescriptorKey as CFString) as? Data
        let desc = descData.map { [UInt8]($0) } ?? []
        let builtIn = (IOHIDDeviceGetProperty(dev, kIOHIDBuiltInKey as CFString) as? Bool) ?? false
        let deviceAddress = strProp(dev, "DeviceAddress")
        let modelNumber = strProp(dev, "ModelNumber")

        let usbMeta = walkUsbParents(service: IOHIDDeviceGetService(dev))
        let formattedAddr = deviceAddress?
            .replacingOccurrences(of: "-", with: ":")
            .uppercased()
        return RawHidEntry(
            device: dev,
            vid: vid,
            pid: pid,
            manufacturer: manufacturer,
            product: product,
            serialNumber: serial ?? usbMeta.serial ?? formattedAddr,
            transport: transport,
            locationID: locationID,
            interfaceNumber: usbMeta.interfaceNumber,
            primaryUsagePage: primaryUP,
            primaryUsage: primaryU,
            maxInputSize: maxIn,
            maxOutputSize: maxOut,
            maxFeatureSize: maxFeat,
            reportIntervalUs: interval,
            descriptor: desc,
            bcdDevice: usbMeta.bcdDevice,
            usbLinkSpeedMbps: usbMeta.speedMbps,
            usbPowerAllocatedMa: usbMeta.powerMa,
            builtIn: builtIn,
            deviceAddress: deviceAddress,
            modelNumber: modelNumber
        )
    }

    private struct UsbMeta {
        var interfaceNumber: Int?
        var bcdDevice: Int?
        var speedMbps: Int?
        var powerMa: Int?
        var serial: String?
    }

    private static func walkUsbParents(service: io_service_t) -> UsbMeta {
        var meta = UsbMeta()
        guard service != IO_OBJECT_NULL else { return meta }
        var current = service
        IOObjectRetain(current)
        for _ in 0..<8 {
            var parent: io_registry_entry_t = IO_OBJECT_NULL
            let kr = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            IOObjectRelease(current)
            if kr != KERN_SUCCESS || parent == IO_OBJECT_NULL { break }
            current = parent

            if meta.interfaceNumber == nil,
               let n = registryInt(current, "bInterfaceNumber") {
                meta.interfaceNumber = n
            }
            if meta.bcdDevice == nil,
               let n = registryInt(current, "bcdDevice") {
                meta.bcdDevice = n
            }
            if meta.speedMbps == nil,
               let bps = registryInt(current, "UsbLinkSpeed") {
                meta.speedMbps = max(1, bps / 1_000_000)
            }
            if meta.powerMa == nil,
               let ma = registryInt(current, "UsbPowerSinkAllocation") {
                meta.powerMa = ma
            }
            if meta.serial == nil,
               let s = registryString(current, "kUSBSerialNumberString") {
                meta.serial = s
            }
            if meta.speedMbps != nil && meta.powerMa != nil && meta.interfaceNumber != nil {
                IOObjectRelease(current)
                break
            }
        }
        return meta
    }

    private static func buildDeviceReport(
        key: DeviceGroupKey,
        category: DeviceCategory,
        entries: [RawHidEntry],
        customRules: [CustomProtocolRule],
        includeExperimentalProbe: Bool
    ) -> DeviceReport {
        let first = entries[0]
        let model = (category == .mouse) ? XiaomiCatalog.lookup(vid: key.vid, pid: key.pid) : nil
        let cleanedProd = first.product.trimmingCharacters(in: .whitespacesAndNewlines)
        let isAulaSC580Usb = (category == .mouse) && MouseVendorCatalog.isAulaSC580(vid: key.vid, pid: key.pid)
        let isAulaSC580Ble = (category == .mouse) && key.transport.lowercased().contains("bluetooth")
            && MouseVendorCatalog.isAulaSC580Bluetooth(product: cleanedProd)
        let brandName = (isAulaSC580Usb || isAulaSC580Ble)
            ? "狼蛛 (AULA)"
            : MouseVendorCatalog.brandName(vid: key.vid, manufacturer: first.manufacturer, product: cleanedProd)
        let displayName: String = {
            if let m = model { return m.displayName }
            if isAulaSC580Usb {
                return key.pid == 0x062F ? "狼蛛 AULA SC580 (2.4G)" : "狼蛛 AULA SC580 (有线)"
            }
            if isAulaSC580Ble {
                return "狼蛛 AULA SC580"
            }
            if key.vid == 0x17EF && cleanedProd.lowercased().contains("legion m5") {
                return cleanedProd.lowercased().contains("wired") ? "联想 Legion M5 (有线)" : "联想 Legion M5"
            }
            if category == .keyboard && key.vid == 0x3151 && key.pid == 0x3020 && cleanedProd.lowercased() == "wireless device" {
                return "YICHIP 无线键盘 (2.4G)"
            }
            if cleanedProd.isEmpty {
                return String(format: "%@ %@ (%04X:%04X)", brandName, category.rawValue, key.vid, key.pid)
            }
            return cleanedProd
        }()
        let lowerName = "\(first.manufacturer) \(cleanedProd)".lowercased()
        let connection: DeviceConnectionKind = {
            if key.transport.lowercased().contains("bluetooth") { return .bluetooth }
            if let hint = model?.connectionHint { return hint }
            if isAulaSC580Usb { return key.pid == 0x062F ? .receiver24G : .usbWired }
            if lowerName.contains("_wired") || lowerName.contains(" wired") || lowerName.contains("(wired)") || lowerName.contains("cable") {
                return .usbWired
            }
            if lowerName.contains("wireless") || lowerName.contains("receiver") || lowerName.contains("dongle") || lowerName.contains("unifying") || lowerName.contains("bolt") || lowerName.contains("lightspeed") || lowerName.contains("2.4g") {
                return .receiver24G
            }
            if key.transport.lowercased().contains("usb") {
                return .usbWired
            }
            return .usbComposite
        }()

        let hasLogitechHidpp = MouseVendorCatalog.isLogitech(key.vid)
            && entries.contains(where: { $0.primaryUsagePage == 0xFF00 && ($0.maxOutputSize >= 20 || $0.maxInputSize >= 20 || $0.maxOutputSize >= 7) })
        let hasRazerFeature = MouseVendorCatalog.isRazer(key.vid)
            && entries.contains(where: { $0.maxFeatureSize >= 90 || $0.primaryUsagePage >= 0xFF00 })
        let hasAulaSC580Vendor = isAulaSC580Usb
            && entries.contains(where: { $0.primaryUsagePage == 0xFF02 && $0.maxOutputSize >= 32 && $0.maxInputSize >= 32 })
        let hasAsusRog = MouseVendorCatalog.isAsusRog(key.vid)
            && entries.contains(where: { $0.primaryUsagePage >= 0xFF00 && ($0.maxOutputSize >= 64 || $0.maxInputSize >= 64) })
        let hasCorsairBragi = MouseVendorCatalog.isCorsair(key.vid)
            && entries.contains(where: { $0.primaryUsagePage == 0xFF42 && ($0.maxOutputSize >= 64 || $0.maxInputSize >= 64) })
        let hasHyperX = MouseVendorCatalog.isHyperX(vid: key.vid, product: cleanedProd)
            && entries.contains(where: { ($0.primaryUsagePage == 0xFF00 || $0.primaryUsagePage == 0xFF90) && ($0.maxOutputSize >= 64 || $0.maxInputSize >= 64) })
        let hasCompxVgn = MouseVendorCatalog.isCompxVgn(key.vid)
            && entries.contains(where: { $0.primaryUsagePage == 0xFF02 && ($0.maxOutputSize >= 16 || $0.maxInputSize >= 16) })
        let hasWlmouseFeature = MouseVendorCatalog.isWlmouseOrGWolves(key.vid)
            && !hasCompxVgn
            && entries.contains(where: { $0.primaryUsagePage >= 0xFF00 && $0.maxFeatureSize >= 64 })
        let hasSteelSeries = MouseVendorCatalog.isSteelSeries(key.vid)
            && entries.contains(where: { $0.primaryUsagePage >= 0xFF00 && ($0.maxOutputSize >= 32 || $0.maxInputSize >= 32) })

        let protocolSupport: ProtocolSupport = {
            if let m = model { return m.protocolSupport }
            if hasAulaSC580Vendor { return .aulaSC580 }
            if hasLogitechHidpp { return .logitechHidpp }
            if hasRazerFeature { return .razerHid }
            if hasAsusRog { return .asusRog }
            if hasCorsairBragi { return .corsairBragi }
            if hasHyperX { return .hyperxNgenuity }
            if hasCompxVgn { return .compxVgn }
            if hasWlmouseFeature { return .wlmouseFeature }
            if hasSteelSeries { return .steelseriesHid }
            if connection == .bluetooth { return .bluetoothGatt }
            if key.vid == MouseVendorCatalog.appleVID { return .hidBattery }
            return .unknown
        }()
        let modelNote: String = {
            if let m = model { return m.note }
            if hasAulaSC580Vendor { return "已支持狼蛛 AULA SC580 完整硬件协议（0xFF02 32B）：实时电量/充电状态、PAW3311 传感器、6 档板载 DPI（50–12000）、回报率（125–1000 Hz）与休眠时间写入。" }
            if isAulaSC580Ble { return "狼蛛 AULA SC580 蓝牙模式：已实时读取 BLE 电量并支持滚轮反转 / 120Hz 平滑滚动 / 侧键映射与独立手感；插入 USB-C 有线或 2.4G 接收器后还可直接修改板载 6 档 DPI（50–12000）、回报率（125–1000 Hz）与休眠时间。" }
            if hasLogitechHidpp { return "已支持罗技 HID++ 2.0 公开协议（动态特征发现）：电量、充电状态、DPI 与回报率读写。" }
            if hasRazerFeature { return "已支持雷蛇 OpenRazer 公开协议（90B Feature）：电量、充电状态、固件、DPI 与回报率读写。" }
            if hasAsusRog { return "已支持华硕 ROG / TUF 无线协议（0x12 0x07）：实时电量与充电状态读取。" }
            if hasCorsairBragi { return "已支持海盗船 Slipstream / Bragi 协议（0xFF42 0x0F/0x10）：高精度电量与充电状态读取。" }
            if hasHyperX { return "已支持 HyperX NGENUITY 协议（0x50/0x51）：实时电量、充电状态与电池温度读取。" }
            if hasCompxVgn { return "已支持 CompX 生态统一协议（VGN / VXE / ATK / 迈从 / Pulsar / Hitscan / Lamzu / G-Wolves 8K）：无线电量与充电状态读取。" }
            if hasWlmouseFeature { return "已支持 WLmouse / G-Wolves 64B Feature 协议（0x83）：无线电量与充电状态读取。" }
            if hasSteelSeries { return "已支持赛睿无线协议（0xD2 / 0x92）：无线电量与充电状态读取。" }
            if category == .keyboard {
                return "已支持外接键盘独立键位映射（Windows Alt↔Command 互换、Caps Lock 重映射为 Control/Escape）、按键重复速度与 F1–F12 功能键实时调节（免辅助功能权限）。"
            }
            if connection == .bluetooth { return "已支持系统蓝牙电量读取及全部 macOS 系统级鼠标手感调参。" }
            if connection == .usbWired { return "USB 有线鼠标（总线供电，无电池）；已识别硬件轮询率并支持全部 macOS 系统级鼠标手感调参。" }
            return "已自动识别设备与 HID 描述符，支持全部 macOS 系统级指针/滚轮/去加速调参；如需板载固件读写可在 protocols.json 扩展。"
        }()

        var battery: BatteryReading? = nil
        var fwVersion: String? = nil
        var protoSerial: String? = nil
        var btResolvedAddress: String? = nil
        var curPollingHz: Int? = nil
        var dpiX: Int? = nil
        var dpiY: Int? = nil
        var statusMessage = category == .keyboard
            ? "外接键盘已连接；支持按设备独立的 Alt↔Command 互换、Caps Lock 映射与按键重复速度调参。"
            : (connection == .usbWired
                ? "USB 有线直连供电；已支持 macOS 系统级指针与滚轮调参。"
                : "当前连接模式未上报标准电量；已支持 macOS 系统级指针与滚轮调参。")

        // 1. 提前检查是否同时检测到 X1 的有线 (50A6) 与接收器 (50A5)
        let hasX1Wired = key.vid == XiaomiCatalog.xiaomiVID && (key.pid == 0x50A6 || key.pid == 0x50A8)
        let hasX1Dongle = key.vid == XiaomiCatalog.xiaomiVID && (key.pid == 0x50A5 || key.pid == 0x50A7)

        // 2. 系统级 HID BatteryPercent 属性 + 标准 USB HID Battery Usage
        for e in entries {
            if let sysBatt = readSystemHidBattery(e.device) {
                battery = sysBatt
                break
            }
        }
        if battery == nil {
            for e in entries where e.primaryUsagePage >= 0x06 {
                if let stdBatt = readStandardHidBatteryElement(e.device) {
                    battery = stdBatt
                    break
                }
            }
        }
        if connection == .bluetooth {
            if let btInfo = lookupMacOSBluetoothBattery(address: first.deviceAddress, product: cleanedProd, vid: key.vid, pid: key.pid) {
                if battery == nil, let pct = btInfo.batteryPercent {
                    battery = BatteryReading(
                        percent: pct,
                        chargeState: pct <= 15 ? .lowDischarging : .discharging,
                        source: "macOS 蓝牙电池服务 (GATT)"
                    )
                    statusMessage = "已通过 macOS 蓝牙 GATT 电池服务读取。"
                }
                if fwVersion == nil, let btfw = btInfo.firmwareVersion, !btfw.isEmpty {
                    fwVersion = btfw
                }
                if !btInfo.addressNormalized.isEmpty {
                    btResolvedAddress = btInfo.addressNormalized.uppercased()
                }
            }
        }
        if fwVersion == nil, let modelNum = entries.compactMap(\.modelNumber).first, !modelNum.isEmpty {
            fwVersion = modelNum
        }

        // 3. 官方已验证协议
        var queriedOfficial = false
        if protocolSupport == .xiaomiX1 {
            if let target = entries.first(where: { $0.primaryUsagePage == 0xFFFF && $0.maxFeatureSize >= 64 }) {
                queriedOfficial = true
                let isDongle = hasX1Dongle
                let result = queryXiaomiX1(target.device, isDongle: isDongle, isWired: hasX1Wired)
                battery = result.battery
                fwVersion = result.firmware
                curPollingHz = result.pollingHz
                dpiX = result.dpiX
                dpiY = result.dpiY
                statusMessage = result.statusMessage
            } else {
                statusMessage = "识别到 XiaoMi Mouse X1/X2，但未找到 MI_02 (0xFFFF 64B Feature) 接口。"
            }
        } else if protocolSupport == .yuemiFFEF {
            if let target = entries.first(where: { $0.primaryUsagePage == 0xFFEF && $0.maxFeatureSize >= 64 }) {
                queriedOfficial = true
                let preferredDev: UInt8 = (key.pid == 0x5110) ? 0 : 1
                let result = queryYuemiFFEF(target.device, preferredDev: preferredDev)
                battery = result.battery
                fwVersion = result.firmware
                protoSerial = result.serial
                statusMessage = result.statusMessage
            } else {
                statusMessage = "识别到小米电竞鼠标 2，但未找到 0xFFEF (64B Feature) 接口。"
            }
        } else if protocolSupport == .yuemiFF03 {
            if let target = entries.first(where: { $0.primaryUsagePage == 0xFF03 && $0.maxOutputSize >= 32 && $0.maxInputSize >= 32 }) {
                queriedOfficial = true
                let result = queryYuemiFF03(target.device)
                battery = result.battery
                statusMessage = result.statusMessage
            } else {
                statusMessage = "识别到小米无线鼠标 4 Pro，但未找到 0xFF03 (32B Output/Input) 接口。"
            }
        } else if protocolSupport == .logitechHidpp {
            if let target = entries.first(where: { $0.primaryUsagePage == 0xFF00 && ($0.maxOutputSize >= 20 || $0.maxInputSize >= 20) }) {
                queriedOfficial = true
                let res = queryLogitechHidpp(target.device, isReceiver: connection == .receiver24G)
                if let b = res.battery { battery = b }
                if let hz = res.pollingHz { curPollingHz = hz }
                if let d = res.dpi { dpiX = d; dpiY = d }
                statusMessage = res.statusMessage
            }
        } else if protocolSupport == .razerHid {
            if let target = entries.first(where: { $0.maxFeatureSize >= 90 }) ?? entries.first(where: { $0.primaryUsagePage >= 0xFF00 }) {
                queriedOfficial = true
                let res = queryRazer(target.device)
                if let b = res.battery { battery = b }
                if let fw = res.firmware { fwVersion = fw }
                if let hz = res.pollingHz { curPollingHz = hz }
                if let d = res.dpi { dpiX = d.x; dpiY = d.y }
                statusMessage = res.statusMessage
            }
        } else if protocolSupport == .aulaSC580 {
            if let target = entries.first(where: { $0.primaryUsagePage == 0xFF02 && $0.maxOutputSize >= 32 && $0.maxInputSize >= 32 }) {
                queriedOfficial = true
                let res = queryAulaSC580(target.device)
                if let b = res.battery { battery = b }
                if let fw = res.firmware { fwVersion = fw }
                if let d = res.dpi { dpiX = d; dpiY = d }
                let cacheKey = BatteryHistoryStore.deviceKey(vid: key.vid, pid: key.pid)
                curPollingHz = aulaLastPollingHz[cacheKey]
                    ?? entries.compactMap { ($0.reportIntervalUs ?? 0) > 0 ? Int(round(1_000_000.0 / Double($0.reportIntervalUs!))) : nil }.max()
                statusMessage = res.statusMessage
            } else {
                statusMessage = "识别到狼蛛 AULA SC580，但未找到 0xFF02 (32B Output/Input) 接口。"
            }
        } else if protocolSupport == .asusRog {
            if let target = entries.first(where: { $0.primaryUsagePage >= 0xFF00 && ($0.maxOutputSize >= 64 || $0.maxInputSize >= 64) }) {
                queriedOfficial = true
                let parsed = HidDescriptorParser.parse(target.descriptor)
                let rid: UInt8 = parsed.contains(where: { $0.reportID == 3 }) ? 3 : 0
                let res = queryAsusRog(target.device, reportID: rid, isKeyboard: category == .keyboard)
                if let b = res.battery { battery = b }
                statusMessage = res.statusMessage
            }
        } else if protocolSupport == .corsairBragi {
            if let target = entries.first(where: { $0.primaryUsagePage == 0xFF42 && $0.primaryUsage == 0x0001 })
                ?? entries.first(where: { $0.primaryUsagePage == 0xFF42 && ($0.maxOutputSize >= 64 || $0.maxInputSize >= 64) }) {
                queriedOfficial = true
                let res = queryCorsairBragi(target.device, isReceiver: connection == .receiver24G)
                if let b = res.battery { battery = b }
                statusMessage = res.statusMessage
            }
        } else if protocolSupport == .hyperxNgenuity {
            if let target = entries.first(where: { ($0.primaryUsagePage == 0xFF00 || $0.primaryUsagePage == 0xFF90) && ($0.maxOutputSize >= 64 || $0.maxInputSize >= 64) }) {
                queriedOfficial = true
                let res = queryHyperX(target.device)
                if let b = res.battery { battery = b }
                statusMessage = res.statusMessage
            }
        } else if protocolSupport == .wlmouseFeature {
            if let target = entries.first(where: { $0.primaryUsagePage >= 0xFF00 && $0.maxFeatureSize >= 64 }) {
                queriedOfficial = true
                let res = queryWlmouseFeature(target.device)
                if let b = res.battery { battery = b }
                statusMessage = res.statusMessage
            }
        } else if protocolSupport == .compxVgn {
            if let target = entries.first(where: { $0.primaryUsagePage == 0xFF02 && ($0.maxOutputSize >= 16 || $0.maxInputSize >= 16) }) {
                queriedOfficial = true
                let res = queryCompxVgn(target.device)
                if let b = res.battery { battery = b }
                statusMessage = res.statusMessage
            }
        } else if protocolSupport == .steelseriesHid {
            if let target = entries.first(where: { $0.primaryUsagePage >= 0xFF00 && ($0.maxOutputSize >= 32 || $0.maxInputSize >= 32) }) {
                queriedOfficial = true
                let res = querySteelSeries(target.device)
                if let b = res.battery { battery = b }
                statusMessage = res.statusMessage
            }
        }

        // 4. 用户自定义授权协议插件 (~/.config/xiaomi-mouse/protocols.json)
        if battery == nil && !queriedOfficial {
            for rule in customRules where rule.isEnabled && rule.vid == key.vid && rule.pid == key.pid {
                if let hit = queryCustomRule(rule, entries: entries) {
                    battery = hit
                    queriedOfficial = true
                    statusMessage = "已通过自定义协议规则 \(rule.id) 读取。"
                    break
                }
            }
        }

        if battery == nil && !queriedOfficial {
            if hasX1Wired {
                statusMessage = "检测到 X1 USB 有线已连接（支持边充边用供电）；官方私有协议尚未公开，暂无法读取精确电量百分比或区分「正在充电 / 已充满」。"
            } else if hasX1Dongle {
                statusMessage = "检测到 X1 2.4G 接收器（含 64B 私有 Feature 与 24B Input 通道），官方私有协议尚未公开，默认纯只读模式不猜测发送写入命令。"
            } else if connection == .bluetooth {
                statusMessage = "蓝牙连接未上报系统电量属性。"
            } else {
                statusMessage = "暂无该型号已验证的只读电量协议；已完成 HID 接口与描述符检查。"
            }
        }

        // 4. 接口解析与只读 GetFeature 快照
        var interfaces: [InterfaceReport] = []
        for e in entries {
            let parsed = HidDescriptorParser.parse(e.descriptor)
            let hz: Int? = (e.reportIntervalUs ?? 0) > 0 ? Int(round(1_000_000.0 / Double(e.reportIntervalUs!))) : nil
            var snapshots: [FeatureSnapshot] = []
            // 仅对厂商自定义 UsagePage (>= 0xFF00) 执行只读 GetFeature，避免触碰键鼠标准接口触发 macOS 输入监控权限弹窗
            if !queriedOfficial && e.maxFeatureSize > 0 && e.primaryUsagePage >= 0xFF00 {
                let rids = Array(Set(parsed.filter { $0.featureBytes > 0 }.map { $0.reportID ?? 0 })).sorted()
                let candidateRids = rids.isEmpty ? [0] : rids
                snapshots = readPassiveFeatureSnapshots(e.device, maxSize: e.maxFeatureSize, reportIDs: candidateRids)
            }
            interfaces.append(InterfaceReport(
                interfaceNumber: e.interfaceNumber,
                primaryUsagePage: e.primaryUsagePage,
                primaryUsage: e.primaryUsage,
                maxInputSize: e.maxInputSize,
                maxOutputSize: e.maxOutputSize,
                maxFeatureSize: e.maxFeatureSize,
                reportIntervalUs: e.reportIntervalUs,
                pollingRateHz: hz,
                parsedReports: parsed,
                passiveFeatureSnapshots: snapshots
            ))
        }

        // 5. 实验性只读查询（仅用户显式启用）
        var probes: [ProbeAttempt] = []
        if includeExperimentalProbe && battery == nil && !queriedOfficial {
            probes = runExperimentalProbes(entries: entries)
            if let hit = probes.compactMap({ $0.parsed }).first {
                battery = hit
                statusMessage = "通过实验性只读查询帧收到疑似电量响应，请结合鼠标实际状态核对。"
            }
        }

        return DeviceReport(
            category: category,
            displayName: displayName,
            brandName: brandName,
            productString: first.product,
            manufacturer: first.manufacturer,
            vid: key.vid,
            pid: key.pid,
            bcdDevice: entries.compactMap(\.bcdDevice).first,
            serialNumber: entries.compactMap(\.serialNumber).first ?? btResolvedAddress,
            locationID: key.locationID == 0 ? nil : key.locationID,
            transport: key.transport,
            connection: connection,
            usbLinkSpeedMbps: entries.compactMap(\.usbLinkSpeedMbps).first,
            usbPowerAllocatedMa: entries.compactMap(\.usbPowerAllocatedMa).first,
            protocolSupport: protocolSupport,
            modelNote: modelNote,
            firmwareVersion: fwVersion,
            protocolSerial: protoSerial,
            currentPollingRateHz: curPollingHz,
            activeDpiX: dpiX,
            activeDpiY: dpiY,
            battery: battery,
            statusMessage: statusMessage,
            interfaces: interfaces,
            experimentalProbes: probes
        )
    }

    private static func queryCustomRule(_ rule: CustomProtocolRule, entries: [RawHidEntry]) -> BatteryReading? {
        guard let up = rule.usagePage, rule.reportLength > 0, !rule.queryBytes.isEmpty else { return nil }
        guard let entry = entries.first(where: {
            $0.primaryUsagePage == up || HidDescriptorParser.parse($0.descriptor).contains(where: { $0.usagePage == up })
        }) else { return nil }
        guard IOHIDDeviceOpen(entry.device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return nil }
        defer { IOHIDDeviceClose(entry.device, IOOptionBits(kIOHIDOptionsTypeNone)) }

        var tx = rule.queryBytes
        if tx.count < rule.reportLength {
            tx.append(contentsOf: repeatElement(0, count: rule.reportLength - tx.count))
        } else if tx.count > rule.reportLength {
            tx = Array(tx.prefix(rule.reportLength))
        }

        if rule.reportType == "feature" {
            let setRes = tx.withUnsafeBufferPointer { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
                return IOHIDDeviceSetReport(entry.device, kIOHIDReportTypeFeature, CFIndex(rule.reportID), base, tx.count)
            }
            guard setRes == kIOReturnSuccess else { return nil }
            usleep(60_000)
            var rx = [UInt8](repeating: 0, count: rule.reportLength)
            if rule.reportID > 0 { rx[0] = UInt8(rule.reportID) }
            var len = rx.count
            guard IOHIDDeviceGetReport(entry.device, kIOHIDReportTypeFeature, CFIndex(rule.reportID), &rx, &len) == kIOReturnSuccess else {
                return nil
            }
            return rule.parseReply(Array(rx.prefix(len)))
        } else if rule.reportType == "output_input" {
            final class CustomReplyBox {
                let rule: CustomProtocolRule
                var parsed: BatteryReading? = nil
                var buffer: [UInt8]
                init(rule: CustomProtocolRule) {
                    self.rule = rule
                    self.buffer = [UInt8](repeating: 0, count: max(rule.reportLength + 1, 64))
                }
            }
            let box = CustomReplyBox(rule: rule)
            guard let runLoop = CFRunLoopGetCurrent() else { return nil }
            IOHIDDeviceScheduleWithRunLoop(entry.device, runLoop, CFRunLoopMode.defaultMode.rawValue)
            let ctx = Unmanaged.passUnretained(box).toOpaque()
            box.buffer.withUnsafeMutableBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                IOHIDDeviceRegisterInputReportCallback(entry.device, base, ptr.count, { context, _, _, _, _, report, length in
                    guard let context else { return }
                    let box = Unmanaged<CustomReplyBox>.fromOpaque(context).takeUnretainedValue()
                    let slice = Array(UnsafeBufferPointer(start: report, count: length))
                    if let parsed = box.rule.parseReply(slice) {
                        box.parsed = parsed
                        CFRunLoopStop(CFRunLoopGetCurrent())
                    }
                }, ctx)
            }
            defer {
                IOHIDDeviceUnscheduleFromRunLoop(entry.device, runLoop, CFRunLoopMode.defaultMode.rawValue)
            }
            let setRes = tx.withUnsafeBufferPointer { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
                return IOHIDDeviceSetReport(entry.device, kIOHIDReportTypeOutput, CFIndex(rule.reportID), base, tx.count)
            }
            guard setRes == kIOReturnSuccess else { return nil }
            CFRunLoopRunInMode(.defaultMode, 0.45, false)
            return box.parsed
        }
        return nil
    }

    private static func readSystemHidBattery(_ dev: IOHIDDevice) -> BatteryReading? {
        if let pct = intProp(dev, "BatteryPercent"), (0...100).contains(pct) {
            let charging = (IOHIDDeviceGetProperty(dev, "BatteryCharging" as CFString) as? Bool)
            let state: ChargeState = charging == true ? .charging : (charging == false ? .discharging : .unknown)
            return BatteryReading(percent: pct, chargeState: state, source: "macOS IOHID BatteryPercent")
        }
        let service = IOHIDDeviceGetService(dev)
        if service != IO_OBJECT_NULL,
           let cf = IORegistryEntrySearchCFProperty(service, kIOServicePlane, "BatteryPercent" as CFString, kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)),
           let pct = (cf as? NSNumber)?.intValue,
           (0...100).contains(pct) {
            return BatteryReading(percent: pct, chargeState: .unknown, source: "macOS IORegistry BatteryPercent")
        }
        return nil
    }

    private static func readStandardHidBatteryElement(_ dev: IOHIDDevice) -> BatteryReading? {
        guard let cfElements = IOHIDDeviceCopyMatchingElements(dev, nil, 0) as? [IOHIDElement] else {
            return nil
        }
        let batteryEl = cfElements.first { el in
            let up = IOHIDElementGetUsagePage(el)
            let u = IOHIDElementGetUsage(el)
            return (up == 0x06 && u == 0x20) || (up == 0x84 && u == 0x66) || (up == 0x85 && u == 0x66)
        }
        guard let el = batteryEl else { return nil }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return nil }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
        var unmanagedVal = Unmanaged<IOHIDValue>.passUnretained(
            IOHIDValueCreateWithIntegerValue(kCFAllocatorDefault, el, 0, 0)
        )
        guard IOHIDDeviceGetValue(dev, el, &unmanagedVal) == kIOReturnSuccess else {
            return nil
        }
        let val = unmanagedVal.takeUnretainedValue()
        let pct = Int(IOHIDValueGetIntegerValue(val))
        guard (0...100).contains(pct) else { return nil }
        return BatteryReading(percent: pct, chargeState: .unknown, source: "标准 USB HID Battery Usage")
    }

    private static func readPassiveFeatureSnapshots(_ dev: IOHIDDevice, maxSize: Int, reportIDs: [Int]) -> [FeatureSnapshot] {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return [] }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        var snaps: [FeatureSnapshot] = []
        for rid in reportIDs {
            var buf = [UInt8](repeating: 0, count: max(maxSize, 64))
            var len = buf.count
            let kr = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, CFIndex(rid), &buf, &len)
            if kr == kIOReturnSuccess && len > 0 {
                let slice = Array(buf.prefix(len))
                snaps.append(FeatureSnapshot(
                    reportID: rid,
                    length: len,
                    allZero: slice.allSatisfy { $0 == 0 },
                    hex: HexUtil.format(slice)
                ))
            }
        }
        return snaps
    }

    private static func queryXiaomiX1(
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

    private static func queryYuemiFFEF(_ dev: IOHIDDevice, preferredDev: UInt8) -> (battery: BatteryReading?, firmware: String?, serial: String?, statusMessage: String) {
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

    private static func roundTripFFEF(_ dev: IOHIDDevice, devID: UInt8, cmd: UInt8, payload: [UInt8] = [], waitUs: UInt32 = 50_000) -> [UInt8]? {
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

    // MARK: - Verified Read/Write Mouse Settings

    public static func readSettings(vid: Int, pid: Int, locationID: Int? = nil) -> Result<MouseSettings, SettingsError> {
        hidIoLock.lock()
        defer { hidIoLock.unlock() }
        return readSettingsUnlocked(vid: vid, pid: pid, locationID: locationID)
    }

    public static func setPollingRate(
        vid: Int,
        pid: Int,
        locationID: Int? = nil,
        hz: Int,
        motionSync: Bool? = nil
    ) -> Result<MouseSettings, SettingsError> {
        hidIoLock.lock()
        defer { hidIoLock.unlock() }

        if MouseVendorCatalog.isLogitech(vid) {
            return setLogitechPollingRate(vid: vid, pid: pid, locationID: locationID, hz: hz)
        }
        if MouseVendorCatalog.isRazer(vid) {
            return setRazerPollingRate(vid: vid, pid: pid, locationID: locationID, hz: hz)
        }
        if MouseVendorCatalog.isAulaSC580(vid: vid, pid: pid) {
            return setAulaSC580PollingRate(vid: vid, pid: pid, locationID: locationID, hz: hz)
        }
        guard let model = XiaomiCatalog.lookup(vid: vid, pid: pid) else {
            return .failure(.unsupportedProtocol(String(format: "%04X:%04X", vid, pid)))
        }
        switch model.protocolSupport {
        case .xiaomiX1:
            guard let (dev, isDongle) = findX1Device(vid: vid, pid: pid, locationID: locationID) else {
                return .failure(.deviceNotFound)
            }
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
                return .failure(.openFailed)
            }
            defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

            let current = readX1SettingsOpened(dev, isDongle: isDongle)
            guard case .success(let before) = current else { return current }
            guard let tx = XiaomiX1Protocol.makeSetPollingRate(profileId: before.profileId, hz: hz, isDongle: isDongle) else {
                return .failure(.invalidParameter("回报率仅支持 125/250/500/1000/2000/4000/8000 Hz"))
            }
            guard x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catSystem, cmd: XiaomiX1Protocol.cmdSetPollingRate, isDongle: isDongle) else {
                return .failure(.writeFailed("鼠标未确认回报率写入（请确认鼠标已唤醒）"))
            }
            usleep(60_000)
            let afterRes = readX1SettingsOpened(dev, isDongle: isDongle)
            guard case .success(let after) = afterRes else { return afterRes }
            guard after.pollingRateHz == hz else {
                return .failure(.verificationFailed("目标 \(hz) Hz，但回读为 \(after.pollingRateHz.map(String.init) ?? "未知") Hz"))
            }
            return .success(after)

        case .yuemiFFEF:
            guard let (dev, preferredDev) = findFFEFDevice(vid: vid, pid: pid, locationID: locationID) else {
                return .failure(.deviceNotFound)
            }
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
                return .failure(.openFailed)
            }
            defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

            guard let (before, devID) = readFFEFSettingsOpened(dev, preferredDev: preferredDev) else {
                return .failure(.readFailed("未能读取小米电竞鼠标 2 当前设置"))
            }
            let targetMode = before.m002RateMode ?? 0
            let targetMotion = motionSync ?? before.motionSync ?? false
            guard let tx = YuemiFFEFProtocol.makeSetPollingRate(devID: devID, profileId: before.profileId, hz: hz, mode: targetMode, motionSync: targetMotion) else {
                return .failure(.invalidParameter("回报率仅支持 125/250/500/1000/2000/4000/8000 Hz"))
            }
            guard ffefWriteFrame(dev, tx: tx) else {
                return .failure(.writeFailed("0xFFEF 未确认回报率写入"))
            }
            usleep(80_000)
            guard let (after, _) = readFFEFSettingsOpened(dev, preferredDev: devID) else {
                return .failure(.readFailed("写入后回读设置失败"))
            }
            guard after.pollingRateHz == hz else {
                return .failure(.verificationFailed("目标 \(hz) Hz，但回读为 \(after.pollingRateHz.map(String.init) ?? "未知") Hz"))
            }
            return .success(after)

        default:
            return .failure(.unsupportedProtocol(model.displayName))
        }
    }

    public static func setActiveDpiStage(
        vid: Int,
        pid: Int,
        locationID: Int? = nil,
        stage: Int
    ) -> Result<MouseSettings, SettingsError> {
        hidIoLock.lock()
        defer { hidIoLock.unlock() }

        if MouseVendorCatalog.isAulaSC580(vid: vid, pid: pid) {
            return setAulaSC580ActiveDpiStage(vid: vid, pid: pid, locationID: locationID, stage: stage)
        }
        guard let model = XiaomiCatalog.lookup(vid: vid, pid: pid) else {
            return .failure(.unsupportedProtocol(String(format: "%04X:%04X", vid, pid)))
        }
        guard model.protocolSupport == .xiaomiX1 else {
            return .failure(.unsupportedProtocol("\(model.displayName) 暂不支持软件切换 DPI 档位（请按鼠标 DPI 键切换）"))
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
        let maxStage = max(before.dpiStages.map(\.stage).max() ?? 5, 1)
        guard (1...maxStage).contains(stage) else {
            return .failure(.invalidParameter("档位需在 1...\(maxStage) 之间"))
        }
        guard let tx = XiaomiX1Protocol.makeSetDpiStage(profileId: before.profileId, stage: stage, isDongle: isDongle) else {
            return .failure(.invalidParameter("档位超出 1...6 范围"))
        }
        guard x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catDPI, cmd: XiaomiX1Protocol.cmdSetDpiStage, isDongle: isDongle) else {
            return .failure(.writeFailed("鼠标未确认 DPI 档位切换"))
        }
        usleep(60_000)
        let afterRes = readX1SettingsOpened(dev, isDongle: isDongle)
        guard case .success(let after) = afterRes else { return afterRes }
        guard after.activeDpiStage == stage else {
            return .failure(.verificationFailed("目标第 \(stage) 档，回读为第 \(after.activeDpiStage.map(String.init) ?? "?") 档"))
        }
        return .success(after)
    }

    public static func setDpiStageValue(
        vid: Int,
        pid: Int,
        locationID: Int? = nil,
        stage: Int,
        dpiX: Int,
        dpiY: Int
    ) -> Result<MouseSettings, SettingsError> {
        hidIoLock.lock()
        defer { hidIoLock.unlock() }

        if MouseVendorCatalog.isLogitech(vid) {
            return setLogitechDpi(vid: vid, pid: pid, locationID: locationID, dpi: dpiX)
        }
        if MouseVendorCatalog.isRazer(vid) {
            return setRazerDpi(vid: vid, pid: pid, locationID: locationID, dpiX: dpiX, dpiY: dpiY)
        }
        if MouseVendorCatalog.isAulaSC580(vid: vid, pid: pid) {
            return setAulaSC580DpiStageValue(vid: vid, pid: pid, locationID: locationID, stage: stage, dpi: dpiX)
        }
        guard let model = XiaomiCatalog.lookup(vid: vid, pid: pid) else {
            return .failure(.unsupportedProtocol(String(format: "%04X:%04X", vid, pid)))
        }
        switch model.protocolSupport {
        case .xiaomiX1:
            guard let (dev, isDongle) = findX1Device(vid: vid, pid: pid, locationID: locationID) else {
                return .failure(.deviceNotFound)
            }
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
                return .failure(.openFailed)
            }
            defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

            let beforeRes = readX1SettingsOpened(dev, isDongle: isDongle)
            guard case .success(let before) = beforeRes else { return beforeRes }
            let maxStage = max(before.dpiStages.map(\.stage).max() ?? 5, 1)
            guard (1...maxStage).contains(stage) else {
                return .failure(.invalidParameter("档位需在 1...\(maxStage) 之间"))
            }
            guard let tx = XiaomiX1Protocol.makeSetDpiValue(profileId: before.profileId, stage: stage, dpiX: dpiX, dpiY: dpiY, isDongle: isDongle) else {
                return .failure(.invalidParameter("X1 DPI 需为 \(XiaomiX1Protocol.dpiMin)–\(XiaomiX1Protocol.dpiMax) 且为 \(XiaomiX1Protocol.dpiStep) 的倍数"))
            }
            guard x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catDPI, cmd: XiaomiX1Protocol.cmdSetDpiValue, isDongle: isDongle) else {
                return .failure(.writeFailed("鼠标未确认 DPI 写入"))
            }
            // 若修改的是当前激活档位，同步触发一次当前 DPI 生效写入
            if before.activeDpiStage == stage,
               let activeTx = XiaomiX1Protocol.makeSetActiveDpi(profileId: before.profileId, dpiX: dpiX, dpiY: dpiY, isDongle: isDongle) {
                usleep(40_000)
                _ = x1WriteFrame(dev, tx: activeTx, category: XiaomiX1Protocol.catDPI, cmd: XiaomiX1Protocol.cmdSetActiveDPI, isDongle: isDongle)
            }
            usleep(60_000)
            let afterRes = readX1SettingsOpened(dev, isDongle: isDongle)
            guard case .success(let after) = afterRes else { return afterRes }
            if let updated = after.dpiStages.first(where: { $0.stage == stage }),
               updated.dpiX == dpiX && updated.dpiY == dpiY {
                return .success(after)
            }
            return .failure(.verificationFailed("目标档位 \(stage) 为 \(dpiX)x\(dpiY)，回读不匹配"))

        case .yuemiFFEF:
            guard let (dev, preferredDev) = findFFEFDevice(vid: vid, pid: pid, locationID: locationID) else {
                return .failure(.deviceNotFound)
            }
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
                return .failure(.openFailed)
            }
            defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

            guard let (before, devID) = readFFEFSettingsOpened(dev, preferredDev: preferredDev) else {
                return .failure(.readFailed("未能读取小米电竞鼠标 2 当前 DPI"))
            }
            guard let existing = before.dpiStages.first(where: { $0.stage == stage }) else {
                return .failure(.invalidParameter("档位 \(stage) 不存在（共 \(before.dpiStages.count) 档）"))
            }
            let rgb = existing.colorRGB ?? [0xFF, 0xFF, 0xFF]
            let separateY = (dpiX != dpiY)
            guard let tx = YuemiFFEFProtocol.makeSetDpiEntry(
                devID: devID,
                profileId: before.profileId,
                stageOneBased: stage,
                dpiX: dpiX,
                dpiY: dpiY,
                colorRGB: rgb,
                enableSeparateY: separateY
            ) else {
                return .failure(.invalidParameter("电竞鼠标 2 DPI 需为 \(YuemiFFEFProtocol.dpiMin)–\(YuemiFFEFProtocol.dpiMax) 且为 50 的倍数"))
            }
            guard ffefWriteFrame(dev, tx: tx) else {
                return .failure(.writeFailed("0xFFEF 未确认 DPI 写入"))
            }
            usleep(80_000)
            guard let (after, _) = readFFEFSettingsOpened(dev, preferredDev: devID) else {
                return .failure(.readFailed("写入后回读设置失败"))
            }
            if let updated = after.dpiStages.first(where: { $0.stage == stage }),
               updated.dpiX == dpiX && updated.dpiY == dpiY {
                return .success(after)
            }
            return .failure(.verificationFailed("目标档位 \(stage) 为 \(dpiX)x\(dpiY)，回读不匹配"))

        default:
            return .failure(.unsupportedProtocol(model.displayName))
        }
    }

    public static func setSleepSettings(
        vid: Int,
        pid: Int,
        locationID: Int? = nil,
        autoSleep: Bool? = nil,
        seconds: Int? = nil
    ) -> Result<MouseSettings, SettingsError> {
        hidIoLock.lock()
        defer { hidIoLock.unlock() }

        if MouseVendorCatalog.isAulaSC580(vid: vid, pid: pid) {
            return setAulaSC580Sleep(vid: vid, pid: pid, locationID: locationID, seconds: seconds)
        }
        guard let model = XiaomiCatalog.lookup(vid: vid, pid: pid), model.protocolSupport == .xiaomiX1 else {
            return .failure(.unsupportedProtocol("仅 XiaoMi Mouse X1/X2 与 狼蛛 AULA SC580 支持已验证的休眠参数写入"))
        }
        guard autoSleep != nil || seconds != nil else {
            return .failure(.invalidParameter("至少需指定自动休眠开关或休眠时间"))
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

        if let autoSleep {
            guard let tx = XiaomiX1Protocol.makeSetAutoSleep(profileId: before.profileId, enabled: autoSleep, isDongle: isDongle) else {
                return .failure(.invalidParameter("自动休眠参数无效"))
            }
            guard x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catPower, cmd: XiaomiX1Protocol.cmdSetAutoSleep, isDongle: isDongle) else {
                return .failure(.writeFailed("鼠标未确认自动休眠开关写入"))
            }
            usleep(45_000)
        }

        if let seconds {
            guard let tx = XiaomiX1Protocol.makeSetSleepTime(profileId: before.profileId, seconds: seconds, isDongle: isDongle) else {
                return .failure(.invalidParameter("休眠时间需在 \(XiaomiX1Protocol.sleepMinSeconds)–\(XiaomiX1Protocol.sleepMaxSeconds) 秒之间"))
            }
            guard x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catPower, cmd: XiaomiX1Protocol.cmdSetSleepTime, isDongle: isDongle) else {
                return .failure(.writeFailed("鼠标未确认休眠时间写入"))
            }
            usleep(45_000)
        }

        let afterRes = readX1SettingsOpened(dev, isDongle: isDongle)
        guard case .success(let after) = afterRes else { return afterRes }
        if let autoSleep, after.autoSleepEnabled != autoSleep {
            return .failure(.verificationFailed("自动休眠开关回读不匹配"))
        }
        if let seconds, after.sleepTimeSeconds != seconds {
            return .failure(.verificationFailed("休眠时间目标 \(seconds)s，回读为 \(after.sleepTimeSeconds.map(String.init) ?? "?")s"))
        }
        return .success(after)
    }

    public static func setSensorSettings(
        vid: Int,
        pid: Int,
        locationID: Int? = nil,
        liftOffMm: Int? = nil,
        angleSnap: Bool? = nil,
        motionSync: Bool? = nil,
        rippleControl: Bool? = nil
    ) -> Result<MouseSettings, SettingsError> {
        hidIoLock.lock()
        defer { hidIoLock.unlock() }

        guard let model = XiaomiCatalog.lookup(vid: vid, pid: pid) else {
            return .failure(.unsupportedProtocol(String(format: "%04X:%04X", vid, pid)))
        }
        if model.protocolSupport == .yuemiFFEF {
            guard let motionSync, liftOffMm == nil, angleSnap == nil, rippleControl == nil else {
                return .failure(.unsupportedProtocol("小米电竞鼠标 2 仅支持修改 Motion Sync 开关"))
            }
            guard let (dev, preferredDev) = findFFEFDevice(vid: vid, pid: pid, locationID: locationID) else {
                return .failure(.deviceNotFound)
            }
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
                return .failure(.openFailed)
            }
            defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
            guard let (before, devID) = readFFEFSettingsOpened(dev, preferredDev: preferredDev),
                  let hz = before.pollingRateHz else {
                return .failure(.readFailed("未能读取当前回报率与 Motion Sync"))
            }
            guard let tx = YuemiFFEFProtocol.makeSetPollingRate(
                devID: devID,
                profileId: before.profileId,
                hz: hz,
                mode: before.m002RateMode ?? 0,
                motionSync: motionSync
            ) else {
                return .failure(.invalidParameter("Motion Sync 构造失败"))
            }
            guard ffefWriteFrame(dev, tx: tx) else {
                return .failure(.writeFailed("0xFFEF 未确认 Motion Sync 写入"))
            }
            usleep(80_000)
            guard let (after, _) = readFFEFSettingsOpened(dev, preferredDev: devID) else {
                return .failure(.readFailed("写入后回读失败"))
            }
            guard after.motionSync == motionSync else {
                return .failure(.verificationFailed("Motion Sync 回读不匹配"))
            }
            return .success(after)
        }

        guard model.protocolSupport == .xiaomiX1 else {
            return .failure(.unsupportedProtocol(model.displayName))
        }
        guard liftOffMm != nil || angleSnap != nil || motionSync != nil || rippleControl != nil else {
            return .failure(.invalidParameter("至少需指定一项传感器设置"))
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

        if let liftOffMm {
            guard let tx = XiaomiX1Protocol.makeSetSensorLift(profileId: before.profileId, liftOffMm: liftOffMm, isDongle: isDongle) else {
                return .failure(.invalidParameter("静默高度 LOD 仅支持 1 mm 或 2 mm"))
            }
            guard x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catSensor, cmd: XiaomiX1Protocol.cmdSetSensorLift, isDongle: isDongle) else {
                return .failure(.writeFailed("鼠标未确认静默高度写入"))
            }
            usleep(45_000)
        }
        if let angleSnap {
            guard let tx = XiaomiX1Protocol.makeSetSensorBool(profileId: before.profileId, cmd: XiaomiX1Protocol.cmdSetSensorAngleSnap, enabled: angleSnap, isDongle: isDongle) else {
                return .failure(.invalidParameter("直线修正参数无效"))
            }
            guard x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catSensor, cmd: XiaomiX1Protocol.cmdSetSensorAngleSnap, isDongle: isDongle) else {
                return .failure(.writeFailed("鼠标未确认直线修正写入"))
            }
            usleep(45_000)
        }
        if let motionSync {
            guard let tx = XiaomiX1Protocol.makeSetSensorBool(profileId: before.profileId, cmd: XiaomiX1Protocol.cmdSetSensorMotionSync, enabled: motionSync, isDongle: isDongle) else {
                return .failure(.invalidParameter("移动同步参数无效"))
            }
            guard x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catSensor, cmd: XiaomiX1Protocol.cmdSetSensorMotionSync, isDongle: isDongle) else {
                return .failure(.writeFailed("鼠标未确认移动同步写入"))
            }
            usleep(45_000)
        }
        if let rippleControl {
            guard let tx = XiaomiX1Protocol.makeSetSensorBool(profileId: before.profileId, cmd: XiaomiX1Protocol.cmdSetSensorRipple, enabled: rippleControl, isDongle: isDongle) else {
                return .failure(.invalidParameter("波纹控制参数无效"))
            }
            guard x1WriteFrame(dev, tx: tx, category: XiaomiX1Protocol.catSensor, cmd: XiaomiX1Protocol.cmdSetSensorRipple, isDongle: isDongle) else {
                return .failure(.writeFailed("鼠标未确认波纹控制写入"))
            }
            usleep(45_000)
        }

        let afterRes = readX1SettingsOpened(dev, isDongle: isDongle)
        guard case .success(let after) = afterRes else { return afterRes }
        if let liftOffMm, after.liftOffDistanceMm != liftOffMm {
            return .failure(.verificationFailed("静默高度目标 \(liftOffMm)mm，回读为 \(after.liftOffDistanceMm.map { "\($0)mm" } ?? "未知")"))
        }
        if let angleSnap, after.angleSnapping != angleSnap {
            return .failure(.verificationFailed("直线修正开关回读不匹配"))
        }
        if let motionSync, after.motionSync != motionSync {
            return .failure(.verificationFailed("移动同步开关回读不匹配"))
        }
        if let rippleControl, after.rippleControl != rippleControl {
            return .failure(.verificationFailed("波纹控制开关回读不匹配"))
        }
        return .success(after)
    }

    private static func readSettingsUnlocked(vid: Int, pid: Int, locationID: Int?) -> Result<MouseSettings, SettingsError> {
        if MouseVendorCatalog.isLogitech(vid) {
            return readLogitechSettings(vid: vid, pid: pid, locationID: locationID)
        }
        if MouseVendorCatalog.isRazer(vid) {
            return readRazerSettings(vid: vid, pid: pid, locationID: locationID)
        }
        if MouseVendorCatalog.isAulaSC580(vid: vid, pid: pid) {
            return readAulaSC580Settings(vid: vid, pid: pid, locationID: locationID)
        }
        guard let model = XiaomiCatalog.lookup(vid: vid, pid: pid) else {
            return .failure(.unsupportedProtocol(String(format: "%04X:%04X", vid, pid)))
        }
        switch model.protocolSupport {
        case .xiaomiX1:
            guard let (dev, isDongle) = findX1Device(vid: vid, pid: pid, locationID: locationID) else {
                return .failure(.deviceNotFound)
            }
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
                return .failure(.openFailed)
            }
            defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
            return readX1SettingsOpened(dev, isDongle: isDongle)

        case .yuemiFFEF:
            guard let (dev, preferredDev) = findFFEFDevice(vid: vid, pid: pid, locationID: locationID) else {
                return .failure(.deviceNotFound)
            }
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
                return .failure(.openFailed)
            }
            defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
            if let (settings, _) = readFFEFSettingsOpened(dev, preferredDev: preferredDev) {
                return .success(settings)
            }
            return .failure(.readFailed("未能从 0xFFEF 接口读出参数（请确认鼠标已唤醒）"))

        default:
            return .failure(.unsupportedProtocol(model.displayName))
        }
    }

    private static func findX1Device(vid: Int, pid: Int, locationID: Int?) -> (IOHIDDevice, Bool)? {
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

    private static func findFFEFDevice(vid: Int, pid: Int, locationID: Int?) -> (IOHIDDevice, UInt8)? {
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

    private static func x1RoundTrip(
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

    private static func x1WriteFrame(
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

    private static func readX1SettingsOpened(_ dev: IOHIDDevice, isDongle: Bool) -> Result<MouseSettings, SettingsError> {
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

    private static func ffefWriteFrame(_ dev: IOHIDDevice, tx: [UInt8]) -> Bool {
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

    private static func readFFEFSettingsOpened(_ dev: IOHIDDevice, preferredDev: UInt8) -> (MouseSettings, UInt8)? {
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

    // MARK: - Logitech HID++ 2.0 (Public Official Spec)

    private static func findLogitechHidppDevice(vid: Int, pid: Int, locationID: Int?) -> (IOHIDDevice, Bool)? {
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

    private static func logitechRoundTrip(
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

    private static func discoverLogitechDevIndex(_ dev: IOHIDDevice, isReceiver: Bool) -> UInt8? {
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

    private static func resolveLogitechFeature(_ dev: IOHIDDevice, devIndex: UInt8, featureID: UInt16) -> UInt8? {
        let tx = LogitechHidppProtocol.makeGetFeatureIndex(devIndex: devIndex, featureID: featureID)
        guard let rx = logitechRoundTrip(dev, tx: tx, devIndex: devIndex, featureIndex: 0x00, functionID: 0x00) else {
            return nil
        }
        return LogitechHidppProtocol.parseFeatureIndex(rx, devIndex: devIndex)
    }

    private static func queryLogitechHidpp(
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

    private static func readLogitechSettings(vid: Int, pid: Int, locationID: Int?) -> Result<MouseSettings, SettingsError> {
        guard let (dev, isReceiver) = findLogitechHidppDevice(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
        return readLogitechSettingsOpened(dev, isReceiver: isReceiver)
    }

    private static func readLogitechSettingsOpened(_ dev: IOHIDDevice, isReceiver: Bool) -> Result<MouseSettings, SettingsError> {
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

    private static func setLogitechPollingRate(vid: Int, pid: Int, locationID: Int?, hz: Int) -> Result<MouseSettings, SettingsError> {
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

    private static func setLogitechDpi(vid: Int, pid: Int, locationID: Int?, dpi: Int) -> Result<MouseSettings, SettingsError> {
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

    // MARK: - Razer OpenRazer (90B Feature Report), CompX/VGN, SteelSeries

    private static func findRazerDevice(vid: Int, pid: Int, locationID: Int?) -> IOHIDDevice? {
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

    private static func razerRoundTrip(_ dev: IOHIDDevice, tx: [UInt8]) -> [UInt8]? {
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

    private static func queryRazer(_ dev: IOHIDDevice) -> (battery: BatteryReading?, firmware: String?, pollingHz: Int?, dpi: (x: Int, y: Int)?, statusMessage: String) {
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

    private static func readRazerSettings(vid: Int, pid: Int, locationID: Int?) -> Result<MouseSettings, SettingsError> {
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

    private static func setRazerPollingRate(vid: Int, pid: Int, locationID: Int?, hz: Int) -> Result<MouseSettings, SettingsError> {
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

    private static func setRazerDpi(vid: Int, pid: Int, locationID: Int?, dpiX: Int, dpiY: Int) -> Result<MouseSettings, SettingsError> {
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

    private static func queryCompxVgn(_ dev: IOHIDDevice) -> (battery: BatteryReading?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, "无法打开 CompX / VGN 0xFF02 接口。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        final class ReplyBox {
            var reading: BatteryReading? = nil
            var buffer = [UInt8](repeating: 0, count: 64)
        }
        guard let runLoop = CFRunLoopGetCurrent() else { return (nil, "RunLoop 不可用") }
        let box = ReplyBox()
        IOHIDDeviceScheduleWithRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
        let ctx = Unmanaged.passUnretained(box).toOpaque()
        box.buffer.withUnsafeMutableBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            IOHIDDeviceRegisterInputReportCallback(dev, base, ptr.count, { context, _, _, _, _, report, length in
                guard let context else { return }
                let box = Unmanaged<ReplyBox>.fromOpaque(context).takeUnretainedValue()
                let slice = Array(UnsafeBufferPointer(start: report, count: length))
                if let parsed = CompxVgnProtocol.parseBatteryReply(slice) {
                    box.reading = parsed
                    CFRunLoopStop(CFRunLoopGetCurrent())
                }
            }, ctx)
        }
        defer { IOHIDDeviceUnscheduleFromRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue) }

        let tx = CompxVgnProtocol.makeBatteryQuery()
        let sr = tx.withUnsafeBufferPointer { ptr -> IOReturn in
            guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(CompxVgnProtocol.reportID), base, tx.count)
        }
        guard sr == kIOReturnSuccess else { return (nil, "CompX / VGN 电量查询发送失败。") }
        CFRunLoopRunInMode(.defaultMode, 0.35, false)
        if let r = box.reading { return (r, "已通过 CompX / VGN 协议读取。") }
        return (nil, "CompX / VGN 接收器在线，但鼠标未回复电量（可能休眠）。")
    }

    private static func querySteelSeries(_ dev: IOHIDDevice) -> (battery: BatteryReading?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, "无法打开赛睿 HID 接口。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        for cmd: UInt8 in [0xD2, 0x92] {
            final class ReplyBox {
                let cmd: UInt8
                var reading: BatteryReading? = nil
                var buffer = [UInt8](repeating: 0, count: 64)
                init(cmd: UInt8) { self.cmd = cmd }
            }
            guard let runLoop = CFRunLoopGetCurrent() else { return (nil, "RunLoop 不可用") }
            let box = ReplyBox(cmd: cmd)
            IOHIDDeviceScheduleWithRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
            let ctx = Unmanaged.passUnretained(box).toOpaque()
            box.buffer.withUnsafeMutableBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                IOHIDDeviceRegisterInputReportCallback(dev, base, ptr.count, { context, _, _, _, _, report, length in
                    guard let context else { return }
                    let box = Unmanaged<ReplyBox>.fromOpaque(context).takeUnretainedValue()
                    let slice = Array(UnsafeBufferPointer(start: report, count: length))
                    if let parsed = SteelSeriesProtocol.parseBatteryReply(slice, expectedCmd: box.cmd) {
                        box.reading = parsed
                        CFRunLoopStop(CFRunLoopGetCurrent())
                    }
                }, ctx)
            }
            let tx = SteelSeriesProtocol.makeBatteryQuery(cmd: cmd)
            let sr = tx.withUnsafeBufferPointer { ptr -> IOReturn in
                guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
                return IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0, base, tx.count)
            }
            if sr == kIOReturnSuccess {
                CFRunLoopRunInMode(.defaultMode, 0.25, false)
            }
            IOHIDDeviceUnscheduleFromRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
            if let r = box.reading {
                return (r, "已通过赛睿无线协议读取。")
            }
        }
        return (nil, "赛睿接收器在线，未收到电池回复（可能为有线款或已休眠）。")
    }

    // MARK: - macOS Bluetooth BLE Battery Lookup (SPBluetoothDataType cached)

    private static func normalizeBluetoothAddress(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: "-", with: ":")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func lookupMacOSBluetoothBattery(address: String?, product: String, vid: Int, pid: Int) -> MacOSBluetoothBatteryInfo? {
        let now = Date().timeIntervalSince1970
        if now - btCacheTimestamp > 8.0 || btCacheItems.isEmpty {
            btCacheItems = fetchMacOSBluetoothSnapshot()
            btCacheTimestamp = now
        }
        let normAddr = address.map(normalizeBluetoothAddress)
        let normProd = product.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if let normAddr, !normAddr.isEmpty,
           let match = btCacheItems.first(where: { $0.addressNormalized == normAddr }) {
            return match
        }
        if !normProd.isEmpty,
           let match = btCacheItems.first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normProd }) {
            return match
        }
        if vid != 0 && pid != 0,
           let match = btCacheItems.first(where: { $0.vid == vid && $0.pid == pid }) {
            return match
        }
        return nil
    }

    private static func parseOptionalHex(_ raw: Any?) -> Int? {
        guard let str = raw as? String else { return (raw as? NSNumber)?.intValue }
        let cleaned = str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "0x", with: "")
        return Int(cleaned, radix: 16)
    }

    private static func fetchMacOSBluetoothSnapshot() -> [MacOSBluetoothBatteryInfo] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        proc.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let btArr = root["SPBluetoothDataType"] as? [[String: Any]],
              let first = btArr.first,
              let connected = first["device_connected"] as? [[String: Any]] else {
            return []
        }

        var items: [MacOSBluetoothBatteryInfo] = []
        for entry in connected {
            for (name, rawVal) in entry {
                guard let info = rawVal as? [String: Any] else { continue }
                let addr = (info["device_address"] as? String).map(normalizeBluetoothAddress) ?? ""
                let fw = info["device_firmwareVersion"] as? String
                let vid = parseOptionalHex(info["device_vendorID"])
                let pid = parseOptionalHex(info["device_productID"])
                var pct: Int? = nil
                if let battStr = info["device_batteryLevelMain"] as? String {
                    let digits = battStr.filter(\.isNumber)
                    if let v = Int(digits), (0...100).contains(v) {
                        pct = v
                    }
                } else if let battNum = info["device_batteryLevelMain"] as? Int, (0...100).contains(battNum) {
                    pct = battNum
                }
                items.append(MacOSBluetoothBatteryInfo(
                    name: name,
                    addressNormalized: addr,
                    vid: vid,
                    pid: pid,
                    batteryPercent: pct,
                    firmwareVersion: fw
                ))
            }
        }
        return items
    }

    // MARK: - AULA SC580 (088D:062E Wired & 089D:062F 2.4G, 0xFF02 32B Output/Input)

    private static func findAulaSC580Device(vid: Int, pid: Int, locationID: Int?) -> IOHIDDevice? {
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

    private static func aulaSC580RoundTrip(_ dev: IOHIDDevice, tx: [UInt8], expectedCmd: UInt8, attempts: Int = 3) -> [UInt8]? {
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

    private static func queryAulaSC580(_ dev: IOHIDDevice) -> (battery: BatteryReading?, firmware: String?, dpi: Int?, statusMessage: String) {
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

    private static func readAulaSC580Settings(vid: Int, pid: Int, locationID: Int?) -> Result<MouseSettings, SettingsError> {
        guard let dev = findAulaSC580Device(vid: vid, pid: pid, locationID: locationID) else {
            return .failure(.deviceNotFound)
        }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return .failure(.openFailed)
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
        return readAulaSC580SettingsOpened(dev, vid: vid, pid: pid)
    }

    private static func readAulaSC580SettingsOpened(_ dev: IOHIDDevice, vid: Int, pid: Int) -> Result<MouseSettings, SettingsError> {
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

    private static func setAulaSC580PollingRate(vid: Int, pid: Int, locationID: Int?, hz: Int) -> Result<MouseSettings, SettingsError> {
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

    private static func setAulaSC580ActiveDpiStage(vid: Int, pid: Int, locationID: Int?, stage: Int) -> Result<MouseSettings, SettingsError> {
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

    private static func setAulaSC580DpiStageValue(vid: Int, pid: Int, locationID: Int?, stage: Int, dpi: Int) -> Result<MouseSettings, SettingsError> {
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

    private static func setAulaSC580Sleep(vid: Int, pid: Int, locationID: Int?, seconds: Int?) -> Result<MouseSettings, SettingsError> {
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

    // MARK: - ASUS ROG (0x0B05), Corsair Bragi (0x1B1C), HyperX (0x03F0/0x0951), WLmouse/G-Wolves (64B Feature)

    private static func outputInputRoundTrip(
        _ dev: IOHIDDevice,
        tx: [UInt8],
        reportID: CFIndex,
        timeoutSec: TimeInterval = 0.30,
        matcher: @escaping ([UInt8]) -> Bool
    ) -> [UInt8]? {
        guard let runLoop = CFRunLoopGetCurrent() else { return nil }
        final class ReplyBox {
            let matcher: ([UInt8]) -> Bool
            var matched: [UInt8]? = nil
            var buffer = [UInt8](repeating: 0, count: 128)
            init(matcher: @escaping ([UInt8]) -> Bool) { self.matcher = matcher }
        }
        let box = ReplyBox(matcher: matcher)
        IOHIDDeviceScheduleWithRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue)
        let ctx = Unmanaged.passUnretained(box).toOpaque()
        box.buffer.withUnsafeMutableBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            IOHIDDeviceRegisterInputReportCallback(dev, base, ptr.count, { context, _, _, _, _, report, length in
                guard let context else { return }
                let box = Unmanaged<ReplyBox>.fromOpaque(context).takeUnretainedValue()
                let slice = Array(UnsafeBufferPointer(start: report, count: length))
                if box.matcher(slice) {
                    box.matched = slice
                    CFRunLoopStop(CFRunLoopGetCurrent())
                }
            }, ctx)
        }
        defer { IOHIDDeviceUnscheduleFromRunLoop(dev, runLoop, CFRunLoopMode.defaultMode.rawValue) }

        let sr = tx.withUnsafeBufferPointer { ptr -> IOReturn in
            guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, reportID, base, tx.count)
        }
        guard sr == kIOReturnSuccess else { return nil }
        CFRunLoopRunInMode(.defaultMode, timeoutSec, false)
        return box.matched
    }

    private static func queryAsusRog(_ dev: IOHIDDevice, reportID: UInt8, isKeyboard: Bool = false) -> (battery: BatteryReading?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, "无法打开华硕 ROG HID 接口。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        if isKeyboard {
            let kbTx = AsusRogProtocol.makeKeyboardBatteryQuery(reportID: reportID)
            if let rx = outputInputRoundTrip(dev, tx: kbTx, reportID: CFIndex(reportID), timeoutSec: 0.30, matcher: { slice in
                AsusRogProtocol.isWakeRefusal(slice) || AsusRogProtocol.parseKeyboardBatteryReply(slice) != nil
            }), let reading = AsusRogProtocol.parseKeyboardBatteryReply(rx) {
                return (reading, "已通过华硕 ROG 键盘协议读取。")
            }
        }

        let tx = AsusRogProtocol.makeBatteryQuery(reportID: reportID)
        for attempt in 0..<2 {
            if let rx = outputInputRoundTrip(dev, tx: tx, reportID: CFIndex(reportID), timeoutSec: 0.30, matcher: { slice in
                AsusRogProtocol.isWakeRefusal(slice) || AsusRogProtocol.parseBatteryReply(slice) != nil
            }) {
                if AsusRogProtocol.isWakeRefusal(rx) && attempt == 0 {
                    usleep(45_000) // wake-resend once per ASUS ROG sleep behavior
                    continue
                }
                if let reading = AsusRogProtocol.parseBatteryReply(rx) {
                    return (reading, "已通过华硕 ROG 协议读取。")
                }
            }
            break
        }
        return (nil, "华硕 ROG 接收器在线，未收到电池响应（外设可能已休眠）。")
    }

    private static func queryCorsairBragi(_ dev: IOHIDDevice, isReceiver: Bool) -> (battery: BatteryReading?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, "无法打开海盗船 Bragi 0xFF42 接口。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let target = isReceiver ? CorsairBragiProtocol.targetReceiverSlot1 : CorsairBragiProtocol.targetDirect
        let levelTx = CorsairBragiProtocol.makeGetProperty(target: target, property: CorsairBragiProtocol.propBatteryLevel)

        // Read twice to protect against shared iCUE traffic on Bragi channel
        var readings: [Int] = []
        for _ in 0..<3 {
            if let rx = outputInputRoundTrip(dev, tx: levelTx, reportID: 0, timeoutSec: 0.30, matcher: {
                CorsairBragiProtocol.parseBatteryTenths($0) != nil
            }), let tenths = CorsairBragiProtocol.parseBatteryTenths(rx) {
                readings.append(tenths)
                if readings.count >= 2 && abs(readings[readings.count - 1] - readings[readings.count - 2]) <= 10 {
                    break
                }
            }
            usleep(25_000)
        }
        guard readings.count >= 2,
              abs(readings[readings.count - 1] - readings[readings.count - 2]) <= 10 else {
            return (nil, "海盗船接收器在线，未获得稳定电池读数（鼠标可能休眠）。")
        }
        let tenths = readings.last!
        let pct = min(100, max(0, Int(round(Double(tenths) / 10.0))))

        var state: ChargeState = pct <= 15 ? .lowDischarging : .discharging
        let chgTx = CorsairBragiProtocol.makeGetProperty(target: target, property: CorsairBragiProtocol.propBatteryStatus)
        if let chgRx = outputInputRoundTrip(dev, tx: chgTx, reportID: 0, timeoutSec: 0.25, matcher: {
            CorsairBragiProtocol.parseChargeStatus($0) != nil
        }), let parsedState = CorsairBragiProtocol.parseChargeStatus(chgRx) {
            state = parsedState
        }
        let reading = BatteryReading(
            percent: pct,
            chargeState: state,
            source: "Corsair Bragi / Slipstream (0xFF42 0x0F/0x10)"
        )
        return (reading, "已通过海盗船 Bragi 协议读取。")
    }

    private static func queryHyperX(_ dev: IOHIDDevice) -> (battery: BatteryReading?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, "无法打开 HyperX HID 接口。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let modernTx = HyperXNgenuityProtocol.makeBatteryQuery()
        if let rx = outputInputRoundTrip(dev, tx: modernTx, reportID: 0x50, timeoutSec: 0.30, matcher: {
            HyperXNgenuityProtocol.parseNgenuityBatteryReply($0) != nil
        }), let reading = HyperXNgenuityProtocol.parseNgenuityBatteryReply(rx) {
            return (reading, "已通过 HyperX NGENUITY 协议读取。")
        }
        usleep(20_000)
        let legacyTx = HyperXNgenuityProtocol.makeLegacyHasteQuery()
        if let rx = outputInputRoundTrip(dev, tx: legacyTx, reportID: 0, timeoutSec: 0.25, matcher: {
            HyperXNgenuityProtocol.parseLegacyHasteReply($0) != nil
        }), let reading = HyperXNgenuityProtocol.parseLegacyHasteReply(rx) {
            return (reading, "已通过 HyperX Pulsefire 协议读取。")
        }
        return (nil, "HyperX 接收器在线，未收到电量响应（鼠标可能休眠）。")
    }

    private static func queryWlmouseFeature(_ dev: IOHIDDevice) -> (battery: BatteryReading?, statusMessage: String) {
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return (nil, "无法打开 WLmouse / G-Wolves 64B Feature 接口。")
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let tx = WlmouseFeatureProtocol.makeBatteryQuery()
        let sr = tx.withUnsafeBufferPointer { ptr -> IOReturn in
            guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, base, tx.count)
        }
        guard sr == kIOReturnSuccess else { return (nil, "发送 0x83 电池查询失败。") }
        usleep(50_000)
        var rx = [UInt8](repeating: 0, count: WlmouseFeatureProtocol.reportLength)
        var len = rx.count
        guard IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 0, &rx, &len) == kIOReturnSuccess, len >= 8 else {
            return (nil, "未能读取 64B Feature 响应。")
        }
        if let reading = WlmouseFeatureProtocol.parseBatteryReply(Array(rx.prefix(len))) {
            return (reading, "已通过 WLmouse / G-Wolves 协议读取。")
        }
        return (nil, "接收器在线，未收到有效电量字节（鼠标可能休眠）。")
    }

    private static func queryYuemiFF03(_ dev: IOHIDDevice) -> (battery: BatteryReading?, statusMessage: String) {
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

    private static func runExperimentalProbes(entries: [RawHidEntry]) -> [ProbeAttempt] {
        var attempts: [ProbeAttempt] = []
        for e in entries where e.primaryUsagePage >= 0xFF00 || HidDescriptorParser.parse(e.descriptor).contains(where: { $0.usagePage >= 0xFF00 && $0.featureBytes > 0 }) {
            let parsed = HidDescriptorParser.parse(e.descriptor)
            let vendorFeat = parsed.filter { $0.usagePage >= 0xFF00 && $0.featureBytes > 0 }
            guard !vendorFeat.isEmpty else { continue }
            guard IOHIDDeviceOpen(e.device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { continue }
            let ifLabel = e.interfaceNumber.map { "if\($0)" } ?? "if?"

            for vf in vendorFeat {
                let rid = vf.reportID ?? 0
                let reportLen = max(vf.featureBytes, 64)
                var candidates: [(name: String, tx: [UInt8])] = []
                if rid > 0 {
                    candidates.append(("Yuemi 0x16 (dev=1, RID=\(rid))", YuemiFFEFProtocol.makeQuery(devID: 1, cmd: 0x16, reportID: UInt8(rid))))
                    candidates.append(("Yuemi 0x16 (dev=0, RID=\(rid))", YuemiFFEFProtocol.makeQuery(devID: 0, cmd: 0x16, reportID: UInt8(rid))))
                } else {
                    candidates.append(("Yuemi 无RID 0x16 (dev=1)", YuemiFFEFProtocol.makeUnnumberedQuery(devID: 1, cmd: 0x16)))
                    candidates.append(("Yuemi 无RID 0x16 (dev=0)", YuemiFFEFProtocol.makeUnnumberedQuery(devID: 0, cmd: 0x16)))
                    candidates.append(("NearLink BS25 A0 02", NearLinkBS25Probe.makeQuery()))
                }

                for cand in candidates {
                    var tx = cand.tx
                    if tx.count > reportLen {
                        tx = Array(tx.prefix(reportLen))
                    } else if tx.count < reportLen {
                        tx.append(contentsOf: repeatElement(0, count: reportLen - tx.count))
                    }
                    let txHex = HexUtil.format(Array(tx.prefix(16))) + (tx.count > 16 ? " ..." : "")
                    let setRes = tx.withUnsafeBufferPointer { ptr -> IOReturn in
                        guard let base = ptr.baseAddress else { return kIOReturnBadArgument }
                        return IOHIDDeviceSetReport(e.device, kIOHIDReportTypeFeature, CFIndex(rid), base, tx.count)
                    }
                    if setRes != kIOReturnSuccess {
                        attempts.append(ProbeAttempt(
                            interfaceLabel: ifLabel,
                            transport: "Feature RID=\(rid)",
                            txName: cand.name,
                            txHex: txHex,
                            resultStatus: String(format: "SetReport 失败 (0x%08X)", setRes),
                            rxHex: nil,
                            parsed: nil
                        ))
                        continue
                    }
                    usleep(60_000)
                    var rx = [UInt8](repeating: 0, count: reportLen)
                    if rid > 0 { rx[0] = UInt8(rid) }
                    var len = rx.count
                    let getRes = IOHIDDeviceGetReport(e.device, kIOHIDReportTypeFeature, CFIndex(rid), &rx, &len)
                    if getRes != kIOReturnSuccess {
                        attempts.append(ProbeAttempt(
                            interfaceLabel: ifLabel,
                            transport: "Feature RID=\(rid)",
                            txName: cand.name,
                            txHex: txHex,
                            resultStatus: String(format: "GetReport 失败 (0x%08X)", getRes),
                            rxHex: nil,
                            parsed: nil
                        ))
                        continue
                    }
                    let slice = Array(rx.prefix(len))
                    let allZero = slice.allSatisfy { $0 == 0 }
                    var parsedBatt: BatteryReading? = nil
                    if rid > 0, case .ok(let b) = YuemiFFEFProtocol.parseBatteryReply(slice, expectedReportID: UInt8(rid)) {
                        parsedBatt = b
                    } else if rid == 0 {
                        parsedBatt = NearLinkBS25Probe.parseBatteryReply(slice) ?? YuemiFF03Protocol.parseBatteryReply(slice)
                    }
                    attempts.append(ProbeAttempt(
                        interfaceLabel: ifLabel,
                        transport: "Feature RID=\(rid)",
                        txName: cand.name,
                        txHex: txHex,
                        resultStatus: allZero ? "已应答，但返回全 00" : "收到非零响应！",
                        rxHex: HexUtil.format(slice),
                        parsed: parsedBatt
                    ))
                }
            }
            IOHIDDeviceClose(e.device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        return attempts
    }

    private static func intProp(_ dev: IOHIDDevice, _ key: String) -> Int? {
        (IOHIDDeviceGetProperty(dev, key as CFString) as? NSNumber)?.intValue
    }

    private static func strProp(_ dev: IOHIDDevice, _ key: String) -> String? {
        IOHIDDeviceGetProperty(dev, key as CFString) as? String
    }

    private static func registryInt(_ entry: io_registry_entry_t, _ key: String) -> Int? {
        guard let cf = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        return (cf as? NSNumber)?.intValue
    }

    private static func registryString(_ entry: io_registry_entry_t, _ key: String) -> String? {
        guard let cf = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        return cf as? String
    }
}
