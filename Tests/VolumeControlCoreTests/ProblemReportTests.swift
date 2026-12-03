import Foundation
import Testing
@testable import VolumeControlCore

@Suite("ProblemReport")
struct ProblemReportTests {
    private func report(crash: CrashSummary? = nil, logLines: [String] = ["21:00:01 [keys] Volume key up"]) -> ProblemReport {
        ProblemReport(
            appVersion: "Version 1.0.2 (3)",
            osVersion: "macOS 27.2.1",
            macModel: "Mac17,2",
            output: "LG TV (HDMI, software volume)",
            details: ["Software volume: on", "Volume keys: allowed"],
            logLines: logLines,
            crash: crash
        )
    }

    @Test("a problem report asks what happened and lists the setup and log")
    func problemBody() {
        let body = report().body()
        #expect(body.contains("**What happened**"))
        #expect(body.contains("- VolumeControl: Version 1.0.2 (3)"))
        #expect(body.contains("- Mac model: Mac17,2"))
        #expect(body.contains("- Sound output: LG TV (HDMI, software volume)"))
        #expect(body.contains("- Software volume: on"))
        #expect(body.contains("21:00:01 [keys] Volume key up"))
        #expect(!body.contains("**Crash**"))
        #expect(report().title.isEmpty)
    }

    @Test("a crash report has a title and the crash details")
    func crashBody() {
        let crash = CrashSummary(
            version: "1.0.2", build: "3", osVersion: "macOS 27.2.1", timestamp: "2026-12-03 21:00",
            exception: "EXC_BAD_ACCESS (SIGSEGV)", frames: ["0  VolumeControl  ???"]
        )
        let crashReport = report(crash: crash)
        #expect(crashReport.title == "Crash: EXC_BAD_ACCESS (SIGSEGV) in 1.0.2 (3)")
        let body = crashReport.body()
        #expect(body.contains("**Crash**"))
        #expect(body.contains("0  VolumeControl  ???"))
        #expect(body.contains("2026-12-03 21:00"))
    }

    @Test("says so when there is no log")
    func emptyLog() {
        #expect(report(logLines: []).body().contains("No log entries"))
    }

    @Test("keeps only the newest log lines it is asked to")
    func trimsLog() {
        let body = report(logLines: ["old line", "new line"]).body(keepingLogLines: 1)
        #expect(body.contains("new line"))
        #expect(!body.contains("old line"))
    }

    @Test("describes the sound output from the monitor's state")
    func describesOutput() {
        let tv = OutputDevice(id: 7, uid: "tv", name: "LG TV", transport: .hdmi, hasVolumeControl: false)
        #expect(ProblemReport.describe(.ready(tv, .software)) == "LG TV (HDMI, software volume)")
        #expect(ProblemReport.describe(.noOutput) == "None")
        #expect(ProblemReport.describe(.failed("Boom")) == "Error: Boom")
        #expect(ProblemReport.describe(.idle) == "Not checked yet")
    }
}

@Suite("LogLineFormatter")
struct LogLineFormatterTests {
    @Test("uses 24-hour time whatever the Mac's clock setting")
    func uses24HourTime() throws {
        let zone = try #require(TimeZone(identifier: "Asia/Kathmandu"))
        let formatter = LogLineFormatter(timeZone: zone)
        // 15:31:39 UTC is 21:16:39 in Kathmandu (UTC+5:45).
        let date = Date(timeIntervalSince1970: 1_796_398_299)
        #expect(formatter.line(date: date, category: "keys", message: "Catching volume keys")
            == "21:16:39 [keys] Catching volume keys")
    }
}

@Suite("IssueLink")
struct IssueLinkTests {
    private func report(logLines: [String]) -> ProblemReport {
        ProblemReport(appVersion: "1.0.2", osVersion: "macOS", macModel: "Mac", output: "TV",
                      details: [], logLines: logLines, crash: nil)
    }

    @Test("opens a new issue on the repository with the bug label and the report")
    func buildsURL() throws {
        let url = try #require(IssueLink.newIssue(repository: "owner/repo", report: report(logLines: ["hello"])))
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.host == "github.com")
        #expect(parts.path == "/owner/repo/issues/new")
        let query = Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(query["labels"] == "bug")
        #expect(query["body"]?.contains("hello") == true)
    }

    @Test("keeps plus signs and ampersands in the text")
    func encodesSpecialCharacters() throws {
        let url = try #require(IssueLink.newIssue(repository: "owner/repo", report: report(logLines: ["Shift+Option & more"])))
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let body = parts.queryItems?.first { $0.name == "body" }?.value
        #expect(body?.contains("Shift+Option & more") == true)
    }

    @Test("drops the oldest log lines so the link stays short enough for the browser")
    func staysUnderLimit() throws {
        let lines = (0..<2_000).map { "line \($0) with some text to make it long" }
        let url = try #require(IssueLink.newIssue(repository: "owner/repo", report: report(logLines: lines)))
        #expect(url.absoluteString.count <= IssueLink.maxURLLength)
        #expect(url.absoluteString.contains("line%201999"))
        #expect(!url.absoluteString.contains("line%200%20"))
    }
}
