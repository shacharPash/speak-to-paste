import XCTest
@testable import OpenSuperWhisper

final class UpdatePolicyTests: XCTestCase {
    private let busyStates = [
        AppActivity(recording: true),
        AppActivity(dictating: true),
        AppActivity(transcribing: true),
        AppActivity(recording: true, dictating: true, transcribing: true),
    ]

    func testPinnedVersionIsReadFromInstallScript() {
        let script = "#!/bin/bash\nset -euo pipefail\n\nAPP_NAME=\"Speak to Paste\"\nAPP_VERSION=\"0.1.0.3\"\nAPP_ZIP_URL=\"x\"\n"
        XCTAssertEqual(UpdatePolicy.pinnedVersion(inInstallScript: script), "0.1.0.3")
    }

    func testPinnedVersionMatchesTheRepositoryInstallScript() throws {
        let installScript = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("install.sh")
        guard let text = try? String(contentsOf: installScript, encoding: .utf8) else {
            throw XCTSkip("install.sh not found next to app/")
        }
        let version = try XCTUnwrap(UpdatePolicy.pinnedVersion(inInstallScript: text))
        XCTAssertFalse(UpdatePolicy.isNewer("0", than: version))
    }

    func testPinnedVersionRejectsAnythingElse() {
        XCTAssertNil(UpdatePolicy.pinnedVersion(inInstallScript: "<html>APP_VERSION=\"9.9\"\n"))
        XCTAssertNil(UpdatePolicy.pinnedVersion(inInstallScript: "#!/bin/bash\nAPP_VERSION=\"${X:-1.0}\"\n"))
        XCTAssertNil(UpdatePolicy.pinnedVersion(inInstallScript: "#!/bin/bash\n  APP_VERSION=\"1.0\"\n"))
        XCTAssertNil(UpdatePolicy.pinnedVersion(inInstallScript: "#!/bin/bash\nAPP_VERSION=\"1.0-beta\"\n"))
        XCTAssertNil(UpdatePolicy.pinnedVersion(inInstallScript: ""))
    }

    func testIsNewerComparesNumericallyPartByPart() {
        XCTAssertTrue(UpdatePolicy.isNewer("0.1.0.3", than: "0.1.0.2"))
        XCTAssertTrue(UpdatePolicy.isNewer("0.1.0.10", than: "0.1.0.9"))
        XCTAssertTrue(UpdatePolicy.isNewer("0.2", than: "0.1.0.9"))
        XCTAssertTrue(UpdatePolicy.isNewer("1.0", than: "0.99.99.99"))
        XCTAssertTrue(UpdatePolicy.isNewer("0.1.0.2", than: "0"))
        XCTAssertFalse(UpdatePolicy.isNewer("0.1.0.2", than: "0.1.0.2"))
        XCTAssertFalse(UpdatePolicy.isNewer("0.1.0.2", than: "0.1.0.3"))
        XCTAssertFalse(UpdatePolicy.isNewer("0.1.0.9", than: "0.1.0.10"))
    }

    func testMissingPartsCountAsZero() {
        XCTAssertFalse(UpdatePolicy.isNewer("0.1", than: "0.1.0.0"))
        XCTAssertFalse(UpdatePolicy.isNewer("0.1.0.0", than: "0.1"))
        XCTAssertTrue(UpdatePolicy.isNewer("0.1.0.1", than: "0.1"))
    }

    func testIdleOnlyWhenNothingRuns() {
        XCTAssertTrue(AppActivity.idle.isIdle)
        for busy in busyStates {
            XCTAssertFalse(busy.isIdle, "\(busy)")
        }
    }

    func testNotificationWaitsForIdleAndComesOncePerVersion() {
        for busy in busyStates {
            XCTAssertFalse(UpdatePolicy.shouldNotify(available: "0.1.0.3", notified: nil, activity: busy))
        }
        XCTAssertTrue(UpdatePolicy.shouldNotify(available: "0.1.0.3", notified: nil, activity: .idle))
        XCTAssertFalse(UpdatePolicy.shouldNotify(available: "0.1.0.3", notified: "0.1.0.3", activity: .idle))
        XCTAssertTrue(UpdatePolicy.shouldNotify(available: "0.1.0.4", notified: "0.1.0.3", activity: .idle))
        XCTAssertFalse(UpdatePolicy.shouldNotify(available: nil, notified: nil, activity: .idle))
    }

    func testUpdateStartsOnlyWhileIdleAndNotTwice() {
        XCTAssertTrue(UpdatePolicy.canStartUpdate(available: "0.1.0.3", updating: false, activity: .idle))
        XCTAssertFalse(UpdatePolicy.canStartUpdate(available: "0.1.0.3", updating: true, activity: .idle))
        XCTAssertFalse(UpdatePolicy.canStartUpdate(available: nil, updating: false, activity: .idle))
        for busy in busyStates {
            XCTAssertFalse(UpdatePolicy.canStartUpdate(available: "0.1.0.3", updating: false, activity: busy))
        }
    }

    func testQuitRequestWaitsForTheDictationToFinish() {
        var activity = AppActivity(recording: true, dictating: true)
        XCTAssertFalse(UpdatePolicy.shouldQuitForUpdate(requested: true, activity: activity))
        activity.recording = false
        activity.transcribing = true
        XCTAssertFalse(UpdatePolicy.shouldQuitForUpdate(requested: true, activity: activity))
        activity.transcribing = false
        XCTAssertFalse(UpdatePolicy.shouldQuitForUpdate(requested: true, activity: activity))
        activity.dictating = false
        XCTAssertTrue(UpdatePolicy.shouldQuitForUpdate(requested: true, activity: activity))
        XCTAssertFalse(UpdatePolicy.shouldQuitForUpdate(requested: false, activity: activity))
    }

    func testMenuTitleSaysWhenTheUpdateWaits() {
        XCTAssertEqual(UpdatePolicy.menuTitle(version: "0.1.0.3", updating: false, activity: .idle),
                       "Update to Speak to Paste 0.1.0.3…")
        XCTAssertEqual(UpdatePolicy.menuTitle(version: "0.1.0.3", updating: false, activity: AppActivity(recording: true)),
                       "Update to Speak to Paste 0.1.0.3 (after this dictation)")
        XCTAssertEqual(UpdatePolicy.menuTitle(version: "0.1.0.3", updating: true, activity: .idle),
                       "Updating Speak to Paste…")
    }
}
