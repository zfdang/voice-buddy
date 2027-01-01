import XCTest
import Sparkle
@testable import VoiceBuddyApp

final class UpdateHistoryTests: XCTestCase {
    func testCrossVersionHistory() throws {
        let versions = ["1.11.0", "1.8.1", "1.8.2", "1.9.0", "1.10.0", "1.12.0", "1.9.0", "1.10.1-beta"]
        let data = try JSONSerialization.data(withJSONObject: versions.map {
            ["version": $0, "date": "2026-12-01", "en": ["New feature"], "zh": ["新功能"]] as [String: Any]
        })
        let notes = try UpdateRelease.releases(in: data, installed: "1.8.1", target: "1.11.0")
        XCTAssertEqual(notes.map(\.version), ["1.11.0", "1.10.0", "1.9.0", "1.8.2"])
        XCTAssertEqual(notes.first?.zh, ["新功能"])
        XCTAssertTrue(try UpdateRelease.releases(in: data, installed: "1.11.0", target: "1.11.0").isEmpty)
        XCTAssertFalse(UpdateRelease.valid("1.2.3/../../"))
        XCTAssertThrowsError(try UpdateRelease.releases(in: Data(), installed: "1.8.1", target: "1.11.0"))
    }

    @MainActor
    func testManualUpdatePolicyAndNotificationPersistence() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = UpdaterViewModel(defaults: defaults)
        let updater = try XCTUnwrap(model.updaterInstance)
        XCTAssertTrue(model.responds(to: NSSelectorFromString("updater:mayPerformUpdateCheck:error:")))
        XCTAssertTrue(model.responds(to: NSSelectorFromString("updater:didFinishUpdateCycleForUpdateCheck:error:")))
        XCTAssertThrowsError(try model.updater(updater, mayPerform: .updatesInBackground))
        XCTAssertNoThrow(try model.updater(updater, mayPerform: .updateInformation))
        XCTAssertNoThrow(try model.updater(updater, mayPerform: .updates))
        XCTAssertTrue(model.receiveNotifications)
        model.found(version: "1.10.0")
        XCTAssertEqual(model.unseenVersion, "1.10.0")
        model.markSeen("1.10.0")
        let next = UpdaterViewModel(defaults: defaults)
        next.found(version: "1.10.0")
        XCTAssertNil(next.unseenVersion)
        next.found(version: "1.11.0")
        next.markSeen("1.10.0")
        XCTAssertEqual(next.unseenVersion, "1.11.0")
        next.receiveNotifications = false
        XCTAssertNil(next.unseenVersion)
        let disabled = UpdaterViewModel(defaults: defaults)
        XCTAssertFalse(disabled.receiveNotifications)
        disabled.checkForUpdates(background: true)
        XCTAssertEqual(disabled.status, .idle)
        disabled.found(version: "1.11.0")
        XCTAssertEqual(disabled.status, .available("1.11.0"))
        XCTAssertNil(disabled.unseenVersion)
    }

    @MainActor
    func testBackgroundProbeErrorPreservesKnownUpdate() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = UpdaterViewModel(defaults: defaults)
        let updater = try XCTUnwrap(model.updaterInstance)

        model.found(version: "2.0.0")
        XCTAssertEqual(model.status, .available("2.0.0"))
        XCTAssertEqual(model.unseenVersion, "2.0.0")

        // Idempotent assignment should not clear an existing unseen badge.
        model.receiveNotifications = true
        XCTAssertEqual(model.unseenVersion, "2.0.0")

        // Transient background network error preserves already-known update and unseen badge.
        let networkError = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        model.setBackgroundProbeForTesting(true)
        model.updaterDidNotFindUpdate(updater, error: networkError)
        XCTAssertEqual(model.status, .available("2.0.0"))
        XCTAssertEqual(model.unseenVersion, "2.0.0")

        // Manual check failure updates status to .unavailable and clears unseen badge.
        model.setBackgroundProbeForTesting(false)
        model.updaterDidNotFindUpdate(updater, error: networkError)
        XCTAssertEqual(model.status, .unavailable)
        XCTAssertNil(model.unseenVersion)

        // Turning off notifications during an in-flight background probe prevents stale status mutation.
        model.receiveNotifications = false
        model.setBackgroundProbeForTesting(true)
        model.updaterDidNotFindUpdate(updater, error: NSError(domain: SUSparkleErrorDomain, code: Int(SUError.noUpdateError.rawValue)))
        XCTAssertEqual(model.status, .unavailable)
    }
}
