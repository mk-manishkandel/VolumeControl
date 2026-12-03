import Foundation

/// What goes into a GitHub issue when someone reports a problem or a crash.
public struct ProblemReport: Sendable {
    public let appVersion: String
    public let osVersion: String
    public let macModel: String
    public let output: String
    public let details: [String]
    public let logLines: [String]
    public let crash: CrashSummary?

    public init(appVersion: String, osVersion: String, macModel: String, output: String,
                details: [String], logLines: [String], crash: CrashSummary?) {
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.macModel = macModel
        self.output = output
        self.details = details
        self.logLines = logLines
        self.crash = crash
    }

    /// Empty for a problem, so the person writes their own; filled in for a crash.
    public var title: String {
        guard let crash else { return "" }
        return "Crash: \(crash.exception) in \(crash.appVersion)"
    }

    /// The issue text in Markdown, with only the newest `keepingLogLines` log lines.
    public func body(keepingLogLines limit: Int = .max) -> String {
        var sections = [whatHappened, setup]
        if let crash { sections.append(Self.crashSection(crash)) }
        sections.append(logSection(Array(logLines.suffix(max(0, limit)))))
        return sections.joined(separator: "\n\n") + "\n"
    }

    /// A one-line description of the sound output for the Setup list.
    public static func describe(_ state: OutputDeviceMonitor.State) -> String {
        switch state {
        case .idle: "Not checked yet"
        case .noOutput: "None"
        case let .ready(device, method):
            "\(device.name) (\(device.transport.displayName), \(method.displayName.lowercased()) volume)"
        case let .failed(message): "Error: \(message)"
        }
    }

    private var whatHappened: String {
        let prompt = crash == nil
            ? "<!-- What did you do, what did you expect, and what happened instead? -->"
            : "<!-- What were you doing when VolumeControl quit? -->"
        return "**What happened**\n\n\(prompt)\n"
    }

    private var setup: String {
        let lines = [
            "- VolumeControl: \(appVersion)",
            "- macOS: \(osVersion)",
            "- Mac model: \(macModel)",
            "- Sound output: \(output)",
        ] + details.map { "- \($0)" }
        return "**Setup**\n\n" + lines.joined(separator: "\n")
    }

    private static func crashSection(_ crash: CrashSummary) -> String {
        """
        **Crash**

        - When: \(crash.timestamp)
        - Version: \(crash.appVersion) on \(crash.osVersion)
        - Exception: \(crash.exception)

        ```
        \(crash.frames.joined(separator: "\n"))
        ```
        """
    }

    private func logSection(_ lines: [String]) -> String {
        let log = lines.isEmpty ? "No log entries." : lines.joined(separator: "\n")
        return "<details><summary>Recent log</summary>\n\n```\n\(log)\n```\n</details>"
    }
}

/// Builds the github.com link that opens a new issue with the report filled in. Nothing is
/// sent until the person reviews it in their browser and submits it.
public enum IssueLink {
    /// Browsers and GitHub reject much longer links.
    public static let maxURLLength = 8_000

    public static func newIssue(repository: String, report: ProblemReport) -> URL? {
        var keep = report.logLines.count
        while true {
            guard let url = url(repository: repository, title: report.title, body: report.body(keepingLogLines: keep)) else {
                return nil
            }
            if url.absoluteString.count <= maxURLLength || keep == 0 { return url }
            keep = keep > 20 ? keep * 3 / 4 : keep - 1
        }
    }

    private static func url(repository: String, title: String, body: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "github.com"
        components.path = "/\(repository)/issues/new"
        var items = [URLQueryItem(name: "labels", value: "bug")]
        if !title.isEmpty { items.append(URLQueryItem(name: "title", value: title)) }
        items.append(URLQueryItem(name: "body", value: body))
        components.queryItems = items
        // URLComponents leaves "+" as is, which GitHub would read as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}
