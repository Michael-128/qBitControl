import SwiftUI
import Combine

class MainViewModel: ObservableObject {
    @ObservedObject var serversHelper = ServersHelper.shared

    @MainActor
    func reconnectIfNeeded(on scenePhase: ScenePhase) {
        switch scenePhase {
        case .background:
            qBitData.shared.stopPolling()
        case .active:
            guard serversHelper.isLoggedIn else { return }
            if let activeServerId = serversHelper.activeServerId,
               let activeServer = serversHelper.getServer(id: activeServerId) {
                serversHelper.connect(server: activeServer)
            } else {
                qBitData.shared.startPolling()
            }
        case .inactive:
            break
        @unknown default:
            break
        }
    }
}
