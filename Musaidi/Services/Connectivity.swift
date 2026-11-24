import Network
import Observation

@MainActor @Observable final class Connectivity {
    private let monitor = NWPathMonitor()
    private(set) var isOnline = false
    var onReconnect: (() -> Void)?
    init(monitoring: Bool = true, initiallyOnline: Bool = false) {
        isOnline = initiallyOnline
        guard monitoring else { return }
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let wasOnline = self.isOnline
                self.isOnline = connected
                if connected && !wasOnline { self.onReconnect?() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "musaidi.connectivity"))
    }
    deinit { monitor.cancel() }
}
