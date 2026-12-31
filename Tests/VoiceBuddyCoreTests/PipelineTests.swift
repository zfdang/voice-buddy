import XCTest
@testable import VoiceBuddyCore

private struct Detector: SpeechDetector { let value: Bool; func containsSpeech(_ samples: [Float]) async throws -> Bool { value } }
private struct ASR: TranscriptionEngine { let text: String; func transcribe(samples: [Float], language: String) async throws -> String { text } }
private struct Editor: TextRefinementEngine { let text: String; func refine(_ text: String, mode: Refinement) async throws -> String { self.text } }

private final class PipelineEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [PipelineEvent] = []
    func append(_ event: PipelineEvent) { lock.lock(); defer { lock.unlock() }; storage.append(event) }
    var events: [PipelineEvent] { lock.lock(); defer { lock.unlock() }; return storage }
}

final class PipelineTests: XCTestCase {
    func testNormalizedNumbersPassRefinementWithoutLosingOriginal() async throws {
        for (spoken, written) in [("百分之三十", "30%"), ("一千二百三十四", "1234"),
                                  ("三点五度", "3.5度"), ("二零二六年", "2026年")] {
            let pipeline = Pipeline(detector: Detector(value: true), transcription: ASR(text: spoken),
                                    refinement: Editor(text: written))
            let output = try await pipeline.run(samples: [1], language: "zh", mode: .balanced)
            XCTAssertEqual(output.original, spoken)
            XCTAssertEqual(output.result, written)
            XCTAssertTrue(TextCleanup.looksSafe(written + "。", original: spoken))
            XCTAssertFalse(TextCleanup.looksSafe("unrelated", original: spoken))
        }
        XCTAssertFalse(TextCleanup.looksSafe("20%", original: "百分之三十"))
    }

    func testFnHoldAndChord() {
        var fn = FnKeyGesture()
        XCTAssertEqual(fn.fnChanged(down: true, holdToTalk: true), .press)
        XCTAssertEqual(fn.fnChanged(down: true, holdToTalk: true), .none)
        XCTAssertEqual(fn.fnChanged(down: false, holdToTalk: true), .release)
        XCTAssertEqual(fn.fnChanged(down: true, holdToTalk: true), .press)
        XCTAssertEqual(fn.otherKeyPressed(), .cancel)
        XCTAssertEqual(fn.fnChanged(down: false, holdToTalk: true), .none)
    }
    func testFnToggleAndChord() {
        var fn = FnKeyGesture()
        XCTAssertEqual(fn.fnChanged(down: true, holdToTalk: false), .none)
        XCTAssertEqual(fn.fnChanged(down: false, holdToTalk: false), .tap)
        XCTAssertEqual(fn.fnChanged(down: true, holdToTalk: false), .none)
        XCTAssertEqual(fn.otherKeyPressed(), .none)
        XCTAssertEqual(fn.fnChanged(down: false, holdToTalk: false), .none)
    }
    func testFnPreferenceCompatibility() throws {
        let legacy = try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8))
        XCTAssertFalse(legacy.useFnKey)
        var value = legacy; value.useFnKey = true
        XCTAssertTrue(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(value)).useFnKey)
    }
    func testFnFlagsTransitionsDoNotRequireSpecificKeyCode() {
        var fn = FnKeyGesture()
        XCTAssertEqual(fn.flagsChanged(fnDown: true, otherModifierChanged: true, otherModifiersHeld: false, holdToTalk: true), .press)
        XCTAssertEqual(fn.flagsChanged(fnDown: false, otherModifierChanged: true, otherModifiersHeld: false, holdToTalk: true), .release)
    }
    func testFnFlagsWithExistingModifierDoNotTrigger() {
        var fn = FnKeyGesture()
        XCTAssertEqual(fn.flagsChanged(fnDown: true, otherModifierChanged: true, otherModifiersHeld: true, holdToTalk: true), .none)
        XCTAssertEqual(fn.flagsChanged(fnDown: false, otherModifierChanged: true, otherModifiersHeld: true, holdToTalk: true), .none)
    }
    func testFnRepeatedFlagsAndModifierChord() {
        var fn = FnKeyGesture()
        XCTAssertEqual(fn.flagsChanged(fnDown: true, otherModifierChanged: false, otherModifiersHeld: false, holdToTalk: true), .press)
        XCTAssertEqual(fn.flagsChanged(fnDown: true, otherModifierChanged: false, otherModifiersHeld: false, holdToTalk: true), .none)
        XCTAssertEqual(fn.flagsChanged(fnDown: true, otherModifierChanged: true, otherModifiersHeld: true, holdToTalk: true), .cancel)
        XCTAssertEqual(fn.flagsChanged(fnDown: false, otherModifierChanged: false, otherModifiersHeld: false, holdToTalk: true), .none)
    }
    func testPipelineEmitsStagesAndFailureWithoutContent() async {
        let events = PipelineEvents()
        let pipeline = Pipeline(detector: Detector(value: true), transcription: FailingASR(), refinement: Editor(text: "")) { events.append($0) }
        do { _ = try await pipeline.run(samples: [1], language: "auto", mode: .light); XCTFail("Expected failure") }
        catch { }
        XCTAssertEqual(events.events, [.detectionStarted, .detectionCompleted, .transcriptionStarted, .transcriptionFailed])
    }
    func testSilenceRejected() async throws {
        let pipeline = Pipeline(detector: Detector(value: false), transcription: ASR(text: "x"), refinement: Editor(text: "y"))
        do { _ = try await pipeline.run(samples: [0], language: "auto", mode: .light); XCTFail("Expected silence") }
        catch { XCTAssertEqual(error as? VoiceBuddyError, .noSpeech) }
    }
    func testOriginalAndLight() async throws {
        let p = Pipeline(detector: Detector(value: true), transcription: ASR(text: "  hello   world  "), refinement: Editor(text: "edited"))
        let raw = try await p.run(samples: [1], language: "en", mode: .original)
        let light = try await p.run(samples: [1], language: "en", mode: .light)
        XCTAssertEqual(raw.result, "  hello   world  "); XCTAssertEqual(light.result, "hello world")
    }
    func testRefinementAndEmptyResponse() async throws {
        let p = Pipeline(detector: Detector(value: true), transcription: ASR(text: "hello"), refinement: Editor(text: "rewritten"))
        let value = try await p.run(samples: [1], language: "en", mode: .rewrite)
        XCTAssertEqual(value.original, "hello"); XCTAssertEqual(value.result, "rewritten")
        let empty = Pipeline(detector: Detector(value: true), transcription: ASR(text: "hello"), refinement: Editor(text: ""))
        do { _ = try await empty.run(samples: [1], language: "auto", mode: .moderate); XCTFail("Expected error") } catch { XCTAssertEqual((error as? RefinementFailure)?.original, "hello") }
    }
    func testFiveRefinementLevelsAndLegacyPreference() async throws {
        XCTAssertEqual(Refinement.allCases, [.original, .light, .balanced, .moderate, .rewrite])
        XCTAssertNil(RefinementPrompts.prompt(for: .original))
        let prompts = Refinement.allCases.dropFirst().compactMap { RefinementPrompts.prompt(for: $0) }
        XCTAssertEqual(Set(prompts).count, 3)
        let legacy = try JSONDecoder().decode(Preferences.self, from: Data(#"{"refinement":"moderate"}"#.utf8))
        XCTAssertEqual(legacy.refinement, .moderate)
        XCTAssertEqual(RefinementPrompts.prompt(for: legacy.refinement), RefinementPrompts.level2DeepOptimization)
        for mode in Refinement.allCases {
            var settings = Preferences(); settings.refinement = mode
            XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(settings)).refinement, mode)
        }
        let pipeline = Pipeline(detector: Detector(value: true), transcription: ASR(text: "hello"), refinement: Editor(text: "edited"))
        let result = try await pipeline.run(samples: [1], language: "en", mode: .balanced)
        XCTAssertEqual(result.result, "edited")
    }
    func testPreferencesRoundTrip() throws {
        var settings = Preferences(); settings.speechLanguage = "zh"; settings.refinement = .rewrite
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(settings)), settings)
    }
}

private struct FailingASR: TranscriptionEngine {
    func transcribe(samples: [Float], language: String) async throws -> String { throw VoiceBuddyError.modelUnavailable("ASR") }
}
private struct FailingEditor: TextRefinementEngine {
    func refine(_ text: String, mode: Refinement) async throws -> String { throw VoiceBuddyError.modelUnavailable("editor") }
}
extension PipelineTests {
    func testModelFailurePreservesOriginal() async throws {
        let p = Pipeline(detector: Detector(value: true), transcription: ASR(text: "important words"), refinement: FailingEditor())
        do { _ = try await p.run(samples: [1], language: "en", mode: .moderate); XCTFail("Expected failure") }
        catch let failure as RefinementFailure { XCTAssertEqual(failure.original, "important words") }
    }
    func testEmptySamplesNeverRunASR() async throws {
        let p = Pipeline(detector: Detector(value: true), transcription: FailingASR(), refinement: Editor(text: ""))
        do { _ = try await p.run(samples: [], language: "en", mode: .light); XCTFail("Expected failure") }
        catch { XCTAssertEqual(error as? VoiceBuddyError, .noSpeech) }
    }
    func testASRErrorIsNotPretendSuccess() async throws {
        let p = Pipeline(detector: Detector(value: true), transcription: FailingASR(), refinement: Editor(text: ""))
        do { _ = try await p.run(samples: [1], language: "en", mode: .original); XCTFail("Expected failure") }
        catch { XCTAssertEqual(error as? VoiceBuddyError, .modelUnavailable("ASR")) }
    }
}

private actor SpyASR: TranscriptionEngine {
    private(set) var language = ""
    func transcribe(samples: [Float], language: String) async throws -> String { self.language = language; return "你好  world" }
}
private actor SpyEditor: TextRefinementEngine {
    private(set) var calls = 0
    func refine(_ text: String, mode: Refinement) async throws -> String { calls += 1; return text }
}
extension PipelineTests {
    func testLanguagePropagatesAndOriginalDoesNotCallEditor() async throws {
        let asr = SpyASR(); let editor = SpyEditor()
        let pipeline = Pipeline(detector: Detector(value: true), transcription: asr, refinement: editor)
        _ = try await pipeline.run(samples: [0.5], language: "French", mode: .original)
        let language = await asr.language; let calls = await editor.calls
        XCTAssertEqual(language, "French"); XCTAssertEqual(calls, 0)
    }
    func testLightPreservesWordsAndNewlines() {
        XCTAssertEqual(TextCleanup.light("  你好  world\nnext  line \n"), "你好 world\nnext line")
    }
    func testEmptyTranscriptCannotProceed() async throws {
        let p = Pipeline(detector: Detector(value: true), transcription: ASR(text: "  \n "), refinement: Editor(text: "unexpected"))
        do { _ = try await p.run(samples: [1], language: "auto", mode: .moderate); XCTFail("Expected failure") }
        catch { XCTAssertEqual(error as? VoiceBuddyError, .emptyTranscript) }
    }
}

extension PipelineTests {
    func testRejectsModelPlaceholderOrLostNumbers() {
        XCTAssertFalse(TextCleanup.looksSafe("<think>reasoning</think>", original: "明天下午三点开会"))
        XCTAssertFalse(TextCleanup.looksSafe("corrected text here", original: "明天下午三点开会"))
        XCTAssertFalse(TextCleanup.looksSafe("I am ready to help", original: "帮我整理这一段"))
        XCTAssertFalse(TextCleanup.looksSafe("As an AI, here is the text", original: "明天下午三点开会"))
        XCTAssertTrue(TextCleanup.looksSafe("明天下午三点开会。", original: "明天下午三点开会"))
        XCTAssertTrue(TextCleanup.looksSafe("将本地改动推送至远程并开一个PR。", original: "把本地的改动推送到远程去，然后开一个PR。"))
        let longOriginal = "在今天的技术讨论会中，我们针对双仓库架构和应用内文本注入的稳定性进行了深度分析与重构，确保未来的发布版本具备高可靠性与用户信任。"
        let truncated = "在今天的技术讨论会中"
        XCTAssertFalse(TextCleanup.looksSafe(truncated, original: longOriginal))
    }
    func testLightRemovesFillersAndPreservesSelfCorrection() {
        let input = "明天，啊不，周五跟小王讨论预算，嗯，大概十万"
        let output = TextCleanup.light(input)
        XCTAssertEqual(output, "明天，啊不，周五跟小王讨论预算，大概100000")
        XCTAssertEqual(TextCleanup.light("嗯，今天天气真好"), "今天天气真好")
    }
    func testRuleOnlyModesAndConservativeEnglishCleanup() async throws {
        XCTAssertFalse(Refinement.original.needsModel)
        XCTAssertFalse(Refinement.light.needsModel)
        XCTAssertNil(RefinementPrompts.prompt(for: .light))
        XCTAssertTrue(Refinement.balanced.needsModel)
        XCTAssertEqual(TextCleanup.light("Um, send it, uh, tomorrow."), "send it, tomorrow.")
        for text in ["Well, I like that.", "那个按钮不要删", "啊不，是两点", "嗯", "https://example.com/a_b?x=1", "I paid 1,000.50 dollars."] {
            XCTAssertEqual(TextCleanup.light(text), text)
        }
        let raw = "  hello   world\n"
        let pipeline = Pipeline(detector: Detector(value: true), transcription: ASR(text: raw), refinement: Editor(text: ""))
        let original = try await pipeline.run(samples: [1], language: "en", mode: .original)
        XCTAssertEqual(original.result, raw)
        let light = try await pipeline.run(samples: [1], language: "en", mode: .light)
        XCTAssertEqual(light.result, "hello world")
        XCTAssertEqual(light.original, raw)
    }
    func testPreferencesDefaults() {
        let prefs = Preferences()
        XCTAssertEqual(prefs.interfaceLanguage, "system")
        XCTAssertEqual(prefs.speechLanguage, "auto")
        XCTAssertEqual(prefs.speechModel, "qwen-asr-0.6b")
        XCTAssertEqual(prefs.refinement, .light)
        XCTAssertTrue(prefs.sounds)
        XCTAssertTrue(prefs.autoInsert)
        XCTAssertEqual(prefs.shortcutKeyCode, 49)
        XCTAssertEqual(prefs.shortcutModifiers, 6144)
    }
    func testLegacySpeechModelMigration() throws {
        let json = #"{"speechModel": "mlx-community/Qwen3-ASR-0.6B-8bit"}"#.data(using: .utf8)!
        let prefs = try JSONDecoder().decode(Preferences.self, from: json)
        XCTAssertEqual(prefs.speechModel, "qwen-asr-0.6b")

        let json17 = #"{"speechModel": "mlx-community/Qwen3-ASR-1.7B-8bit"}"#.data(using: .utf8)!
        let prefs17 = try JSONDecoder().decode(Preferences.self, from: json17)
        XCTAssertEqual(prefs17.speechModel, "qwen-asr-1.7b")

        let jsonWhisper = #"{"speechModel": "whisper-large-v3-turbo"}"#.data(using: .utf8)!
        let prefsWhisper = try JSONDecoder().decode(Preferences.self, from: jsonWhisper)
        XCTAssertEqual(prefsWhisper.speechModel, "whisper-large-v3-turbo")

        let jsonSenseVoice = #"{"speechModel": "sensevoice-small"}"#.data(using: .utf8)!
        let prefsSenseVoice = try JSONDecoder().decode(Preferences.self, from: jsonSenseVoice)
        XCTAssertEqual(prefsSenseVoice.speechModel, "sensevoice-small")

        let jsonApple = #"{"speechModel": "apple-speech"}"#.data(using: .utf8)!
        let prefsApple = try JSONDecoder().decode(Preferences.self, from: jsonApple)
        XCTAssertEqual(prefsApple.speechModel, "apple-speech")

        let jsonCohereNano = #"{"speechModel": "cohere-transcribe-2-nano"}"#.data(using: .utf8)!
        let prefsCohereNano = try JSONDecoder().decode(Preferences.self, from: jsonCohereNano)
        XCTAssertEqual(prefsCohereNano.speechModel, "cohere-transcribe-2-nano")

        let jsonCohere2B = #"{"speechModel": "cohere-transcribe-2-2b"}"#.data(using: .utf8)!
        let prefsCohere2B = try JSONDecoder().decode(Preferences.self, from: jsonCohere2B)
        XCTAssertEqual(prefsCohere2B.speechModel, "cohere-transcribe-2-2b")

        let jsonCohereHFNano = #"{"speechModel": "aufklarer/Cohere-Transcribe-2-Nano-MLX-8bit"}"#.data(using: .utf8)!
        let prefsCohereHFNano = try JSONDecoder().decode(Preferences.self, from: jsonCohereHFNano)
        XCTAssertEqual(prefsCohereHFNano.speechModel, "cohere-transcribe-2-nano")

        let jsonCohereHF2B = #"{"speechModel": "aufklarer/Cohere-Transcribe-2-2B-MLX-8bit"}"#.data(using: .utf8)!
        let prefsCohereHF2B = try JSONDecoder().decode(Preferences.self, from: jsonCohereHF2B)
        XCTAssertEqual(prefsCohereHF2B.speechModel, "cohere-transcribe-2-2b")
    }
    func testGestureReset() {
        var gesture = HotkeyGesture()
        XCTAssertEqual(gesture.press(hold: true), .startHold)
        XCTAssertTrue(gesture.isDown)
        gesture.reset()
        XCTAssertFalse(gesture.isDown)
        XCTAssertEqual(gesture.press(hold: true), .startHold)
    }
    func testVoiceBuddyErrorDescriptions() {
        XCTAssertEqual(VoiceBuddyError.noSpeech.errorDescription, "No speech detected.")
        XCTAssertEqual(VoiceBuddyError.emptyTranscript.errorDescription, "No text was recognized.")
        XCTAssertEqual(VoiceBuddyError.unsafeTarget.errorDescription, "The input focus changed. Copy the result manually.")
        XCTAssertEqual(VoiceBuddyError.modelUnavailable("TestModel").errorDescription, "Model unavailable: TestModel")
    }
}

extension PipelineTests {
    func testLegacyPreferencesDefaultToHoldMode() throws {
        let data = try JSONEncoder().encode(Preferences())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]); object.removeValue(forKey: "holdToTalk")
        let old = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(old.holdToTalk ?? true)
    }
}
extension PipelineTests {
    func testHoldGestureStartsOnceAndStopsOnRelease() {
        var gesture = HotkeyGesture()
        XCTAssertEqual(gesture.press(hold: true), .startHold)
        XCTAssertEqual(gesture.press(hold: true), .none)
        XCTAssertEqual(gesture.release(hold: true), .stopHold)
        XCTAssertEqual(gesture.release(hold: true), .none)
    }
    func testToggleGestureIgnoresReleaseAndRepeats() {
        var gesture = HotkeyGesture()
        XCTAssertEqual(gesture.press(hold: false), .toggle)
        XCTAssertEqual(gesture.press(hold: false), .none)
        XCTAssertEqual(gesture.release(hold: false), .none)
        XCTAssertEqual(gesture.press(hold: false), .toggle)
    }
    func testPreLLMNormalizationAndShortTextBypass() {
        let prepared = TextCleanup.prepareForRefinement("  今天下午三点钟，啊不对，是两点钟，在三帆中学的明远校区。  ")
        XCTAssertTrue(prepared.contains("三帆中学"))
        XCTAssertTrue(prepared.contains("啊不对"))
        XCTAssertTrue(prepared.contains("明远校区"))

        let percent = TextCleanup.prepareForRefinement("同比增长百分之三十")
        XCTAssertEqual(percent, "同比增长30%")

        XCTAssertTrue(TextCleanup.shouldBypassLLMRefinement("好的", mode: .balanced))
        XCTAssertTrue(TextCleanup.shouldBypassLLMRefinement("没问题。", mode: .moderate))
        for mode in [Refinement.balanced, .moderate] {
            for input in ["我我我同意", "我我觉得", "嗯我同意", "可以可以吗", "然后，然后"] {
                XCTAssertFalse(TextCleanup.shouldBypassLLMRefinement(input, mode: mode), input)
            }
            for input in ["谢谢", "好好休息", "哈哈哈", "30%", "1234"] {
                XCTAssertTrue(TextCleanup.shouldBypassLLMRefinement(input, mode: mode), input)
            }
        }
        XCTAssertFalse(TextCleanup.shouldBypassLLMRefinement("好的", mode: .rewrite))
        XCTAssertFalse(TextCleanup.shouldBypassLLMRefinement("呃好的", mode: .balanced))
        XCTAssertFalse(TextCleanup.shouldBypassLLMRefinement("不对", mode: .balanced))
        XCTAssertFalse(TextCleanup.shouldBypassLLMRefinement("github", mode: .balanced))
        XCTAssertFalse(TextCleanup.shouldBypassLLMRefinement("今天下午两点开会", mode: .balanced))
    }
    func testDynamicListIntentPromptTailoring() {
        for input in ["今天是第一天", "第一季度收入增长百分之三十", "请安装 v1.2.3", "温度三点五度",
                      "Give me a second.", "Please update issue 42.", "今天下午三点，开会"] {
            let prepared = TextCleanup.prepareForRefinement(input)
            XCTAssertFalse(RefinementPrompts.hasExplicitListIntent(in: prepared), prepared)
        }
        for input in ["有三点，检查日志，修复错误，更新文档", "苹果、香蕉、橙子", "1. Check logs\n2. Restart",
                      "First, check logs. Second, restart.", "一、检查日志，二、重启服务"] {
            let prepared = TextCleanup.prepareForRefinement(input)
            XCTAssertTrue(RefinementPrompts.hasExplicitListIntent(in: prepared), prepared)
        }
        XCTAssertTrue(RefinementPrompts.hasExplicitListIntent(in: "两个事情第一检查登录错误第二更新安装文档"))
        XCTAssertTrue(RefinementPrompts.hasExplicitListIntent(in: "首先检查日志，其次重启服务"))
        XCTAssertFalse(RefinementPrompts.hasExplicitListIntent(in: "呃会议是周三不对周四下午两点"))
        XCTAssertFalse(RefinementPrompts.hasExplicitListIntent(in: "帮我买苹果和香蕉"))

        let rewriteListPrompt = RefinementPrompts.prompt(for: .rewrite, input: "两个事情第一检查登录错误第二更新安装文档")
        let rewriteSinglePrompt = RefinementPrompts.prompt(for: .rewrite, input: "呃会议是周三不对周四下午两点")
        XCTAssertNotNil(rewriteListPrompt)
        XCTAssertNotNil(rewriteSinglePrompt)
        XCTAssertNotEqual(rewriteListPrompt, rewriteSinglePrompt)
        XCTAssertTrue(rewriteListPrompt!.contains("拆分为每条独立换行的列表"))
        XCTAssertTrue(rewriteSinglePrompt!.contains("不要强行拆成列表"))
        XCTAssertEqual(
            RefinementPrompts.prompt(for: .balanced, input: "两个事情第一检查登录错误第二更新安装文档"),
            RefinementPrompts.balancedPolish
        )
    }
}
