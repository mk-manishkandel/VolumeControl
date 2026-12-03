import AppKit
import OSLog
import VolumeControlCore

/// Lets people report a problem or a crash as a GitHub issue. It only opens a pre-filled
/// issue in the browser: nothing leaves the Mac until the person reviews it and submits it.
@MainActor
final class ProblemReporter {
    private static let repository = "mk-manishkandel/VolumeControl"
    private static let subsystem = "io.github.mk-manishkandel.VolumeControl"
    private static let lastCrashCheckKey = "lastCrashCheck"
    /// How far back to read this run's log for a report.
    private static let logWindow: TimeInterval = 30 * 60
    private static let maxLogLines = 200
    private static let logger = Logger(subsystem: subsystem, category: "report")

    private let monitor: OutputDeviceMonitor
    private let volume: SoftwareVolumeController
    private let keys: MediaKeyInterceptor
    private let defaults: UserDefaults

    init(monitor: OutputDeviceMonitor, volume: SoftwareVolumeController,
         keys: MediaKeyInterceptor, defaults: UserDefaults = .standard) {
        self.monitor = monitor
        self.volume = volume
        self.keys = keys
        self.defaults = defaults
    }

    /// Opens a new GitHub issue with this Mac's setup and the recent log filled in.
    func reportProblem() {
        open(makeReport(crash: nil))
    }

    /// If VolumeControl crashed since the last launch, offers to report it. The first
    /// launch only notes the time, so crashes from before then aren't brought up.
    func checkForCrashSinceLastLaunch() {
        let now = Date()
        let lastCheck = defaults.object(forKey: Self.lastCrashCheckKey) as? Date
        defaults.set(now, forKey: Self.lastCrashCheckKey)
        guard let lastCheck else { return }

        guard let file = CrashReportFinder.newest(in: Self.crashReportFiles(), appName: "VolumeControl", after: lastCheck)
        else { return }
        Self.logger.notice("Found crash report \(file.url.lastPathComponent, privacy: .public)")
        let crash = Self.readCrash(at: file.url)
        if let crash, let current = AppVersion(infoDictionary: Bundle.main.infoDictionary).version,
           !crash.isFrom(version: current) {
            Self.logger.notice("Not offering crash from \(crash.version, privacy: .public): running \(current, privacy: .public)")
            return
        }
        if askToReportCrash() {
            open(makeReport(crash: crash))
        }
    }

    private func makeReport(crash: CrashSummary?) -> ProblemReport {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        return ProblemReport(
            appVersion: AppVersion(infoDictionary: Bundle.main.infoDictionary).displayText,
            osVersion: "macOS \(os)",
            macModel: Self.macModel(),
            output: ProblemReport.describe(monitor.state),
            details: [
                "Software volume: \(volume.isEnabled ? "on" : "off")",
                "Volume keys: \(keys.needsAccessibility ? "need Accessibility permission" : "allowed")",
            ],
            logLines: Self.recentLogLines(),
            crash: crash
        )
    }

    private func open(_ report: ProblemReport) {
        guard let url = IssueLink.newIssue(repository: Self.repository, report: report) else {
            Self.logger.error("Couldn't build the issue link")
            showError()
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func askToReportCrash() -> Bool {
        let alert = NSAlert()
        alert.messageText = "VolumeControl quit unexpectedly"
        alert.informativeText = "Report it on GitHub to help get it fixed. A new issue opens in your browser with the crash details filled in, and nothing is sent until you submit it."
        alert.addButton(withTitle: "Report…")
        alert.addButton(withTitle: "Not Now")
        NSApplication.shared.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func showError() {
        let alert = NSAlert()
        alert.messageText = "Couldn't open the report"
        alert.informativeText = "Please report the problem at github.com/\(Self.repository)/issues."
        NSApplication.shared.activate()
        alert.runModal()
    }

    // MARK: - Reading the system

    /// "Mac17,2" and the like.
    private static func macModel() -> String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "Unknown" }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return "Unknown" }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }

    /// This run's own log entries, oldest first, as "21:04:05 [keys] Volume key up …".
    private static func recentLogLines() -> [String] {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let start = store.position(date: Date().addingTimeInterval(-logWindow))
            let predicate = NSPredicate(format: "subsystem == %@", subsystem)
            let formatter = LogLineFormatter()
            let lines = try store.getEntries(at: start, matching: predicate)
                .compactMap { $0 as? OSLogEntryLog }
                .map { formatter.line(date: $0.date, category: $0.category, message: $0.composedMessage) }
            return Array(lines.suffix(maxLogLines))
        } catch {
            logger.error("Couldn't read the log: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    private static func crashReportFiles() -> [CrashReportFile] {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/DiagnosticReports")
        do {
            return try FileManager.default
                .contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
                .compactMap { url in
                    let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                    return date.map { CrashReportFile(url: url, date: $0) }
                }
        } catch {
            logger.error("Couldn't list crash reports: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    private static func readCrash(at url: URL) -> CrashSummary? {
        do {
            return CrashSummary(ipsText: try String(contentsOf: url, encoding: .utf8))
        } catch {
            logger.error("Couldn't read crash report: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
