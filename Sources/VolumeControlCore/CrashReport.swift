import Foundation

/// The parts of a macOS crash report (.ips) worth putting in a bug report: no file paths
/// or personal details, only versions, the exception and the crashed thread's frames.
public struct CrashSummary: Equatable, Sendable {
    public let appVersion: String
    public let osVersion: String
    public let timestamp: String
    public let exception: String
    public let frames: [String]

    public static let defaultMaxFrames = 12

    public init(appVersion: String, osVersion: String, timestamp: String, exception: String, frames: [String]) {
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.timestamp = timestamp
        self.exception = exception
        self.frames = frames
    }

    /// Parses an .ips file: one line of JSON header, then the JSON body. Nil if it isn't one.
    public init?(ipsText: String, maxFrames: Int = defaultMaxFrames) {
        let parts = ipsText.split(separator: "\n", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let header = Self.jsonObject(parts[0]),
              let body = Self.jsonObject(parts[1])
        else { return nil }

        let version = header["app_version"] as? String ?? "?"
        let build = header["build_version"] as? String
        self.init(
            appVersion: build.map { "\(version) (\($0))" } ?? version,
            osVersion: header["os_version"] as? String ?? "?",
            timestamp: header["timestamp"] as? String ?? "?",
            exception: Self.exception(in: body),
            frames: Array(Self.crashedFrames(in: body).prefix(maxFrames))
        )
    }

    private static func jsonObject(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func exception(in body: [String: Any]) -> String {
        guard let exception = body["exception"] as? [String: Any],
              let type = exception["type"] as? String
        else { return "Unknown" }
        guard let signal = exception["signal"] as? String else { return type }
        return "\(type) (\(signal))"
    }

    /// "0  libdispatch.dylib  dispatch_assert_queue" for each frame of the thread that crashed.
    private static func crashedFrames(in body: [String: Any]) -> [String] {
        guard let threadIndex = body["faultingThread"] as? Int,
              let threads = body["threads"] as? [[String: Any]],
              threads.indices.contains(threadIndex),
              let frames = threads[threadIndex]["frames"] as? [[String: Any]]
        else { return [] }
        let images = (body["usedImages"] as? [[String: Any]] ?? []).map { $0["name"] as? String ?? "???" }

        return frames.enumerated().map { index, frame in
            let imageIndex = frame["imageIndex"] as? Int ?? -1
            let image = images.indices.contains(imageIndex) ? images[imageIndex] : "???"
            let symbol = frame["symbol"] as? String ?? "???"
            return "\(index)  \(image)  \(symbol)"
        }
    }
}

/// A crash report file in ~/Library/Logs/DiagnosticReports and when it was written.
public struct CrashReportFile: Equatable, Sendable {
    public let url: URL
    public let date: Date

    public init(url: URL, date: Date) {
        self.url = url
        self.date = date
    }
}

public enum CrashReportFinder {
    /// The newest crash report for the app written after `date`, if any. macOS names them
    /// "<AppName>-<date>.ips".
    public static func newest(in files: [CrashReportFile], appName: String, after date: Date) -> CrashReportFile? {
        files
            .filter { file in
                let name = file.url.lastPathComponent
                return name.hasPrefix("\(appName)-") && name.hasSuffix(".ips") && file.date > date
            }
            .max { $0.date < $1.date }
    }
}
