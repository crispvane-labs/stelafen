import Foundation
import ServiceManagement

@MainActor
@Observable
public final class LaunchAtLoginManager {
    public private(set) var isEnabled: Bool = false
    public private(set) var statusNote: String = "Off"

    public init() {
        refreshStatus()
    }

    public func refreshStatus() {
        let status = SMAppService.mainApp.status
        switch status {
        case .enabled:
            isEnabled = true
            statusNote = "Enabled"
        case .requiresApproval:
            isEnabled = false
            statusNote = "Requires approval in macOS Login Items"
        case .notRegistered:
            isEnabled = false
            statusNote = "Off"
        case .notFound:
            isEnabled = false
            statusNote = "Available in bundled Stelafen.app"
        @unknown default:
            isEnabled = false
            statusNote = "Off"
        }
    }

    public func toggle() {
        do {
            if isEnabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            refreshStatus()
        } catch {
            refreshStatus()
            statusNote = "Could not update Login Item: \(error.localizedDescription)"
        }
    }
}
