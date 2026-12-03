import Foundation

/// Formats a log entry as "21:16:39 [keys] Catching volume keys" for a problem report.
public struct LogLineFormatter: Sendable {
    private let timeZone: TimeZone

    public init(timeZone: TimeZone = .current) {
        self.timeZone = timeZone
    }

    public func line(date: Date, category: String, message: String) -> String {
        "\(time(of: date)) [\(category)] \(message)"
    }

    /// Always 24-hour: a fixed POSIX locale stops the Mac's 12-hour clock setting from
    /// turning "HH" into "9:16:39 PM".
    private func time(of date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
