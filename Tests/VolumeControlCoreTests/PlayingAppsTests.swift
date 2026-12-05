import Testing
@testable import VolumeControlCore

@Suite("Apps playing sound")
struct PlayingAppsTests {
    let music = MixerCandidate(bundleID: "com.apple.Music", displayName: "Music")
    let chrome = MixerCandidate(bundleID: "com.google.Chrome", displayName: "Google Chrome")
    let safari = MixerCandidate(bundleID: "com.apple.Safari", displayName: "Safari")
    let notes = MixerCandidate(bundleID: "com.apple.Notes", displayName: "Notes")

    private func suggestions(
        _ processes: [AudioProcessInfo],
        running: [MixerCandidate]? = nil,
        inMixer: Set<String> = [],
        excluded: Set<String> = [],
        own: String? = "io.github.mk-manishkandel.VolumeControl"
    ) -> [MixerCandidate] {
        PlayingApps.suggestions(
            audioProcesses: processes,
            runningApps: running ?? [music, chrome, safari, notes],
            inMixer: inMixer,
            excluded: excluded,
            ownBundleID: own
        )
    }

    @Test("lists the apps playing sound now, in running-app order")
    func listsPlayingApps() {
        let result = suggestions([
            AudioProcessInfo(pid: 1, bundleID: "com.apple.Music", isPlaying: true),
            AudioProcessInfo(pid: 2, bundleID: "com.apple.Notes", isPlaying: false),
        ])
        #expect(result == [music])
    }

    @Test("counts sound from an app's helper processes as the app's")
    func helperProcessesCount() {
        let result = suggestions([
            AudioProcessInfo(pid: 10, bundleID: "com.google.Chrome.helper", isPlaying: true),
            AudioProcessInfo(pid: 11, bundleID: "com.apple.WebKit.GPU", isPlaying: true),
        ])
        #expect(result == [chrome, safari])
    }

    @Test("leaves out apps already in the mixer, excluded apps and itself")
    func leavesOutKnownApps() {
        let own = MixerCandidate(bundleID: "io.github.mk-manishkandel.VolumeControl", displayName: "VolumeControl")
        let result = suggestions(
            [
                AudioProcessInfo(pid: 1, bundleID: "com.apple.Music", isPlaying: true),
                AudioProcessInfo(pid: 2, bundleID: "com.google.Chrome", isPlaying: true),
                AudioProcessInfo(pid: 3, bundleID: "com.apple.Safari", isPlaying: true),
                AudioProcessInfo(pid: 4, bundleID: own.bundleID, isPlaying: true),
            ],
            running: [music, chrome, safari, own],
            inMixer: ["com.apple.Music"],
            excluded: ["com.google.Chrome"]
        )
        #expect(result == [safari])
    }

    @Test("ignores sound from processes that belong to no running app")
    func ignoresSystemProcesses() {
        let result = suggestions([
            AudioProcessInfo(pid: 1, bundleID: "com.apple.CoreSpeech", isPlaying: true),
            AudioProcessInfo(pid: 2, bundleID: nil, isPlaying: true),
        ])
        #expect(result.isEmpty)
    }

    @Test("lists an app once, however many of its processes play")
    func appListedOnce() {
        let result = suggestions([
            AudioProcessInfo(pid: 1, bundleID: "com.google.Chrome", isPlaying: true),
            AudioProcessInfo(pid: 2, bundleID: "com.google.Chrome.helper", isPlaying: true),
        ])
        #expect(result == [chrome])
    }
}

@Suite("Playing-now list over time")
struct PlayingAppsListTests {
    let music = MixerCandidate(bundleID: "com.apple.Music", displayName: "Music")
    let chrome = MixerCandidate(bundleID: "com.google.Chrome", displayName: "Google Chrome")

    @Test("keeps an app through a short pause, then drops it")
    func shortPauseKeepsApp() {
        var list = PlayingAppsList().updated(with: [music], held: [], removed: [])
        for _ in 0..<PlayingAppsList.graceRefreshes {
            list = list.updated(with: [], held: [], removed: [])
            #expect(list.apps == [music])
        }
        list = list.updated(with: [], held: [], removed: [])
        #expect(list.apps.isEmpty)
    }

    @Test("keeps an app whose slider is being dragged, however long it is silent")
    func heldAppStays() {
        var list = PlayingAppsList().updated(with: [music], held: [], removed: [])
        for _ in 0..<10 {
            list = list.updated(with: [], held: [music.bundleID], removed: [])
        }
        #expect(list.apps == [music])
    }

    @Test("drops an app at once when it joins the mixer or is excluded")
    func removedAppGoes() {
        let list = PlayingAppsList()
            .updated(with: [music, chrome], held: [], removed: [])
            .updated(with: [chrome], held: [music.bundleID], removed: [music.bundleID])
        #expect(list.apps == [chrome])
    }

    @Test("keeps rows in place and adds new apps at the end")
    func stableOrder() {
        let list = PlayingAppsList()
            .updated(with: [music], held: [], removed: [])
            .updated(with: [chrome, music], held: [], removed: [])
        #expect(list.apps == [music, chrome])
    }
}

@Suite("Processes to tap")
struct TappableProcessesTests {
    @Test("adds audio processes AppKit doesn't list, such as Chrome's audio service")
    func includesAudioOnlyProcesses() {
        let workspace = [
            DiscoveredProcess(pid: 21389, bundleIdentifier: "com.google.Chrome"),
            DiscoveredProcess(pid: 27511, bundleIdentifier: "com.google.Chrome.helper"),
        ]
        let audio = [
            AudioProcessInfo(pid: 27510, bundleID: "com.google.Chrome.helper", isPlaying: true),
            AudioProcessInfo(pid: 27511, bundleID: "com.google.Chrome.helper", isPlaying: false),
        ]

        let merged = DiscoveredProcess.merging(workspace: workspace, audio: audio)

        #expect(merged.map(\.pid) == [21389, 27511, 27510])
        #expect(AppProcessGrouper.assign(["com.google.Chrome"], in: merged)["com.google.Chrome"] == [21389, 27511, 27510])
    }

    @Test("skips audio processes with no bundle ID")
    func skipsUnnamedProcesses() {
        let merged = DiscoveredProcess.merging(
            workspace: [],
            audio: [AudioProcessInfo(pid: 5, bundleID: nil, isPlaying: true)]
        )
        #expect(merged.isEmpty)
    }
}
