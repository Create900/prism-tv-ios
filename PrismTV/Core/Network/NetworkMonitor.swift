import Foundation
import Network
import Observation

public enum NetworkInterfaceType: String, Sendable {
    case wifi
    case cellular
    case wiredEthernet
    case other
    case none

    public var displayName: String {
        switch self {
        case .wifi: return "Wi-Fi"
        case .cellular: return "Hücresel"
        case .wiredEthernet: return "Ethernet"
        case .other: return "Diğer"
        case .none: return "Çevrimdışı"
        }
    }
}

@Observable
@MainActor
public final class NetworkMonitor {
    public private(set) var isConnected: Bool = true
    public private(set) var isExpensive: Bool = false
    public private(set) var interfaceType: NetworkInterfaceType = .other
    public private(set) var hasReceivedInitialPath: Bool = false

    private let monitor: NWPathMonitor
    private let monitorQueue = DispatchQueue(label: "com.prismtv.networkmonitor", qos: .utility)
    private var connectivityObservers: [UUID: @MainActor @Sendable (Bool) -> Void] = [:]

    public init() {
        let pathMonitor = NWPathMonitor()
        self.monitor = pathMonitor
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let expensive = path.isExpensive
            let iface: NetworkInterfaceType
            if !connected {
                iface = .none
            } else if path.usesInterfaceType(.wifi) {
                iface = .wifi
            } else if path.usesInterfaceType(.cellular) {
                iface = .cellular
            } else if path.usesInterfaceType(.wiredEthernet) {
                iface = .wiredEthernet
            } else {
                iface = .other
            }

            Task { @MainActor [weak self] in
                self?.applyUpdate(isConnected: connected, isExpensive: expensive, interfaceType: iface)
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    deinit {
        monitor.cancel()
    }

    @discardableResult
    public func addConnectivityObserver(_ handler: @escaping @MainActor @Sendable (Bool) -> Void) -> UUID {
        let id = UUID()
        connectivityObservers[id] = handler
        return id
    }

    public func removeConnectivityObserver(_ id: UUID) {
        connectivityObservers.removeValue(forKey: id)
    }

    private func applyUpdate(
        isConnected newConnected: Bool,
        isExpensive newExpensive: Bool,
        interfaceType newInterface: NetworkInterfaceType
    ) {
        let previous = isConnected
        let isInitialUpdate = !hasReceivedInitialPath
        hasReceivedInitialPath = true
        isConnected = newConnected
        isExpensive = newExpensive
        interfaceType = newInterface

        if isInitialUpdate || previous != newConnected {
            for handler in connectivityObservers.values {
                handler(newConnected)
            }
        }
    }
}
