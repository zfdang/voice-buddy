import AppKit
import Sparkle

@MainActor
final class UpdaterViewModel: NSObject, ObservableObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    enum Status: Equatable {
        case idle, checking, current, unavailable
        case available(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var unseenVersion: String?
    @Published var receiveNotifications: Bool {
        didSet {
            guard oldValue != receiveNotifications else { return }
            defaults.set(receiveNotifications, forKey: Self.notificationKey)
            unseenVersion = nil
            scheduleNotifications()
        }
    }

    private static let notificationKey = "VoiceBuddy.updateNotifications"
    private static let seenKey = "VoiceBuddy.lastSeenUpdate"
    private let defaults: UserDefaults
    private var notificationTask: Task<Void, Never>?
    private var started = false
    private var backgroundProbe = false
    private var updaterController: SPUStandardUpdaterController?
    private var updateScreenFrame: NSRect?
    private var showingModalAlert = false

    public nonisolated static let feedURLString = "https://myvoicebuddy.com/appcast.xml"

    var updaterInstance: SPUUpdater? { updaterController?.updater }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        receiveNotifications = defaults.object(forKey: Self.notificationKey) as? Bool ?? true
        super.init()
        let controller = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: self,
            userDriverDelegate: self
        )
        self.updaterController = controller
        controller.updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
        NotificationCenter.default.addObserver(self, selector: #selector(positionUpdateWindow(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSparkleWillRestart(_:)),
            name: NSNotification.Name.SUUpdaterWillRestart,
            object: nil
        )
    }

    deinit {
        notificationTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    nonisolated static func resolveFeedURLString(bundle: Bundle = .main) -> String {
        if let infoFeedURL = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String {
            let trimmed = infoFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return UpdaterViewModel.feedURLString
    }

    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        Self.resolveFeedURLString()
    }

    /// Sparkle calls this immediately before terminating the host app to relaunch after an
    /// update. The app is a menu-bar (LSUIElement) agent that vetoes ordinary termination
    /// requests by default, so explicitly allow this one or "Install & Relaunch" stalls.
    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        VoiceBuddyAppDelegate.shared?.prepareForSparkleRelaunch()
    }

    /// Reset the pending relaunch allowance if Stage 2 aborts (for instance, the user cancels
    /// authorization) so the menu-bar app does not remain permanently terminable.
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        VoiceBuddyAppDelegate.shared?.cancelSparkleRelaunch()
    }

    @objc private func handleSparkleWillRestart(_ notification: Notification) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                VoiceBuddyAppDelegate.shared?.prepareForSparkleRelaunch()
            }
        } else {
            Task { @MainActor in
                VoiceBuddyAppDelegate.shared?.prepareForSparkleRelaunch()
            }
        }
    }

    func scheduleNotifications() {
        notificationTask?.cancel()
        guard receiveNotifications else { return }
        notificationTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.checkForUpdates(background: true)
                do { try await Task.sleep(for: .seconds(86_400)) } catch { return }
            }
        }
    }

    func markSeen(_ version: String) {
        guard status == .available(version) else { return }
        defaults.set(version, forKey: Self.seenKey)
        unseenVersion = nil
    }

    func checkForUpdates(background: Bool = false) {
        guard let updater = updaterInstance, !updater.sessionInProgress else { return }
        guard !background || receiveNotifications else { return }
        if !started {
            // Override saved opt-ins from older builds before Sparkle starts its scheduler.
            updater.automaticallyChecksForUpdates = false
            updater.automaticallyDownloadsUpdates = false
            do { try updater.start() } catch {
                DiagnosticLog.shared.record("updater.start_failed background=\(background) error=\(error.localizedDescription)")
                if !background || status == .idle {
                    status = .unavailable
                }
                return
            }
            started = true
        }
        backgroundProbe = background
        if !background || status == .idle {
            unseenVersion = nil
            status = .checking
        }
        updater.checkForUpdateInformation()
    }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        // Only non-interactive probes and explicit user requests are permitted.
        if updateCheck == .updatesInBackground { throw CancellationError() }
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        found(version: item.displayVersionString)
    }

    func found(version: String) {
        guard !backgroundProbe || receiveNotifications else {
            if status == .checking { status = .idle }
            return
        }
        status = .available(version)
        unseenVersion = receiveNotifications && defaults.string(forKey: Self.seenKey) != version ? version : nil
        DiagnosticLog.shared.record("updater.available version=\(version) background=\(backgroundProbe) unseen=\(unseenVersion != nil)")
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        let error = error as NSError
        let isUpToDate: Bool
        if let raw = (error.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber)?.int32Value,
           let reason = SPUNoUpdateFoundReason(rawValue: raw) {
            isUpToDate = reason == .onLatestVersion || reason == .onNewerThanLatestVersion
        } else {
            isUpToDate = error.domain == SUSparkleErrorDomain && error.code == SUError.noUpdateError.rawValue
        }
        DiagnosticLog.shared.record("updater.no_update background=\(backgroundProbe) upToDate=\(isUpToDate) domain=\(error.domain) code=\(error.code)")
        if backgroundProbe && !receiveNotifications {
            if status == .checking { status = .idle }
            return
        }
        if backgroundProbe && !isUpToDate, case .available = status {
            // Keep an already-discovered update visible across transient background network errors.
            return
        }
        unseenVersion = nil
        status = isUpToDate ? .current : .unavailable
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        let wasBackground = backgroundProbe
        backgroundProbe = false
        if let error {
            let nsError = error as NSError
            DiagnosticLog.shared.record("updater.cycle_finished background=\(wasBackground) domain=\(nsError.domain) code=\(nsError.code)")
        }
        if status == .checking {
            status = (wasBackground && !receiveNotifications) ? .idle : .unavailable
        }
    }

    // Only the About pane's explicit update button enters Sparkle's confirmation UI.
    func requestInstallation() {
        guard case .available(let version) = status, started, canCheckForUpdates else { return }
        DiagnosticLog.shared.record("updater.install_requested version=\(version)")
        let screen = NSApp.keyWindow?.screen
            ?? NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
        updateScreenFrame = screen?.visibleFrame
        updaterController?.checkForUpdates(nil)
    }

    @objc private func positionUpdateWindow(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let screen = updateScreenFrame else { return }
        let identifier = window.identifier?.rawValue
        guard identifier == "SUStatus" || identifier == "SUUpdateAlert" || (showingModalAlert && NSApp.modalWindow === window) else { return }
        let frame = window.frame
        window.setFrameOrigin(NSPoint(x: screen.midX - frame.width / 2, y: screen.midY - frame.height / 2))
    }

    func standardUserDriverWillShowModalAlert() { showingModalAlert = true }
    func standardUserDriverDidShowModalAlert() { showingModalAlert = false }
    func standardUserDriverWillFinishUpdateSession() {
        updateScreenFrame = nil
        showingModalAlert = false
    }

    #if DEBUG
    func setBackgroundProbeForTesting(_ value: Bool) {
        backgroundProbe = value
    }
    #endif
}
