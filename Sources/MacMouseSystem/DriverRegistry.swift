import Foundation
import MacMouseCore

public struct DriverQueryContext {
    public let vid: Int
    public let pid: Int
    public let category: DeviceCategory
    public let connection: DeviceConnectionKind
    public let manufacturer: String
    public let product: String
    public let transports: [HidDeviceTransport]
    public let customRules: [CustomProtocolRule]

    public init(
        vid: Int,
        pid: Int,
        category: DeviceCategory,
        connection: DeviceConnectionKind,
        manufacturer: String,
        product: String,
        transports: [HidDeviceTransport],
        customRules: [CustomProtocolRule] = []
    ) {
        self.vid = vid
        self.pid = pid
        self.category = category
        self.connection = connection
        self.manufacturer = manufacturer
        self.product = product
        self.transports = transports
        self.customRules = customRules
    }
}

public struct DriverQueryResult {
    public var battery: BatteryReading?
    public var firmware: String?
    public var serial: String?
    public var pollingHz: Int?
    public var dpiX: Int?
    public var dpiY: Int?
    public var statusMessage: String
    public var protocolSupport: ProtocolSupport

    public init(
        battery: BatteryReading? = nil,
        firmware: String? = nil,
        serial: String? = nil,
        pollingHz: Int? = nil,
        dpiX: Int? = nil,
        dpiY: Int? = nil,
        statusMessage: String,
        protocolSupport: ProtocolSupport
    ) {
        self.battery = battery
        self.firmware = firmware
        self.serial = serial
        self.pollingHz = pollingHz
        self.dpiX = dpiX
        self.dpiY = dpiY
        self.statusMessage = statusMessage
        self.protocolSupport = protocolSupport
    }
}

/// Pluggable vendor peripheral driver contract.
/// Contributors add support for new hardware brands by implementing this protocol and registering it in `DriverRegistry`.
public protocol PeripheralDriver {
    var id: String { get }
    var displayName: String { get }
    var protocolSupport: ProtocolSupport { get }
    func matches(context: DriverQueryContext) -> Bool
    func query(context: DriverQueryContext) -> DriverQueryResult?
}

/// Central brand driver plugin registry.
public final class DriverRegistry {
    public static let shared = DriverRegistry(drivers: DriverRegistry.builtInDrivers())

    public private(set) var drivers: [PeripheralDriver]

    public init(drivers: [PeripheralDriver] = []) {
        self.drivers = drivers
    }

    public func register(_ driver: PeripheralDriver) {
        drivers.removeAll { $0.id == driver.id }
        drivers.append(driver)
    }

    public func match(context: DriverQueryContext) -> PeripheralDriver? {
        drivers.first { $0.matches(context: context) }
    }

    public func queryFirstMatch(context: DriverQueryContext) -> DriverQueryResult? {
        for driver in drivers where driver.matches(context: context) {
            if let result = driver.query(context: context) {
                return result
            }
        }
        return nil
    }

    public static func builtInDrivers() -> [PeripheralDriver] {
        [
            XiaomiX1TransportDriver(),
            AulaSC580TransportDriver(),
            AsusRogDriver(),
            CorsairBragiDriver(),
            HyperXDriver(),
            CompxVgnDriver(),
            WlmouseFeatureDriver(),
            SteelSeriesDriver(),
            CustomJsonProtocolDriver()
        ]
    }
}
