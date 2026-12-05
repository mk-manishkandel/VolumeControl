import CoreAudio
import Testing
@testable import VolumeControlCore

@Suite("PerAppTapPlan")
struct PerAppTapPlanTests {
    private func request(_ bundleID: String, _ ids: [AudioObjectID], gain: Float = 1) -> PerAppTapRequest {
        PerAppTapRequest(bundleID: bundleID, processObjectIDs: ids, gain: gain)
    }

    private let running: [String: PerAppTapPlan.RunningTap] = [
        "music": .init(processObjectIDs: [1], outputUID: "tv"),
        "chrome": .init(processObjectIDs: [2, 3], outputUID: "tv"),
    ]

    @Test("keeps taps whose app, processes and output are unchanged")
    func keepsUnchanged() {
        let stop = PerAppTapPlan.tapsToStop(running: running, wanted: [request("music", [1]), request("chrome", [2, 3])], outputUID: "tv")
        #expect(stop.isEmpty)
    }

    @Test("stops the tap of an app that is no longer wanted")
    func stopsRemoved() {
        let stop = PerAppTapPlan.tapsToStop(running: running, wanted: [request("music", [1])], outputUID: "tv")
        #expect(stop == ["chrome"])
    }

    @Test("stops a tap whose app relaunched with new processes")
    func stopsChangedProcesses() {
        let stop = PerAppTapPlan.tapsToStop(running: running, wanted: [request("music", [9]), request("chrome", [2, 3])], outputUID: "tv")
        #expect(stop == ["music"])
    }

    @Test("stops every tap when the output changes, so they're rebuilt for the new device")
    func stopsOnOutputChange() {
        let stop = PerAppTapPlan.tapsToStop(running: running, wanted: [request("music", [1]), request("chrome", [2, 3])], outputUID: "monitor")
        #expect(Set(stop) == ["music", "chrome"])
    }

    @Test("keeps only the first request for an app listed twice, instead of crashing")
    func deduplicates() {
        let unique = PerAppTapPlan.uniqueRequests([request("music", [1]), request("music", [2]), request("chrome", [3])])
        #expect(unique.map(\.bundleID) == ["music", "chrome"])
        #expect(unique.first?.processObjectIDs == [1])
    }
}
