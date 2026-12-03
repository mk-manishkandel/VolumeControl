import Testing
@testable import VolumeControlCore

@Suite("AppVersion")
struct AppVersionTests {
    @Test("shows the version and build from the app's Info.plist")
    func showsVersionAndBuild() {
        let version = AppVersion(infoDictionary: [
            "CFBundleShortVersionString": "1.0.0",
            "CFBundleVersion": "1",
        ])
        #expect(version.displayText == "Version 1.0.0 (1)")
    }

    @Test("leaves out the build when it is missing")
    func omitsMissingBuild() {
        let version = AppVersion(infoDictionary: ["CFBundleShortVersionString": "1.2.0"])
        #expect(version.displayText == "Version 1.2.0")
    }

    @Test("says development build when there is no version, as in swift run")
    func fallsBackWithoutInfoPlist() {
        #expect(AppVersion(infoDictionary: nil).displayText == "Development build")
        #expect(AppVersion(infoDictionary: ["CFBundleShortVersionString": "  "]).displayText == "Development build")
    }
}
