import CoreAudio

/// Decides which running per-app taps must be torn down before the engine
/// builds the wanted ones. Kept apart from Core Audio so it can be tested.
public enum PerAppTapPlan {
    /// What the engine needs to know about a tap that is already running.
    public struct RunningTap: Equatable, Sendable {
        public let processObjectIDs: [AudioObjectID]
        public let outputUID: String

        public init(processObjectIDs: [AudioObjectID], outputUID: String) {
            self.processObjectIDs = processObjectIDs
            self.outputUID = outputUID
        }
    }

    /// The bundle IDs of running taps to stop: the app is no longer wanted, it
    /// relaunched with new processes, or the output changed. A tap keeps
    /// sending sound to the device it was built for, so after an output change
    /// every tap must be rebuilt for the new device.
    public static func tapsToStop(running: [String: RunningTap], wanted: [PerAppTapRequest], outputUID: String) -> [String] {
        let wantedByID = Dictionary(uniqueRequests(wanted).map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })
        return running.compactMap { bundleID, tap in
            guard let request = wantedByID[bundleID],
                  request.processObjectIDs == tap.processObjectIDs,
                  tap.outputUID == outputUID
            else { return bundleID }
            return nil
        }
    }

    /// The requests with each app listed once, keeping the first. A damaged
    /// saved mixer list could otherwise list an app twice.
    public static func uniqueRequests(_ requests: [PerAppTapRequest]) -> [PerAppTapRequest] {
        var seen = Set<String>()
        return requests.filter { seen.insert($0.bundleID).inserted }
    }
}
