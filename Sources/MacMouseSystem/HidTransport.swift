import Foundation
import IOKit
import IOKit.hid
import MacMouseCore

public struct HidInterfaceInfo: Equatable {
    public let interfaceNumber: Int?
    public let primaryUsagePage: Int
    public let primaryUsage: Int
    public let maxInputSize: Int
    public let maxOutputSize: Int
    public let maxFeatureSize: Int
    public let reportIDs: [Int]

    public init(
        interfaceNumber: Int? = nil,
        primaryUsagePage: Int,
        primaryUsage: Int,
        maxInputSize: Int = 0,
        maxOutputSize: Int = 0,
        maxFeatureSize: Int = 0,
        reportIDs: [Int] = []
    ) {
        self.interfaceNumber = interfaceNumber
        self.primaryUsagePage = primaryUsagePage
        self.primaryUsage = primaryUsage
        self.maxInputSize = maxInputSize
        self.maxOutputSize = maxOutputSize
        self.maxFeatureSize = maxFeatureSize
        self.reportIDs = reportIDs
    }
}

/// Hardware-independent HID transport abstraction.
/// Production code uses `IOKitHidTransport`; System-layer integration tests use `MockHidTransport`.
public protocol HidDeviceTransport: AnyObject {
    var vid: Int { get }
    var pid: Int { get }
    var manufacturer: String { get }
    var product: String { get }
    var transportName: String { get }
    var interfaceInfo: HidInterfaceInfo { get }

    func open() -> Bool
    func close()
    func setFeatureReport(reportID: Int, data: [UInt8]) -> Bool
    func getFeatureReport(reportID: Int, length: Int) -> [UInt8]?
    func sendOutputAndReceiveInput(
        reportID: Int,
        data: [UInt8],
        inputLength: Int,
        timeoutMs: Int,
        matcher: @escaping ([UInt8]) -> Bool
    ) -> [UInt8]?
}

/// Live macOS IOKit `IOHIDDevice` transport wrapper.
public final class IOKitHidTransport: HidDeviceTransport {
    public let device: IOHIDDevice
    public let vid: Int
    public let pid: Int
    public let manufacturer: String
    public let product: String
    public let transportName: String
    public let interfaceInfo: HidInterfaceInfo

    public init(
        device: IOHIDDevice,
        vid: Int,
        pid: Int,
        manufacturer: String,
        product: String,
        transportName: String,
        interfaceInfo: HidInterfaceInfo
    ) {
        self.device = device
        self.vid = vid
        self.pid = pid
        self.manufacturer = manufacturer
        self.product = product
        self.transportName = transportName
        self.interfaceInfo = interfaceInfo
    }

    public func open() -> Bool {
        IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess
    }

    public func close() {
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    public func setFeatureReport(reportID: Int, data: [UInt8]) -> Bool {
        var tx = data
        return IOHIDDeviceSetReport(
            device,
            kIOHIDReportTypeFeature,
            CFIndex(reportID),
            &tx,
            tx.count
        ) == kIOReturnSuccess
    }

    public func getFeatureReport(reportID: Int, length: Int) -> [UInt8]? {
        var rx = [UInt8](repeating: 0, count: max(length, 1))
        var rxLen = rx.count
        let res = IOHIDDeviceGetReport(
            device,
            kIOHIDReportTypeFeature,
            CFIndex(reportID),
            &rx,
            &rxLen
        )
        guard res == kIOReturnSuccess, rxLen > 0 else { return nil }
        return Array(rx.prefix(rxLen))
    }

    public func sendOutputAndReceiveInput(
        reportID: Int,
        data: [UInt8],
        inputLength: Int,
        timeoutMs: Int,
        matcher: @escaping ([UInt8]) -> Bool
    ) -> [UInt8]? {
        final class WaitBox {
            var matched: [UInt8]?
            var anyNonZero: [UInt8]?
            var done = false
            let matcher: ([UInt8]) -> Bool
            init(matcher: @escaping ([UInt8]) -> Bool) { self.matcher = matcher }
        }

        guard let runLoop = CFRunLoopGetCurrent() else { return nil }
        let box = WaitBox(matcher: matcher)
        let bufLen = max(inputLength, data.count, 16)
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufLen)
        buffer.initialize(repeating: 0, count: bufLen)
        defer { buffer.deallocate() }

        let mode = CFRunLoopMode("MacMouseHidTransportMode" as CFString)
        IOHIDDeviceScheduleWithRunLoop(device, runLoop, mode.rawValue)
        defer {
            IOHIDDeviceRegisterInputReportCallback(device, buffer, bufLen, nil, nil)
            IOHIDDeviceUnscheduleFromRunLoop(device, runLoop, mode.rawValue)
        }

        let ctx = Unmanaged.passUnretained(box).toOpaque()
        let cb: IOHIDReportCallback = { context, _, _, _, _, report, reportLength in
            guard let context, reportLength > 0 else { return }
            let box = Unmanaged<WaitBox>.fromOpaque(context).takeUnretainedValue()
            let bytes = Array(UnsafeBufferPointer(start: report, count: reportLength))
            if box.matcher(bytes) {
                box.matched = bytes
                box.done = true
                CFRunLoopStop(CFRunLoopGetCurrent())
            } else if box.anyNonZero == nil && bytes.contains(where: { $0 != 0 }) {
                box.anyNonZero = bytes
            }
        }

        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufLen, cb, ctx)

        var tx = data
        let setRes = IOHIDDeviceSetReport(
            device,
            kIOHIDReportTypeOutput,
            CFIndex(reportID),
            &tx,
            tx.count
        )
        guard setRes == kIOReturnSuccess else { return nil }

        let deadline = Date().addingTimeInterval(Double(max(timeoutMs, 20)) / 1000.0)
        while !box.done && Date() < deadline {
            let rem = max(0.01, deadline.timeIntervalSinceNow)
            CFRunLoopRunInMode(mode, min(rem, 0.05), true)
        }
        return box.matched ?? box.anyNonZero
    }
}

/// Deterministic in-memory HID mock transport for System-layer driver integration tests.
public final class MockHidTransport: HidDeviceTransport {
    public let vid: Int
    public let pid: Int
    public let manufacturer: String
    public let product: String
    public let transportName: String
    public let interfaceInfo: HidInterfaceInfo

    public var openSucceeds: Bool = true
    public private(set) var isOpen: Bool = false
    public private(set) var sentFeatureReports: [(reportID: Int, data: [UInt8])] = []
    public private(set) var sentOutputReports: [(reportID: Int, data: [UInt8])] = []

    public var featureResponder: ((_ reportID: Int, _ lastTx: [UInt8]?) -> [UInt8]?)?
    public var outputResponder: ((_ reportID: Int, _ tx: [UInt8], _ callIndex: Int) -> [UInt8]?)?

    public init(
        vid: Int,
        pid: Int,
        manufacturer: String = "MockVendor",
        product: String = "MockDevice",
        transportName: String = "USB",
        interfaceInfo: HidInterfaceInfo
    ) {
        self.vid = vid
        self.pid = pid
        self.manufacturer = manufacturer
        self.product = product
        self.transportName = transportName
        self.interfaceInfo = interfaceInfo
    }

    public func open() -> Bool {
        guard openSucceeds else { return false }
        isOpen = true
        return true
    }

    public func close() {
        isOpen = false
    }

    public func setFeatureReport(reportID: Int, data: [UInt8]) -> Bool {
        guard isOpen else { return false }
        sentFeatureReports.append((reportID, data))
        return true
    }

    public func getFeatureReport(reportID: Int, length: Int) -> [UInt8]? {
        guard isOpen else { return nil }
        return featureResponder?(reportID, sentFeatureReports.last?.data)
    }

    public func sendOutputAndReceiveInput(
        reportID: Int,
        data: [UInt8],
        inputLength: Int,
        timeoutMs: Int,
        matcher: @escaping ([UInt8]) -> Bool
    ) -> [UInt8]? {
        guard isOpen else { return nil }
        let idx = sentOutputReports.count
        sentOutputReports.append((reportID, data))
        guard let rx = outputResponder?(reportID, data, idx) else { return nil }
        return matcher(rx) ? rx : rx
    }
}
