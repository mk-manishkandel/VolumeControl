import CoreAudio
import Testing
@testable import VolumeControlCore

@Suite("AppProcessGrouper")
struct AppProcessGrouperTests {
    let processes: [DiscoveredProcess] = [
        DiscoveredProcess(pid: 100, bundleIdentifier: "com.google.Chrome"),
        DiscoveredProcess(pid: 101, bundleIdentifier: "com.google.Chrome.helper"),
        DiscoveredProcess(pid: 102, bundleIdentifier: "com.apple.Safari"),
        DiscoveredProcess(pid: 103, bundleIdentifier: "com.apple.WebKit.WebContent"),
        DiscoveredProcess(pid: 104, bundleIdentifier: "com.apple.Music"),
        DiscoveredProcess(pid: 105, bundleIdentifier: nil),
    ]

    @Test("groups an app with its helper processes")
    func chromeHelpers() {
        #expect(AppProcessGrouper.processIDs(for: "com.google.Chrome", in: processes) == [100, 101])
    }

    @Test("groups Safari with its WebKit processes")
    func safariWebKit() {
        #expect(AppProcessGrouper.processIDs(for: "com.apple.Safari", in: processes) == [102, 103])
    }

    @Test("does not group other apps' processes")
    func noCrossGrouping() {
        #expect(AppProcessGrouper.processIDs(for: "com.apple.Music", in: processes) == [104])
    }

    @Test("gives each process to only one app, the most specific match")
    func assignsEachProcessOnce() {
        let nested: [DiscoveredProcess] = [
            DiscoveredProcess(pid: 1, bundleIdentifier: "com.foo"),
            DiscoveredProcess(pid: 2, bundleIdentifier: "com.foo.helper"),
            DiscoveredProcess(pid: 3, bundleIdentifier: "com.foo.bar"),
            DiscoveredProcess(pid: 4, bundleIdentifier: "com.foo.bar.helper"),
        ]

        let groups = AppProcessGrouper.assign(["com.foo", "com.foo.bar"], in: nested)

        #expect(groups["com.foo"] == [1, 2])
        #expect(groups["com.foo.bar"] == [3, 4])
    }

    @Test("a direct match beats Safari's WebKit rule")
    func directMatchBeatsHelperRule() {
        let withWebKitApp = processes + [DiscoveredProcess(pid: 106, bundleIdentifier: "com.apple.WebKit.WebContent.custom")]

        let groups = AppProcessGrouper.assign(["com.apple.Safari", "com.apple.WebKit.WebContent"], in: withWebKitApp)

        #expect(groups["com.apple.WebKit.WebContent"] == [103, 106])
        #expect(groups["com.apple.Safari"] == [102])
    }

    @Test("leaves out apps with no running processes")
    func omitsAppsNotRunning() {
        #expect(AppProcessGrouper.assign(["com.example.NotRunning"], in: processes).isEmpty)
    }

    @Test("ignores processes with no bundle ID")
    func ignoresUnknownProcesses() {
        #expect(AppProcessGrouper.processIDs(for: "com.apple.Music", in: processes).contains(105) == false)
    }
}

@MainActor
@Suite("PerAppMixer")
struct PerAppMixerTests {
    let chrome = DiscoveredProcess(pid: 100, bundleIdentifier: "com.google.Chrome")
    let chromeHelper = DiscoveredProcess(pid: 101, bundleIdentifier: "com.google.Chrome.helper")
    let music = DiscoveredProcess(pid: 104, bundleIdentifier: "com.apple.Music")

    /// A mixer whose PID translation is a fake, so tests never talk to Core Audio.
    private func makeMixer(engine: FakePerAppEngine, store: any AppVolumeStore = InMemoryAppVolumeStore()) -> PerAppMixer {
        PerAppMixer(engine: engine, store: store, translatePID: { AudioObjectID(UInt32($0)) })
    }

    @Test("starts empty")
    func startsEmpty() {
        #expect(PerAppMixer(engine: FakePerAppEngine()).apps.isEmpty)
    }

    @Test("adds an app at full volume")
    func addsApp() {
        let mixer = PerAppMixer(engine: FakePerAppEngine())

        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")

        #expect(mixer.apps == [AppVolume(bundleID: "com.apple.Music", displayName: "Music")])
    }

    @Test("adds an app already muted, so it never plays at full volume first")
    func addsAppMuted() {
        let engine = FakePerAppEngine()
        let mixer = PerAppMixer(engine: engine)

        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music", level: 0.4, isMuted: true)

        #expect(mixer.apps == [AppVolume(bundleID: "com.apple.Music", displayName: "Music", level: 0.4, isMuted: true)])
    }

    @Test("scrolling over an app's slider moves it by the step size and unmutes it")
    func nudgesLevel() {
        let mixer = PerAppMixer(engine: FakePerAppEngine())
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music", level: 0.5, isMuted: true)

        mixer.nudgeLevel(steps: -2, stepCount: 20, forBundleID: "com.apple.Music")

        #expect(mixer.apps.first?.level == 0.4)
        #expect(mixer.apps.first?.isMuted == false)
        mixer.nudgeLevel(steps: 50, stepCount: 20, forBundleID: "com.apple.Music")
        #expect(mixer.apps.first?.level == 1)
    }

    @Test("does not add the same app twice")
    func noDuplicates() {
        let mixer = PerAppMixer(engine: FakePerAppEngine())
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")

        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")

        #expect(mixer.apps.count == 1)
    }

    @Test("taps a running app and its helpers when an output is set")
    func tapsRunningApp() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.addApp(bundleID: "com.google.Chrome", displayName: "Chrome")
        mixer.refreshRunningProcesses([chrome, chromeHelper, music])

        mixer.updateOutput(uid: "tv-uid")

        #expect(engine.taps.map(\.bundleID) == ["com.google.Chrome"])
        #expect(engine.taps.first?.processObjectIDs.count == 2)
    }

    @Test("does not tap an app that is not running")
    func noTapWhenNotRunning() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.addApp(bundleID: "com.google.Chrome", displayName: "Chrome")
        mixer.refreshRunningProcesses([music])

        mixer.updateOutput(uid: "tv-uid")

        #expect(engine.taps.isEmpty)
    }

    @Test("reports the tapped processes so the master tap can exclude them")
    func reportsTappedProcesses() {
        let mixer = makeMixer(engine: FakePerAppEngine())
        mixer.addApp(bundleID: "com.google.Chrome", displayName: "Chrome")
        mixer.refreshRunningProcesses([chrome, chromeHelper])

        mixer.updateOutput(uid: "tv-uid")

        #expect(mixer.tappedProcessIDs == [100, 101])
    }

    @Test("stops the taps when the output goes away")
    func stopsWithoutOutput() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")
        mixer.refreshRunningProcesses([music])
        mixer.updateOutput(uid: "tv-uid")
        #expect(engine.taps.count == 1)

        mixer.updateOutput(uid: nil)

        #expect(engine.taps.isEmpty)
        #expect(mixer.tappedProcessIDs.isEmpty)
    }

    @Test("muting an app sends zero gain to its tap")
    func muteSendsZeroGain() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")
        mixer.refreshRunningProcesses([music])
        mixer.updateOutput(uid: "tv-uid")

        mixer.setMuted(true, forBundleID: "com.apple.Music")

        #expect(engine.gains["com.apple.Music"] == 0)
    }

    @Test("an app's gain is its level on the cubic curve")
    func appGainIsCurved() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")
        mixer.refreshRunningProcesses([music])
        mixer.updateOutput(uid: "tv-uid")

        mixer.setLevel(0.5, forBundleID: "com.apple.Music")

        #expect(engine.gains["com.apple.Music"] == 0.125)
    }

    @Test("an app's gain is scaled by the master volume, so it never plays louder than the master")
    func appGainFollowsMaster() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")
        mixer.refreshRunningProcesses([music])
        mixer.updateOutput(uid: "tv-uid")

        mixer.setMasterGain(0.5)

        #expect(engine.gains["com.apple.Music"] == 0.5)
        mixer.setLevel(0.5, forBundleID: "com.apple.Music")
        #expect(engine.gains["com.apple.Music"] == 0.0625)
    }

    @Test("master mute silences every mixed app")
    func masterMuteSilencesApps() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")
        mixer.addApp(bundleID: "com.google.Chrome", displayName: "Chrome")
        mixer.refreshRunningProcesses([music, chrome])
        mixer.updateOutput(uid: "tv-uid")

        mixer.setMasterGain(0)

        #expect(engine.gains["com.apple.Music"] == 0)
        #expect(engine.gains["com.google.Chrome"] == 0)
    }

    @Test("taps started after a master change use the current master volume")
    func newTapsUseMaster() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.setMasterGain(0.25)
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")
        mixer.refreshRunningProcesses([music])

        mixer.updateOutput(uid: "tv-uid")

        #expect(engine.taps.first?.gain == 0.25)
    }

    @Test("never taps the same process for two apps")
    func noProcessInTwoTaps() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.addApp(bundleID: "com.foo", displayName: "Foo")
        mixer.addApp(bundleID: "com.foo.bar", displayName: "Bar")
        mixer.refreshRunningProcesses([
            DiscoveredProcess(pid: 1, bundleIdentifier: "com.foo"),
            DiscoveredProcess(pid: 3, bundleIdentifier: "com.foo.bar"),
        ])

        mixer.updateOutput(uid: "tv-uid")

        let all = engine.taps.flatMap(\.processObjectIDs)
        #expect(all.count == Set(all).count)
        #expect(mixer.tappedProcessIDs.count == 2)
    }

    @Test("sends the new output to the engine when the output changes")
    func passesNewOutput() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")
        mixer.refreshRunningProcesses([music])
        mixer.updateOutput(uid: "tv-uid")

        mixer.updateOutput(uid: "monitor-uid")

        #expect(engine.outputUID == "monitor-uid")
        #expect(engine.taps.count == 1)
    }

    @Test("restart rebuilds every tap from scratch, for after the Mac wakes")
    func restartRebuilds() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")
        mixer.refreshRunningProcesses([music])
        mixer.updateOutput(uid: "tv-uid")
        let stopsBefore = engine.stopCount

        mixer.restart()

        #expect(engine.stopCount == stopsBefore + 1)
        #expect(engine.taps.map(\.bundleID) == ["com.apple.Music"])
    }

    @Test("turning an app off removes its tap")
    func disableRemovesTap() {
        let engine = FakePerAppEngine()
        let mixer = makeMixer(engine: engine)
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")
        mixer.refreshRunningProcesses([music])
        mixer.updateOutput(uid: "tv-uid")
        #expect(engine.taps.count == 1)

        mixer.setEnabled(false, forBundleID: "com.apple.Music")

        #expect(engine.taps.isEmpty)
    }

    @Test("an excluded app can never be added")
    func excludedCannotBeAdded() {
        let mixer = PerAppMixer(engine: FakePerAppEngine())
        mixer.excludeApp(bundleID: "com.apple.Music")

        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")

        #expect(mixer.apps.isEmpty)
        #expect(mixer.excludedBundleIDs.contains("com.apple.Music"))
    }

    @Test("excluding an app removes it from the mixer")
    func excludeRemovesApp() {
        let mixer = PerAppMixer(engine: FakePerAppEngine())
        mixer.addApp(bundleID: "com.apple.Music", displayName: "Music")

        mixer.excludeApp(bundleID: "com.apple.Music")

        #expect(mixer.apps.isEmpty)
    }

    @Test("remembers per-app volumes across launches")
    func remembersVolumes() {
        let store = InMemoryAppVolumeStore()
        let first = PerAppMixer(engine: FakePerAppEngine(), store: store)
        first.addApp(bundleID: "com.apple.Music", displayName: "Music")
        first.setLevel(0.5, forBundleID: "com.apple.Music")

        let second = PerAppMixer(engine: FakePerAppEngine(), store: store)

        #expect(second.apps.first?.level == 0.5)
    }
}

@MainActor
final class FakePerAppEngine: PerAppVolumeEngine {
    private(set) var taps: [PerAppTapRequest] = []
    private(set) var gains: [String: Float] = [:]
    private(set) var outputUID: String?
    private(set) var stopCount = 0

    func rebuild(taps: [PerAppTapRequest], outputUID: String) throws(AudioDeviceError) {
        self.outputUID = outputUID
        self.taps = taps
        for tap in taps { gains[tap.bundleID] = tap.gain }
    }

    func setGain(_ gain: Float, forBundleID bundleID: String) {
        gains[bundleID] = gain
    }

    func stop() {
        stopCount += 1
        taps = []
    }
}
