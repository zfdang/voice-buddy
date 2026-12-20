import CoreFoundation
import XCTest
@testable import VoiceBuddyApp
@testable import VoiceBuddyCore

final class CursorContextCaptureTests: XCTestCase {
    func testPreferencesCursorContextDefaultsOffAndDecodesBackwardCompatibly() throws {
        let defaults = Preferences()
        XCTAssertFalse(defaults.cursorContextEnabled)

        let legacyJSON = Data(#"{"speechModel":"qwen-asr-0.6b","speechLanguage":"auto"}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(Preferences.self, from: legacyJSON)
        XCTAssertFalse(decodedLegacy.cursorContextEnabled)

        var enabledPrefs = Preferences()
        enabledPrefs.cursorContextEnabled = true
        let encoded = try JSONEncoder().encode(enabledPrefs)
        let decodedEnabled = try JSONDecoder().decode(Preferences.self, from: encoded)
        XCTAssertTrue(decodedEnabled.cursorContextEnabled)
    }

    func testSliceAroundCursorHandlesSelectionAndLimits() {
        let text = "Hello VoiceBuddy team, please review CursorContextCapture before merging PR #42."
        let ns = text as NSString
        let targetRange = ns.range(of: "CursorContextCapture")
        let cfRange = CFRange(location: targetRange.location, length: targetRange.length)

        let slice = ASRContextComposer.sliceAroundCursor(
            text: text,
            selectedUTF16Range: cfRange,
            beforeLimit: 20,
            selectedLimit: 120,
            afterLimit: 18
        )

        XCTAssertEqual(slice.before, "team, please review")
        XCTAssertEqual(slice.selected, "CursorContextCapture")
        XCTAssertEqual(slice.after, "before merging PR")
    }

    func testSliceAroundCursorRespectsEmojiAndSurrogatePairs() {
        let text = "前文🚀🎉VoiceBuddy后文✨"
        let ns = text as NSString
        // Place caret in the middle of the first emoji's surrogate pair (offset 3).
        let slice = ASRContextComposer.sliceAroundCursor(
            text: text,
            selectedUTF16Range: CFRange(location: 3, length: 0),
            beforeLimit: 10,
            selectedLimit: 10,
            afterLimit: 20
        )

        XCTAssertNotNil(slice.before)
        XCTAssertNotNil(slice.after)
        XCTAssertTrue(slice.after?.contains("VoiceBuddy") ?? false)
    }

    func testSliceAroundCursorFallsBackToTailWhenRangeIsNil() {
        let text = "line1\n\n   line2   VoiceBuddy"
        let slice = ASRContextComposer.sliceAroundCursor(
            text: text,
            selectedUTF16Range: nil,
            beforeLimit: 18
        )
        XCTAssertEqual(slice.before, "line2 VoiceBuddy")
        XCTAssertNil(slice.selected)
        XCTAssertNil(slice.after)
    }

    func testSliceAroundCursorClampsOutOfBoundsRange() {
        let text = "short"
        let slice = ASRContextComposer.sliceAroundCursor(
            text: text,
            selectedUTF16Range: CFRange(location: 999, length: 50)
        )
        XCTAssertEqual(slice.before, "short")
        XCTAssertNil(slice.selected)
        XCTAssertNil(slice.after)
    }

    func testComposeCombinesDeveloperAndCursorContextWithinBudget() {
        let snapshot = CursorContextSnapshot(
            appName: "Xcode",
            windowTitle: "CursorContextCapture.swift — voice-buddy",
            textBeforeCursor: "We are integrating Qwen3-ASR with ",
            selectedText: "TargetAccessibility",
            textAfterCursor: " on macOS.",
            windowVisibleText: nil,
            elapsedMs: 12,
            source: .focusedInput
        )

        XCTAssertNil(ASRContextComposer.compose(developerContext: nil, cursorSnapshot: nil))

        let devOnly = ASRContextComposer.compose(developerContext: "GitHub, Swift", cursorSnapshot: nil)
        XCTAssertEqual(devOnly, "GitHub, Swift")

        let cursorOnly = ASRContextComposer.compose(developerContext: nil, cursorSnapshot: snapshot)
        XCTAssertEqual(
            cursorOnly,
            "CursorContextCapture.swift — voice-buddy\nWe are integrating Qwen3-ASR with TargetAccessibility on macOS."
        )

        let combined = ASRContextComposer.compose(developerContext: "GitHub, Swift", cursorSnapshot: snapshot)
        XCTAssertEqual(
            combined,
            "GitHub, Swift\nCursorContextCapture.swift — voice-buddy\nWe are integrating Qwen3-ASR with TargetAccessibility on macOS."
        )

        let truncated = ASRContextComposer.compose(developerContext: nil, cursorSnapshot: snapshot, maxCursorChars: 30)
        XCTAssertNotNil(truncated)
        XCTAssertLessThanOrEqual(truncated!.count, 30)
        XCTAssertTrue(truncated!.hasSuffix("on macOS."))
    }

    func testComposeHandlesWindowFallbackAndIgnoresNoneSource() {
        let fallback = CursorContextSnapshot(
            appName: "Terminal",
            windowTitle: "zsh",
            textBeforeCursor: nil,
            selectedText: nil,
            textAfterCursor: nil,
            windowVisibleText: "swift test --filter CursorContextCaptureTests",
            elapsedMs: 25,
            source: .windowFallback
        )
        XCTAssertEqual(
            ASRContextComposer.compose(developerContext: nil, cursorSnapshot: fallback),
            "zsh\nswift test --filter CursorContextCaptureTests"
        )

        let empty = CursorContextSnapshot(
            appName: "App",
            windowTitle: "Ignored",
            textBeforeCursor: "Ignored",
            selectedText: nil,
            textAfterCursor: nil,
            windowVisibleText: nil,
            elapsedMs: 1,
            source: .none
        )
        XCTAssertNil(ASRContextComposer.compose(developerContext: nil, cursorSnapshot: empty))
    }

    func testExtractContextualStringsDeduplicatesAndExtractsIdentifiers() {
        let context = """
        GitHub, SwiftUI, Next.js
        Reviewing CursorContextCapture.swift with Qwen3-ASR and TargetAccessibility in 语音识别模块
        """
        let terms = ASRContextComposer.extractContextualStrings(from: context, maxTerms: 16)
        XCTAssertTrue(terms.contains("GitHub"))
        XCTAssertTrue(terms.contains("SwiftUI"))
        XCTAssertTrue(terms.contains("Next.js"))
        XCTAssertTrue(terms.contains("CursorContextCapture.swift"))
        XCTAssertTrue(terms.contains("Qwen3-ASR"))
        XCTAssertTrue(terms.contains("TargetAccessibility"))
        XCTAssertEqual(Set(terms).count, terms.count)
        XCTAssertLessThanOrEqual(terms.count, 16)

        XCTAssertTrue(ASRContextComposer.extractContextualStrings(from: nil).isEmpty)
        XCTAssertTrue(ASRContextComposer.extractContextualStrings(from: "   \n ").isEmpty)
    }

    func testCaptureWithZeroPIDReturnsNilSafely() {
        let result = CursorContextCapture.capture(pid: 0, appName: "", focusedElement: nil)
        XCTAssertNil(result)
    }

    func testLocalizationContainsCursorContextStrings() {
        XCTAssertEqual(
            AppLocalizer.string("Cursor Context Capture", interfaceLanguage: "zh"),
            "光标上下文采集"
        )
        XCTAssertEqual(
            AppLocalizer.string("Cursor Context Capture", interfaceLanguage: "en"),
            "Cursor Context Capture"
        )
    }
}
