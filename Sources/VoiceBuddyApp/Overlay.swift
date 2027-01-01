import AppKit
import SwiftUI
import VoiceBuddyCore

enum OverlayLayout {
    static let size = CGSize(width: 512, height: 108)
    // Reserve the extra line above the card so the panel never moves while typing.
    static let panelSize = CGSize(width: size.width, height: size.height + 32)
    static let radius: CGFloat = 18

    static func origin(in frame: CGRect, preferences: OverlayPreferences) -> CGPoint {
        let margin = min(12, max(0, (frame.width - size.width) / 2))
        let x: CGFloat
        switch preferences.position {
        case .left: x = frame.minX + margin
        case .center: x = frame.midX - size.width / 2
        case .right: x = frame.maxX - size.width - margin
        }
        let inset = min(80, max(0, CGFloat(preferences.bottomInset)), max(0, frame.height - panelSize.height))
        return CGPoint(x: x, y: frame.minY + inset)
    }
}

// MARK: - Animation Model for Fly-in Micro-Interaction

@MainActor
final class OverlayAnimationModel: ObservableObject {
    @Published var flyOffset: CGSize = .zero
    @Published var flyScale: CGFloat = 1.0
    @Published var flyOpacity: Double = 1.0

    func reset() {
        flyOffset = .zero
        flyScale = 1.0
        flyOpacity = 1.0
    }
}

// MARK: - Overlay Window Controller

@MainActor
final class Overlay {
    private(set) var panel: NSPanel?
    var isIgnoringMouseEvents: Bool { panel?.ignoresMouseEvents ?? false }
    private let animModel = OverlayAnimationModel()
    private var presentationID = UUID()
    private var targetScreen: NSScreen?
    private var escMonitor: Any?

    func show(state: AppState, screenPoint: CGPoint? = nil) {
        show(hud: state.hud, preferencesStore: state.preferencesStore, screenPoint: screenPoint)
    }

    func show(hud: LiveHUDState, preferencesStore: PreferencesStore, screenPoint: CGPoint? = nil) {
        presentationID = UUID()
        if escMonitor == nil {
            escMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == 53 { // ESC key dismiss
                    Task { @MainActor [weak self] in
                        self?.hide()
                    }
                }
            }
        }
        if let screenPoint {
            targetScreen = NSScreen.screens.first { $0.frame.contains(screenPoint) }
                ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
                ?? NSScreen.main
        }
        if panel == nil {
            let panel = NSPanel(
                contentRect: NSRect(origin: .zero, size: OverlayLayout.panelSize),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let rootView = OverlayView(hud: hud, preferencesStore: preferencesStore, animModel: animModel) { [weak panel] in
                panel?.invalidateShadow()
            }
            let hostingView = NSHostingView(rootView: rootView)
            hostingView.wantsLayer = true
            hostingView.layer?.isOpaque = false
            hostingView.layer?.backgroundColor = NSColor.clear.cgColor
            hostingView.layer?.cornerRadius = OverlayLayout.radius
            hostingView.layer?.masksToBounds = true
            panel.contentView = hostingView
            self.panel = panel
        }
        apply(preferencesStore.preferences.overlay)
        animModel.reset()
        panel?.alphaValue = 1.0
        panel?.orderFrontRegardless()
    }

    func refreshPreview(_ preferences: OverlayPreferences) {
        guard panel?.isVisible == true else { return }
        // A floating panel can change which display AppKit reports as main.
        targetScreen = panel?.screen
        apply(preferences)
        scheduleDismissal()
    }

    private func apply(_ preferences: OverlayPreferences) {
        switch preferences.appearance {
        case .system: panel?.appearance = nil
        case .light: panel?.appearance = NSAppearance(named: .aqua)
        case .dark: panel?.appearance = NSAppearance(named: .darkAqua)
        }
        if let panel, let screen = targetScreen.flatMap({ target in NSScreen.screens.first { $0 == target } }) ?? NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(OverlayLayout.origin(in: frame, preferences: preferences))
        }
    }

    func showStatus(hud: LiveHUDState, preferencesStore: PreferencesStore) {
        show(hud: hud, preferencesStore: preferencesStore)
        scheduleDismissal()
    }

    private func scheduleDismissal() {
        // Keep the preview visible for two seconds after the last adjustment.
        presentationID = UUID()
        let id = presentationID
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.presentationID == id else { return }
            self.hide()
        }
    }

    func hide() {
        if let monitor = escMonitor {
            NSEvent.removeMonitor(monitor)
            escMonitor = nil
        }
        presentationID = UUID()
        animModel.reset()
        panel?.orderOut(nil)
    }

    /// Smoothly flies and shrinks the text card towards the target cursor screen position
    func flyAndDismiss(to targetPoint: CGPoint?, completion: @escaping () -> Void) {
        guard let panel, panel.isVisible else {
            completion()
            return
        }

        let panelFrame = panel.frame
        let panelCenter = CGPoint(x: panelFrame.midX, y: panelFrame.midY)
        let destination = targetPoint ?? CGPoint(x: panelCenter.x, y: panelCenter.y + 120)

        let dx = destination.x - panelCenter.x
        let dy = destination.y - panelCenter.y // Cocoa coordinates: positive is upward

        // SwiftUI coordinates: y increases downward, so vertical offset is -dy
        withAnimation(.easeInOut(duration: 0.25)) {
            self.animModel.flyScale = 0.08
            self.animModel.flyOffset = CGSize(width: dx, height: -dy)
            self.animModel.flyOpacity = 0.0
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            self.panel?.orderOut(nil)
            self.animModel.reset()
            completion()
        }
    }
}

struct OverlayView: View {
    let hud: LiveHUDState
    let preferencesStore: PreferencesStore
    @ObservedObject var animModel: OverlayAnimationModel
    let onCardHeightChange: () -> Void

    var body: some View {
        DictationCard(
            hud: hud,
            fontSize: CGFloat(preferencesStore.preferences.overlay.fontSize),
            mascot: AppState.appMascotColorIcon,
            listening: preferencesStore.t("Dictating"),
            placeholder: preferencesStore.t("Listening…")
        )
        // Measure the visible card before adding the panel's transparent headroom.
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { _ in
            onCardHeightChange()
        }
        .frame(width: OverlayLayout.panelSize.width, height: OverlayLayout.panelSize.height, alignment: .bottom)
        .scaleEffect(animModel.flyScale)
        .offset(animModel.flyOffset)
        .opacity(animModel.flyOpacity)
    }
}

struct DictationCard: View {
    let hud: LiveHUDState
    let fontSize: CGFloat
    let mascot: NSImage
    let listening: String
    let placeholder: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color {
        scheme == .dark ? Color(red: 0.49, green: 0.90, blue: 0.75)
            : Color(red: 0.07, green: 0.51, blue: 0.37)
    }

    var body: some View {
        let hasText = !hud.liveTranscript.isEmpty
        let statusOnly = !hud.recording && !hasText
        let shape = RoundedRectangle(cornerRadius: OverlayLayout.radius, style: .continuous)
        VStack(alignment: .leading, spacing: statusOnly ? 4 : 8) {
            HStack(spacing: 6) {
                Image(nsImage: mascot).resizable().frame(width: 22, height: 22)
                    .accessibilityHidden(true)
                Text("Voice Buddy").fontWeight(.medium)
                if hud.recording || hasText {
                    Text("·")
                    Text(hud.recording ? listening : hud.status).lineLimit(1)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)

            HStack(spacing: 14) {
                if hud.recording {
                    DictationMeter(hud: hud)
                        .foregroundStyle(accent)
                }
                if hasText {
                    // Measure up to three wrapped lines, then scroll the untruncated
                    // text through that viewport with the newest line at the bottom.
                    let transcript = Text(verbatim: hud.liveTranscript)
                    transcript
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .bottomLeading) {
                            transcript.fixedSize(horizontal: false, vertical: true)
                        }
                        .clipped()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(hud.liveTranscript)
                } else {
                    Text(hud.recording ? placeholder : hud.status)
                        .foregroundStyle(hud.recording ? .secondary : .primary)
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                        .frame(height: statusOnly ? 66 : 50)
                }
            }
            .font(.system(size: min(18, max(14, fontSize))))
            .lineSpacing(3)
            .frame(maxWidth: .infinity, minHeight: statusOnly ? 66 : 50, alignment: .leading)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, statusOnly ? 8 : 14)
        .frame(width: OverlayLayout.size.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(scheme == .dark ? Color(white: 0.13).opacity(0.97) : Color.white.opacity(0.97), in: shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.10), lineWidth: 1))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hud.liveTranscript)
    }
}

private struct DictationMeter: View {
    let hud: LiveHUDState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let peaks: [CGFloat] = [7, 15, 23, 12, 18, 8]

    var body: some View {
        let amplitude = min(1, max(0, CGFloat(hud.level) * 60))
        HStack(spacing: 3) {
            ForEach(peaks.indices, id: \.self) { index in
                Capsule().frame(width: 3, height: 4 + amplitude * (peaks[index] - 4))
            }
        }
        .frame(height: 24)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: amplitude)
        .accessibilityHidden(true)
    }
}
