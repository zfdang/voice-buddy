import AppKit
import SwiftUI

struct AboutDiagnosticsView: View {
    var preferencesStore: PreferencesStore
    @ObservedObject var updater: UpdaterViewModel
    let isBusy: Bool

    @Environment(\.appearsActive) private var appearsActive
    @State private var diagnosticsError = false

    private func t(_ key: String) -> String { preferencesStore.t(key) }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    private var appBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    private var updateStatus: String {
        let label = preferencesStore.label
        switch updater.status {
        case .idle: return label("Not checked yet", "尚未检查更新")
        case .checking: return label("Checking for updates…", "正在检查更新…")
        case .current: return label("You're up to date", "已是最新版本")
        case .unavailable: return label("Unable to check. Try again later.", "暂时无法检查更新，请稍后重试。")
        case .available(let version): return "v\(appVersion) → v\(version)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Text(t("Version Information")).font(.headline)
                VStack(spacing: 8) {
                    HStack {
                        Text(t("Current version")).foregroundStyle(.secondary)
                        Spacer()
                        Text("v\(appVersion) (\(t("Build")) \(appBuild))")
                            .font(.system(.body, design: .monospaced))
                    }
                    Divider()
                    HStack {
                        Text(t("Architecture")).foregroundStyle(.secondary)
                        Spacer()
                        #if arch(arm64)
                        Text("Apple Silicon (arm64)")
                        #else
                        Text("Intel (x86_64)")
                        #endif
                    }
                }
                .padding(14)
                .background(Color(NSColor.controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(t("Software Update")).font(.headline)
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(preferencesStore.label("Notify me about new versions", "有新版本时提醒我"),
                           isOn: $updater.receiveNotifications)
                        .toggleStyle(.switch)
                    Text(preferencesStore.label(
                        "Check at launch and daily. Downloads and installation require your confirmation.",
                        "开启后，启动时及每隔 24 小时检查一次。下载和安装都需要你手动确认。"
                    ))
                    .font(.caption).foregroundStyle(.secondary)
                    Divider()
                    HStack {
                        Text(updateStatus).font(.subheadline.bold())
                        Spacer()
                        Button(t("Check for Updates…")) { updater.checkForUpdates() }
                            .disabled(updater.status == .checking)
                    }
                    if case .available(let version) = updater.status {
                        Button(preferencesStore.label("Update to v", "更新至 v") + version + "…") {
                            updater.requestInstallation()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!updater.canCheckForUpdates || isBusy)
                        ReleaseHistoryView(installed: appVersion, target: version, preferencesStore: preferencesStore)
                            .id(version)
                            .onChange(of: appearsActive, initial: true) { _, active in
                                if active { updater.markSeen(version) }
                            }
                    }
                }
                .padding(14)
                .background(Color(NSColor.controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(t("Diagnostics")).font(.headline)
                Text(t("Stored only on this Mac. Logs include app identifiers, microphone names, and diagnostic status, but not audio, dictated text, or clipboard contents. Seven files of up to about 1 MB each are retained."))
                    .font(.caption).foregroundStyle(.secondary)
                Button(t("Show Logs in Finder")) {
                    do {
                        let url = try DiagnosticLog.shared.readyFile()
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } catch {
                        diagnosticsError = true
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(NSColor.controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                Text(t("Introduction & Links")).font(.headline)
                VStack(alignment: .leading, spacing: 12) {
                    Text(t("Voice Buddy runs entirely offline on your Mac. Using local speech recognition and lightweight language models, it turns spoken words into clean, punctuated text in milliseconds without sending any audio or text data to the cloud. Dictation is activated exclusively via your global keyboard shortcut."))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider()

                    VStack(spacing: 8) {
                        HStack {
                            Label(t("Official Website"), systemImage: "globe")
                            Spacer()
                            Link("myvoicebuddy.com", destination: URL(string: "https://myvoicebuddy.com")!)
                        }
                        Divider()
                        HStack {
                            Label(t("Releases & Downloads"), systemImage: "shippingbox")
                            Spacer()
                            Link(t("Visit Website"), destination: URL(string: "https://myvoicebuddy.com")!)
                        }
                        Divider()
                        HStack {
                            Label("GitHub Repository", systemImage: "link")
                            Spacer()
                            Link("github.com/zfdang/voice-buddy", destination: URL(string: "https://github.com/zfdang/voice-buddy")!)
                        }
                        Divider()
                        HStack {
                            Label(t("Issues & Feedback"), systemImage: "bubble.left.and.exclamationmark.bubble.right")
                            Spacer()
                            Link(t("Submit Issue"), destination: URL(string: "https://github.com/zfdang/voice-buddy/issues")!)
                        }
                    }

                    Divider()

                    Text(t("Built with Sparkle, KeyboardShortcuts, LaunchAtLogin, Whisper.cpp, and MLX."))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(Color(NSColor.controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .frame(maxWidth: 560)
        .alert(t("Could not read diagnostic logs"), isPresented: $diagnosticsError) {
            Button(t("OK"), role: .cancel) { }
        } message: {
            Text(t("Check that Voice Buddy can write to its local Logs folder."))
        }
    }
}
