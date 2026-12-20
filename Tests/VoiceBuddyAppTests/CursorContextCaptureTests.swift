import CoreFoundation
import XCTest
@testable import VoiceBuddyApp
@testable import VoiceBuddyCore

final class CursorContextCaptureTests: XCTestCase {
    private func assertNoOrphanedSurrogates(_ value: String?, file: StaticString = #filePath, line: UInt = #line) {
        guard let value else { return }
        let units = Array(value.utf16)
        var i = 0
        while i < units.count {
            let unit = units[i]
            if (0xD800...0xDBFF).contains(unit) {
                XCTAssertTrue(
                    i + 1 < units.count && (0xDC00...0xDFFF).contains(units[i + 1]),
                    "Orphaned high surrogate at UTF-16 index \(i)",
                    file: file,
                    line: line
                )
                i += 2
            } else if (0xDC00...0xDFFF).contains(unit) {
                XCTFail("Orphaned low surrogate at UTF-16 index \(i)", file: file, line: line)
                i += 1
            } else {
                i += 1
            }
        }
    }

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
        // Place caret in the middle of the first emoji's surrogate pair (offset 3).
        let slice = ASRContextComposer.sliceAroundCursor(
            text: text,
            selectedUTF16Range: CFRange(location: 3, length: 0),
            beforeLimit: 10,
            selectedLimit: 10,
            afterLimit: 20
        )

        assertNoOrphanedSurrogates(slice.before)
        assertNoOrphanedSurrogates(slice.selected)
        assertNoOrphanedSurrogates(slice.after)
        XCTAssertEqual(slice.before, "前文")
        XCTAssertEqual(slice.after, "🚀🎉VoiceBuddy后文✨")

        // Also test truncation landing mid-surrogate at window edges.
        let edgeSlice = ASRContextComposer.sliceAroundCursor(
            text: "A🚀B🎉C",
            selectedUTF16Range: CFRange(location: 3, length: 1),
            beforeLimit: 2,
            selectedLimit: 1,
            afterLimit: 2
        )
        assertNoOrphanedSurrogates(edgeSlice.before)
        assertNoOrphanedSurrogates(edgeSlice.selected)
        assertNoOrphanedSurrogates(edgeSlice.after)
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

        // When body exceeds maxCursorChars, title is omitted cleanly instead of half-truncated.
        let truncated = ASRContextComposer.compose(developerContext: nil, cursorSnapshot: snapshot, maxCursorChars: 30)
        XCTAssertNotNil(truncated)
        XCTAssertLessThanOrEqual(truncated!.count, 30)
        XCTAssertTrue(truncated!.hasSuffix("on macOS."))
        XCTAssertFalse(truncated!.contains("CursorContextCapture.swift"))
    }

    func testComposeForModelSeparatesAppleSpeechFromDeveloperVocabulary() {
        let snapshot = CursorContextSnapshot(
            appName: "Notes",
            windowTitle: "Meeting Notes",
            textBeforeCursor: "Discussing Zhengfa and ",
            selectedText: "VoiceBuddyCore",
            textAfterCursor: nil,
            windowVisibleText: nil,
            elapsedMs: 5,
            source: .focusedInput
        )

        // Apple Speech must receive cursor context without being crowded out by 120 Qwen3-ASR dev terms.
        let appleCtx = ASRContextComposer.composeForModel(
            speechModel: "apple-speech",
            developerContextEnabled: true,
            cursorSnapshot: snapshot
        )
        XCTAssertEqual(appleCtx, "Meeting Notes\nDiscussing Zhengfa and VoiceBuddyCore")
        let appleTerms = ASRContextComposer.extractContextualStrings(from: appleCtx, maxTerms: 64)
        XCTAssertTrue(appleTerms.contains("Zhengfa"))
        XCTAssertTrue(appleTerms.contains("VoiceBuddyCore"))
        XCTAssertFalse(appleTerms.contains("Dependabot"))

        // Qwen3-ASR combines both developer vocabulary and cursor context.
        let qwenCtx = ASRContextComposer.composeForModel(
            speechModel: "qwen-asr-0.6b",
            developerContextEnabled: true,
            cursorSnapshot: snapshot
        )
        XCTAssertTrue(qwenCtx?.contains("GitHub") ?? false)
        XCTAssertTrue(qwenCtx?.contains("VoiceBuddyCore") ?? false)

        // Engines without text-context support receive nil.
        XCTAssertNil(ASRContextComposer.composeForModel(
            speechModel: "whisper-large-v3-turbo",
            developerContextEnabled: true,
            cursorSnapshot: snapshot
        ))
        XCTAssertNil(ASRContextComposer.composeForModel(
            speechModel: "sensevoice-small",
            developerContextEnabled: true,
            cursorSnapshot: snapshot
        ))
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

    func testAwaitWithTimeoutReturnsNilWhenTaskStalls() async {
        let slowTask = Task<CursorContextSnapshot?, Never> {
            try? await Task.sleep(nanoseconds: 500_000_000)
            return CursorContextSnapshot(
                appName: "SlowApp",
                windowTitle: "Slow",
                textBeforeCursor: "late",
                selectedText: nil,
                textAfterCursor: nil,
                windowVisibleText: nil,
                elapsedMs: 500,
                source: .focusedInput
            )
        }
        let result = await CursorContextCapture.awaitWithTimeout(slowTask, timeoutSeconds: 0.04)
        XCTAssertNil(result)
        slowTask.cancel()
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
