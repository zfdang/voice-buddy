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
        XCTAssertEqual(preferences.overlay.bottomInset, 42)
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
        XCTAssertEqual(OverlayLayout.origin(in: frame, preferences: prefs), CGPoint(x: -976, y: 106))
        prefs.position = .left
        prefs.bottomInset = 0
        XCTAssertEqual(OverlayLayout.origin(in: frame, preferences: prefs), CGPoint(x: -1428, y: 64))
        prefs.position = .right
        prefs.bottomInset = 80
        XCTAssertEqual(OverlayLayout.origin(in: frame, preferences: prefs), CGPoint(x: -524, y: 144))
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
    func testShadowRefreshTracksCardHeightInsideFixedPanel() {
        let hud = LiveHUDState()
        hud.recording = true
        hud.liveTranscript = "One\nTwo"
        let store = PreferencesStore(defaultsKey: "overlay-test-\(UUID())")
        var refreshes = 0
        let root = OverlayView(hud: hud, preferencesStore: store, animModel: OverlayAnimationModel()) {
            refreshes += 1
        }
        let host = NSHostingView(rootView: root)
        host.frame = CGRect(origin: .zero, size: OverlayLayout.panelSize)
        host.layoutSubtreeIfNeeded()
        let initial = refreshes

        for (text, expected) in [("One\nUpdated", 0), ("One\nTwo\nThree", 1),
                                 ("One\nTwo\nThree\nFour", 1), ("Short", 2)] {
            hud.liveTranscript = text
            // Drive the offscreen host synchronously without a window or run loop.
            host.rootView = root
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(refreshes, initial + expected)
        }
    }

    @MainActor
    func testCardKeepsCompactSizeAcrossStates() {
        let hud = LiveHUDState()
        for size: CGFloat in [14, 16, 18] {
            for text in ["", "短句", "第一行\n第二行"] {
                hud.recording = !text.isEmpty
                hud.liveTranscript = text
                hud.status = "No audio was captured. Check your microphone and try again."
                let card = DictationCard(hud: hud, fontSize: size, mascot: NSImage(size: NSSize(width: 22, height: 22)),
                                         listening: "Dictating", placeholder: "Listening…")
                XCTAssertEqual(ImageRenderer(content: card).nsImage?.size, CGSize(width: 512, height: 108))
            }
        }
    }

    @MainActor
    func testTranscriptExpandsOnceAndScrollsToNewestThreeLines() throws {
        let hud = LiveHUDState()
        hud.recording = true
        for size: CGFloat in [14, 16, 18] {
            let card = DictationCard(hud: hud, fontSize: size, mascot: NSImage(size: NSSize(width: 22, height: 22)),
                                     listening: "Dictating", placeholder: "Listening…")
            let latest = "第二行\n第三行\n第四行"
            hud.liveTranscript = latest
            let three = try XCTUnwrap(ImageRenderer(content: card).cgImage)
            XCTAssertGreaterThan(CGFloat(three.height), OverlayLayout.size.height)
            XCTAssertLessThanOrEqual(CGFloat(three.height), OverlayLayout.panelSize.height)

            hud.liveTranscript = "滚出视野的第一行\n" + latest
            let four = try XCTUnwrap(ImageRenderer(content: card).cgImage)
            XCTAssertEqual(three.height, four.height)
            let expected = try XCTUnwrap(NSBitmapImageRep(cgImage: three).representation(using: .png, properties: [:]))
            let actual = try XCTUnwrap(NSBitmapImageRep(cgImage: four).representation(using: .png, properties: [:]))
            XCTAssertEqual(actual, expected)
        }
    }

    @MainActor
    func testLargestFontRendersTwoTranscriptLinesAndThreeStatusLines() throws {
        let hud = LiveHUDState()
        hud.status = "未能将文字自动插入到当前应用，已将识别结果复制到剪贴板。请先确认光标已经放在需要输入文字的位置，然后回到目标窗口按下 ⌘V 粘贴。"
        for recording in [true, false] {
            hud.recording = recording
            hud.liveTranscript = recording ? "听写浮窗可以清楚显示两行中文测试请确认上方和下方的文字完整可见" : ""
            let card = DictationCard(hud: hud, fontSize: 18, mascot: NSImage(size: NSSize(width: 22, height: 22)),
                                     listening: "Dictating", placeholder: "Listening…")
            let renderer = ImageRenderer(content: card.environment(\.colorScheme, .light))
            renderer.scale = 2
            let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))

            // Count rows of ink in the body, excluding the header, meter and border.
            // Require substantial glyph height on each line, not just a fixed outer frame.
            var heights: [Int] = []
            var height = 0
            for y in 76..<210 {
                let hasInk = stride(from: recording ? 130 : 36, to: bitmap.pixelsWide - 36, by: 3).contains { x in
                    (bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.5
                }
                if hasInk {
                    height += 1
                } else if height > 0 {
                    heights.append(height)
                    height = 0
                }
            }
            XCTAssertEqual(heights.count, recording ? 2 : 3, "Rendered line heights: \(heights)")
            XCTAssertTrue(heights.allSatisfy { $0 >= 24 }, "Rendered line heights: \(heights)")
        }
    }
}
