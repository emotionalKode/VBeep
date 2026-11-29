import Foundation

enum AppMetadata {
    static let authorName = "Bingxiang Huang"

    static var versionDescription: String {
        let version = infoValue(for: "CFBundleShortVersionString") ?? "—"
        let build = infoValue(for: "CFBundleVersion")
        guard let build else {
            return version
        }
        return "\(version) (\(build))"
    }

    private static func infoValue(for key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty else {
            return nil
        }
        return value
    }
}
