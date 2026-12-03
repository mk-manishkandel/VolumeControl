import Testing
@testable import VolumeControlCore

@Suite("VolumeCurve")
struct VolumeCurveTests {
    @Test("full level leaves sound unchanged")
    func fullLevelIsUnity() {
        #expect(VolumeCurve.gain(for: 1) == 1)
    }

    @Test("zero level is silent")
    func zeroLevelIsSilent() {
        #expect(VolumeCurve.gain(for: 0) == 0)
    }

    @Test("uses a cubic curve so steps sound even")
    func cubicCurve() {
        #expect(VolumeCurve.gain(for: 0.5) == 0.125)
    }

    @Test("keeps levels between 0 and 1", arguments: [
        (-0.5, 0.0), (1.5, 1.0), (0.25, 0.25), (Double.nan, 0.0),
    ])
    func clampsLevels(input: Double, expected: Double) {
        #expect(VolumeCurve.clamp(input) == expected)
    }

    @Test("never makes sound louder than the original")
    func neverAmplifies() {
        #expect(VolumeCurve.gain(for: 2) == 1)
    }
}

@Suite("GainStore")
struct GainStoreTests {
    @Test("starts at full gain")
    func startsAtUnity() {
        #expect(GainStore().gain == 1)
    }

    @Test("returns the gain that was set")
    func roundTrips() {
        let store = GainStore()
        store.set(0.3)
        #expect(store.gain == 0.3)
    }
}
