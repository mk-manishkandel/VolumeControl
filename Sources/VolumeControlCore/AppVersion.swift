import Foundation

/// The app's version, read from its Info.plist, as text for the menu panel.
public struct AppVersion: Equatable, Sendable {
    public let version: String?
    public let build: String?

    public init(infoDictionary: [String: Any]?) {
        version = Self.nonEmpty(infoDictionary?["CFBundleShortVersionString"])
        build = Self.nonEmpty(infoDictionary?["CFBundleVersion"])
    }

    /// "Version 1.0.0 (1)", or "Development build" when run outside the app bundle.
    public var displayText: String {
        guard let version else { return "Development build" }
        guard let build else { return "Version \(version)" }
        return "Version \(version) (\(build))"
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespaces), !text.isEmpty else {
            return nil
        }
        return text
    }
}
