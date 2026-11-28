import Foundation
import VBeepCore

enum PreferenceKey {
    static let detectionMode = "networkDetectionMode"
    static let manualInterface = "manualVPNInterface"
}

enum Preferences {
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            PreferenceKey.detectionMode: DetectionMode.automatic.rawValue,
            PreferenceKey.manualInterface: ""
        ])
    }

    static func current() -> DetectionSettings {
        let defaults = UserDefaults.standard
        let mode = defaults.string(forKey: PreferenceKey.detectionMode)
            .flatMap(DetectionMode.init(rawValue:))
            ?? .automatic
        let manualInterface = defaults.string(forKey: PreferenceKey.manualInterface)
        return DetectionSettings(
            mode: mode,
            manualInterface: manualInterface?.isEmpty == true ? nil : manualInterface
        )
    }
}
