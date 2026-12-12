import XCTest
import VoiceBuddyCore
@testable import VoiceBuddyApp

@MainActor
final class RefinementPreviewTests: XCTestCase {
    func testShortNumberPassesPreviewValidationWithoutLoadingModel() async throws {
        let source = "百分之三十"
        let output = try await LocalModels().refine(source, mode: .moderate)
        XCTAssertEqual(output, "30%")
        XCTAssertNil(TextCleanup.unsafeReason(output, original: source))
    }

    func testOriginalPreviewUsesCapturedTextAndPreservesPreferences() async {
        let state = AppState()
        state.original = "  周三，不对，周四。  "
        state.result = "previous result"
        let settings = state.preferences
        await state.testRefinement(mode: .original)
        XCTAssertEqual(state.result, state.original)
        XCTAssertEqual(state.preferences, settings)
        XCTAssertFalse(state.testingRefinement)
        XCTAssertFalse(state.refinementTestSummary.isEmpty)
    }

    func testEmptyTranscriptDoesNotReplaceResult() async {
        let state = AppState()
        state.original = "  \n "
        state.result = "keep this"
        await state.testRefinement(mode: .light)
        XCTAssertEqual(state.result, "keep this")
        XCTAssertFalse(state.testingRefinement)
    }

    func testDictationInProgressRejectsPreview() async {
        let state = AppState()
        state.original = "original"
        state.result = "keep this"
        state.busy = true
        await state.testRefinement(mode: .original)
        XCTAssertEqual(state.result, "keep this")
        XCTAssertTrue(state.busy)
        XCTAssertFalse(state.testingRefinement)
    }
}
