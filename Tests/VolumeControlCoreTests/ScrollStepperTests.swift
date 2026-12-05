import Testing
@testable import VolumeControlCore

@Suite("Scroll steps")
struct ScrollStepperTests {
    @Test("small trackpad movements add up to a step")
    func accumulates() {
        var stepper = ScrollStepper()
        #expect(stepper.add(4) == 0)
        #expect(stepper.add(4) == 0)
        #expect(stepper.add(4) == 1)
        #expect(stepper.add(-12) == -1)
    }

    @Test("a long movement is several steps at once")
    func severalSteps() {
        var stepper = ScrollStepper()
        #expect(stepper.add(35) == 3)
        #expect(stepper.add(5) == 1)
    }

    @Test("one notch of a click wheel is one step, however far it reports")
    func wheelNotchIsOneStep() {
        #expect(ScrollStepper.points(deltaY: 0.1, isPrecise: false) == ScrollStepper.pointsPerStep)
        #expect(ScrollStepper.points(deltaY: -3, isPrecise: false) == -ScrollStepper.pointsPerStep)
        #expect(ScrollStepper.points(deltaY: 0, isPrecise: false) == 0)
        #expect(ScrollStepper.points(deltaY: 2.5, isPrecise: true) == 2.5)
    }
}
