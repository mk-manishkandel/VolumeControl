import Foundation
import Testing
@testable import VolumeControlCore

/// A trimmed macOS crash report (.ips): a JSON header line, then the JSON body.
private let sampleIPS = """
{"app_name":"VolumeControl","timestamp":"2026-12-03 20:30:08.00 +0545","app_version":"0.1.0","build_version":"1","bug_type":"309","os_version":"macOS 27.2.1 (26B131)","name":"VolumeControl"}
{
  "exception" : {"type" : "EXC_BREAKPOINT", "signal" : "SIGTRAP"},
  "faultingThread" : 1,
  "threads" : [
    {"frames" : [{"imageIndex" : 0, "symbol" : "mach_msg2_trap"}]},
    {"frames" : [
      {"imageIndex" : 1, "symbol" : "_dispatch_assert_queue_fail"},
      {"imageIndex" : 1, "symbol" : "dispatch_assert_queue"},
      {"imageIndex" : 2},
      {"imageIndex" : 0, "symbol" : "start_wqthread"}
    ]}
  ],
  "usedImages" : [
    {"name" : "libsystem_kernel.dylib"},
    {"name" : "libdispatch.dylib"},
    {"name" : "VolumeControl"}
  ]
}
"""

@Suite("CrashSummary")
struct CrashSummaryTests {
    @Test("reads the version, macOS, exception and the crashed thread's frames")
    func parsesReport() throws {
        let summary = try #require(CrashSummary(ipsText: sampleIPS))
        #expect(summary.appVersion == "0.1.0 (1)")
        #expect(summary.osVersion == "macOS 27.2.1 (26B131)")
        #expect(summary.timestamp == "2026-12-03 20:30:08.00 +0545")
        #expect(summary.exception == "EXC_BREAKPOINT (SIGTRAP)")
        #expect(summary.frames == [
            "0  libdispatch.dylib  _dispatch_assert_queue_fail",
            "1  libdispatch.dylib  dispatch_assert_queue",
            "2  VolumeControl  ???",
            "3  libsystem_kernel.dylib  start_wqthread",
        ])
    }

    @Test("tells whether the crash came from the version that's running")
    func matchesVersion() throws {
        let summary = try #require(CrashSummary(ipsText: sampleIPS))
        #expect(summary.isFrom(version: "0.1.0"))
        #expect(!summary.isFrom(version: "1.1.0"))
    }

    @Test("keeps only the top frames")
    func limitsFrames() throws {
        let summary = try #require(CrashSummary(ipsText: sampleIPS, maxFrames: 2))
        #expect(summary.frames.count == 2)
    }

    @Test("returns nil for text that isn't a crash report")
    func rejectsGarbage() {
        #expect(CrashSummary(ipsText: "") == nil)
        #expect(CrashSummary(ipsText: "not json\nat all") == nil)
    }
}

@Suite("CrashReportFinder")
struct CrashReportFinderTests {
    private let checkedAt = Date(timeIntervalSince1970: 1_000)

    private func file(_ name: String, at seconds: TimeInterval) -> CrashReportFile {
        CrashReportFile(url: URL(fileURLWithPath: "/reports/\(name)"), date: Date(timeIntervalSince1970: seconds))
    }

    @Test("finds the newest VolumeControl crash since the last check")
    func findsNewest() {
        let files = [
            file("VolumeControl-2026-12-03-1.ips", at: 1_100),
            file("VolumeControl-2026-12-03-2.ips", at: 1_200),
            file("Safari-2026-12-03.ips", at: 1_300),
        ]
        #expect(CrashReportFinder.newest(in: files, appName: "VolumeControl", after: checkedAt)
            == file("VolumeControl-2026-12-03-2.ips", at: 1_200))
    }

    @Test("ignores crashes already seen and other kinds of report")
    func ignoresOldAndOther() {
        let files = [
            file("VolumeControl-old.ips", at: 900),
            file("VolumeControl-hang.spin", at: 1_100),
            file("VolumeControlHelper-2026.ips", at: 1_100),
        ]
        #expect(CrashReportFinder.newest(in: files, appName: "VolumeControl", after: checkedAt) == nil)
    }
}
