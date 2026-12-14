import AppKit
import XCTest
@testable import OpenSuperWhisper

final class ClipboardBehaviorTests: XCTestCase {
    private var pasteboard: NSPasteboard!

    override func setUp() {
        super.setUp()
        pasteboard = NSPasteboard.withUniqueName()
    }

    override func tearDown() {
        pasteboard.releaseGlobally()
        pasteboard = nil
        super.tearDown()
    }

    func testInsertTextRestoresPreviousClipboardByDefault() {
        pasteboard.clearContents()
        pasteboard.setString("original clipboard", forType: .string)

        var pastedText: String?
        var pasteCount = 0
        var waitCount = 0

        ClipboardUtil.insertText(
            "transcribed text",
            keepInClipboard: false,
            pasteboard: pasteboard,
            paste: {
                pasteCount += 1
                pastedText = self.pasteboard.string(forType: .string)
            },
            waitBeforeRestore: {
                waitCount += 1
            }
        )

        XCTAssertEqual(pasteCount, 1)
        XCTAssertEqual(waitCount, 1)
        XCTAssertEqual(pastedText, "transcribed text")
        XCTAssertEqual(pasteboard.string(forType: .string), "original clipboard")
    }

    func testInsertTextKeepsTranscriptionInClipboardWhenEnabled() {
        pasteboard.clearContents()
        pasteboard.setString("original clipboard", forType: .string)

        var pasteCount = 0
        var waitCount = 0

        ClipboardUtil.insertText(
            "שלום עולם",
            keepInClipboard: true,
            pasteboard: pasteboard,
            paste: {
                pasteCount += 1
            },
            waitBeforeRestore: {
                waitCount += 1
            }
        )

        XCTAssertEqual(pasteCount, 1)
        XCTAssertEqual(waitCount, 0)
        XCTAssertEqual(pasteboard.string(forType: .string), "שלום עולם")
    }

    func testInsertTextIgnoresEmptyText() {
        pasteboard.clearContents()
        pasteboard.setString("original clipboard", forType: .string)

        var pasteCount = 0
        var waitCount = 0

        ClipboardUtil.insertText(
            "",
            keepInClipboard: true,
            pasteboard: pasteboard,
            paste: {
                pasteCount += 1
            },
            waitBeforeRestore: {
                waitCount += 1
            }
        )

        XCTAssertEqual(pasteCount, 0)
        XCTAssertEqual(waitCount, 0)
        XCTAssertEqual(pasteboard.string(forType: .string), "original clipboard")
    }

    func testCopyToClipboardWritesTextAndIgnoresEmpty() {
        ClipboardUtil.copyToClipboard("hello world", pasteboard: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "hello world")

        ClipboardUtil.copyToClipboard("", pasteboard: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "hello world")
    }

    func testAlwaysCopyPreferenceDefaultsToFalseAndPersists() {
        let key = "alwaysCopyToClipboard"
        let originalValue = UserDefaults.standard.object(forKey: key)
        defer {
            if let originalValue {
                UserDefaults.standard.set(originalValue, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertFalse(AppPreferences.shared.alwaysCopyToClipboard)

        AppPreferences.shared.alwaysCopyToClipboard = true
        XCTAssertTrue(AppPreferences.shared.alwaysCopyToClipboard)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: key))

        AppPreferences.shared.alwaysCopyToClipboard = false
        XCTAssertFalse(AppPreferences.shared.alwaysCopyToClipboard)
    }
}
