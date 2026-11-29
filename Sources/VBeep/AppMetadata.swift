import Foundation

enum AppMetadata {
    static let authorName = "Bingxiang Huang"
    static let repositoryURL = URL(
        string: "https://github.com/emotionalKode/VBeep"
    )!

    static var versionDescription: String {
        infoValue(for: "CFBundleShortVersionString") ?? "—"
    }

    private static func infoValue(for key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty else {
            return nil
        }
        return value
    }
}
