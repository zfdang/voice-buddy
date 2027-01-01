import AppKit
import SwiftUI
import XCTest
@testable import VoiceBuddyApp
import VoiceBuddyCore

final class OverlayTests: XCTestCase {
    func testExistingPreferencesPickUpCompactDefaults() throws {
        let data = Data(#"{"interfaceLanguage":"zh","sounds":false}"#.utf8)
        let preferences = try JSONDecoder().decode(Preferences.self, from: data)
        XCTAssertFalse(preferences.sounds)
        XCTAssertEqual(preferences.interfaceLanguage, "zh")
        XCTAssertEqual(preferences.overlay.position, .center)
        XCTAssertEqual(preferences.overlay.appearance, .system)
        XCTAssertEqual(preferences.overlay.fontSize, 16)
        XCTAssertEqual(preferences.overlay.bottomInset, 12)
    }

    func testOverlaySettingsPersist() throws {
        var preferences = Preferences()
        preferences.overlay.position = .right
        preferences.overlay.appearance = .dark
        preferences.overlay.fontSize = 18
        preferences.overlay.bottomInset = 80
        let data = try JSONEncoder().encode(preferences)
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: data).overlay, preferences.overlay)
    }

    func testPlacementUsesVisibleFrameOfTargetDisplay() {
        let frame = CGRect(x: -1440, y: 64, width: 1440, height: 800)
        var prefs = OverlayPreferences()
        XCTAssertEqual(OverlayLayout.origin(in: frame, preferences: prefs), CGPoint(x: -917, y: 76))
        prefs.position = .left
        prefs.bottomInset = 0
        XCTAssertEqual(OverlayLayout.origin(in: frame, preferences: prefs), CGPoint(x: -1428, y: 64))
        prefs.position = .right
        prefs.bottomInset = 80
        XCTAssertEqual(OverlayLayout.origin(in: frame, preferences: prefs), CGPoint(x: -406, y: 144))
    }

    @MainActor
    func testPreviewRefreshesInPlaceAndStaysHiddenAfterDismissal() throws {
        let preview = Overlay()
        defer { preview.hide() }
        let store = PreferencesStore(defaultsKey: "overlay-test-\(UUID())")
        preview.showStatus(hud: LiveHUDState(), preferencesStore: store)
        let panel = try XCTUnwrap(preview.panel)
        let screen = try XCTUnwrap(panel.screen)
        var preferences = OverlayPreferences()
        preferences.position = .right
        preferences.bottomInset = 44
        preferences.appearance = .dark
        preview.refreshPreview(preferences)
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.frame.origin, OverlayLayout.origin(in: screen.visibleFrame, preferences: preferences))
        XCTAssertEqual(panel.appearance?.name, .darkAqua)

        preview.refreshPreview(OverlayPreferences())
        XCTAssertNil(panel.appearance)
        XCTAssertEqual(panel.frame.origin, OverlayLayout.origin(in: screen.visibleFrame, preferences: OverlayPreferences()))
        preview.hide()
        preview.refreshPreview(preferences)
        XCTAssertFalse(panel.isVisible)
        XCTAssertNil(panel.appearance)
    }

    @MainActor
    func testCardKeepsCompactSizeAcrossStates() {
        let hud = LiveHUDState()
        for size: CGFloat in [14, 16, 18] {
            for text in ["", "短句", String(repeating: "语音输入 Voice Buddy ", count: 40)] {
                hud.recording = !text.isEmpty
                hud.liveTranscript = text
                hud.status = "No audio was captured. Check your microphone and try again."
                let card = DictationCard(hud: hud, fontSize: size, mascot: NSImage(size: NSSize(width: 22, height: 22)),
                                         listening: "Dictating", placeholder: "Listening…")
                XCTAssertEqual(ImageRenderer(content: card).nsImage?.size, CGSize(width: 394, height: 108))
            }
        }
    }
}
