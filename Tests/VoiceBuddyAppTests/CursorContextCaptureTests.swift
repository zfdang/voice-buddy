import CoreFoundation
import ApplicationServices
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

    func testOnlySupportedModelsCanStartCursorCapture() {
        for model in ["qwen-asr-0.6b", "qwen-asr-1.7b", "apple-speech"] {
            XCTAssertTrue(ASRContextComposer.supportsCursorContext(model))
        }
        for model in ["cohere-transcribe-2-nano", "cohere-transcribe-2-2b", "whisper-large-v3-turbo", "sensevoice-small", "unknown-qwen-asr"] {
            XCTAssertFalse(ASRContextComposer.supportsCursorContext(model))
        }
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
        XCTAssertNil(ASRContextComposer.composeForModel(
            speechModel: "cohere-transcribe-2-nano",
            developerContextEnabled: true,
            cursorSnapshot: snapshot
        ))
        XCTAssertNil(ASRContextComposer.composeForModel(
            speechModel: "cohere-transcribe-2-2b",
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

    func testExtractContextualStringsHandlesLongChineseProperNouns() {
        // Delimited long Chinese proper nouns (<= 32 chars) are preserved intact by the phrase pass.
        let delimited = "中科院自动化研究所\n北京航空航天大学计算机学院, 阿里云通义实验室"
        let delimitedTerms = ASRContextComposer.extractContextualStrings(from: delimited, maxTerms: 16)
        XCTAssertTrue(delimitedTerms.contains("中科院自动化研究所"))
        XCTAssertTrue(delimitedTerms.contains("北京航空航天大学计算机学院"))
        XCTAssertTrue(delimitedTerms.contains("阿里云通义实验室"))

        // Unpunctuated long Chinese text (> 32 chars) falls back to bounded CJK chunks without crashing.
        let unpunctuated = "今天在清华大学交叉信息研究院与上海人工智能实验室讨论端侧语音识别准确率优化方案"
        let chunkedTerms = ASRContextComposer.extractContextualStrings(from: unpunctuated, maxTerms: 16)
        XCTAssertFalse(chunkedTerms.isEmpty)
        XCTAssertTrue(chunkedTerms.allSatisfy { $0.count >= 2 && $0.count <= 8 })
    }

    func testPrivacyGateRejectsUnknownHiddenAndProtectedFields() throws {
        XCTAssertNil(try CursorContextCapture.safeRole { _ in nil })
        for (key, value) in ["AXSubrole": "AXSecureTextField", "AXProtectedContent": true,
                             "AXHidden": true, "AXPlaceholderValue": "密码"] as [String: Any] {
            let fields: [String: Any] = ["AXRole": "AXTextField", key: value]
            XCTAssertNil(try CursorContextCapture.safeRole { fields[$0] as CFTypeRef? })
        }
        XCTAssertThrowsError(try CursorContextCapture.safeRole { key in
            if key == "AXRole" { return "AXTextField" as CFString }
            throw CursorContextCapture.ReadFailure.unavailable
        })
        XCTAssertEqual(try CursorContextCapture.safeRole {
            $0 == "AXRole" ? "AXTextField" as CFString : nil
        }, "AXTextField")
        XCTAssertFalse(CursorContextCapture.mayUseWindow(role: "AXTextField"))
        XCTAssertFalse(CursorContextCapture.mayUseWindow(role: "AXTextArea"))
        XCTAssertTrue(CursorContextCapture.mayUseWindow(role: "AXWebArea"))
    }

    func testLargeSelectionReadsOnlyBothEdges() throws {
        var reads: [CFRange] = []
        let result = try CursorContextCapture.boundedSlice(
            count: 1_000_000, selection: CFRange(location: 500, length: 900_000)
        ) { range in
            reads.append(range)
            return String(repeating: reads.count == 1 ? "a" : "b", count: range.length)
        }
        XCTAssertEqual(reads.map(\.length), [412, 132])
        XCTAssertEqual(result?.before?.count, 260)
        XCTAssertEqual(result?.selected?.count, 120)
        XCTAssertEqual(result?.after, String(repeating: "b", count: 100))
    }

    func testEmptyAndMalformedRangesDoNotReadText() throws {
        for count in [0, 100] {
            let result = try CursorContextCapture.boundedSlice(
                count: count, selection: CFRange(location: 1, length: Int.max)
            ) { _ in XCTFail("Unexpected text access"); return "" }
            XCTAssertNil(result)
        }
    }

    func testIPCUsesRemainingBudget() throws {
        XCTAssertThrowsError(try CursorContextCapture.ipcTimeout(remaining: 0))
        XCTAssertEqual(try CursorContextCapture.ipcTimeout(remaining: 0.02), 0.02)
        XCTAssertEqual(try CursorContextCapture.ipcTimeout(remaining: 1), 0.08)
    }

    func testCaptureWithZeroPIDReturnsNilSafely() {
        let result = CursorContextCapture.capture(pid: 0, appName: "")
        XCTAssertNil(result)
    }

    func testAwaitWithTimeoutReturnsNilPromptlyWhenTaskStalls() async {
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
        let start = CFAbsoluteTimeGetCurrent()
        let result = await CursorContextCapture.awaitWithTimeout(slowTask, timeoutSeconds: 0.04)
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        XCTAssertNil(result)
        XCTAssertLessThan(elapsed, 0.20, "awaitWithTimeout must return promptly on timeout instead of waiting for stalled task")
        XCTAssertTrue(slowTask.isCancelled)
    }

    func testCancelledWaitCancelsCapture() async {
        let capture = Task<CursorContextSnapshot?, Never> {
            try? await Task.sleep(for: .seconds(5))
            return nil
        }
        let waiter = Task { await CursorContextCapture.awaitWithTimeout(capture, timeoutSeconds: 5) }
        waiter.cancel()
        let result = await waiter.value
        XCTAssertNil(result)
        XCTAssertTrue(capture.isCancelled)
    }

    func testAwaitWithTimeoutReturnsSnapshotWhenTaskCompletesInTime() async {
        let expected = CursorContextSnapshot(
            appName: "Xcode",
            windowTitle: "Editor",
            textBeforeCursor: "swift",
            selectedText: nil,
            textAfterCursor: nil,
            windowVisibleText: nil,
            elapsedMs: 3,
            source: .focusedInput
        )
        let fastTask = Task<CursorContextSnapshot?, Never> {
            return expected
        }
        _ = await fastTask.value
        for _ in 0..<500 {
            let result = await CursorContextCapture.awaitWithTimeout(fastTask, timeoutSeconds: 1)
            XCTAssertEqual(result, expected)
        }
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
