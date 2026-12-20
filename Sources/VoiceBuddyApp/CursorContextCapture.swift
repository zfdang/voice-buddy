import ApplicationServices
import Foundation

/// Captures read-only text surrounding the active cursor (or visible window text as fallback)
/// strictly in local memory for on-device ASR contextual biasing.
struct CursorContextSnapshot: Equatable, Sendable {
    enum Source: String, Equatable, Sendable {
        case focusedInput = "focused_input"
        case windowFallback = "window_fallback"
        case none = "none"
    }

    let appName: String
    let windowTitle: String?
    let textBeforeCursor: String?
    let selectedText: String?
    let textAfterCursor: String?
    let windowVisibleText: String?
    let elapsedMs: Int
    let source: Source

    var totalCapturedChars: Int {
        let fields: [String?] = [
            textBeforeCursor,
            selectedText,
            textAfterCursor,
            windowVisibleText,
            windowTitle
        ]
        return fields.reduce(0) { $0 + ($1?.count ?? 0) }
    }
}

/// Pure-Swift text slicing and ASR context composition helpers (unit-testable without AX).
enum ASRContextComposer {
    struct CursorSlice: Equatable, Sendable {
        let before: String?
        let selected: String?
        let after: String?
    }

    /// Snaps a UTF-16 offset backward to the start of its composed character sequence
    /// if the offset lands inside a surrogate pair or multi-scalar grapheme cluster.
    private static func snapBackwardToBoundary(_ offset: Int, in nsText: NSString) -> Int {
        let total = nsText.length
        guard offset > 0 else { return 0 }
        guard offset < total else { return total }
        return nsText.rangeOfComposedCharacterSequence(at: offset).location
    }

    /// Snaps a UTF-16 offset forward to the end of its composed character sequence
    /// if the offset lands inside a surrogate pair or multi-scalar grapheme cluster.
    private static func snapForwardToBoundary(_ offset: Int, in nsText: NSString) -> Int {
        let total = nsText.length
        guard offset > 0 else { return 0 }
        guard offset < total else { return total }
        let seq = nsText.rangeOfComposedCharacterSequence(at: offset)
        return seq.location == offset ? offset : min(total, seq.location + seq.length)
    }

    /// Slices a full text field around a UTF-16 `CFRange` (as returned by `kAXSelectedTextRangeAttribute`)
    /// without splitting surrogate pairs or composed character sequences.
    static func sliceAroundCursor(
        text: String,
        selectedUTF16Range: CFRange?,
        beforeLimit: Int = 260,
        selectedLimit: Int = 120,
        afterLimit: Int = 100
    ) -> CursorSlice {
        let nsText = text as NSString
        let totalLength = nsText.length
        guard totalLength > 0 else {
            return CursorSlice(before: nil, selected: nil, after: nil)
        }

        guard let rawRange = selectedUTF16Range else {
            let rawStart = max(0, totalLength - beforeLimit)
            let safeStart = snapForwardToBoundary(rawStart, in: nsText)
            guard safeStart < totalLength else {
                return CursorSlice(before: nil, selected: nil, after: nil)
            }
            let tail = normalizeWhitespace(nsText.substring(with: NSRange(location: safeStart, length: totalLength - safeStart)))
            return CursorSlice(before: tail.isEmpty ? nil : tail, selected: nil, after: nil)
        }

        let clampedStart = max(0, min(rawRange.location, totalLength))
        let clampedEnd = max(clampedStart, min(clampedStart + max(0, rawRange.length), totalLength))

        // Align caret/selection endpoints to composed-character boundaries so we never split surrogate pairs.
        let safeCaretStart = snapBackwardToBoundary(clampedStart, in: nsText)
        let safeCaretEnd = clampedEnd == clampedStart
            ? safeCaretStart
            : snapForwardToBoundary(clampedEnd, in: nsText)

        var beforeText: String?
        if safeCaretStart > 0 && beforeLimit > 0 {
            let rawStart = max(0, safeCaretStart - beforeLimit)
            let start = snapForwardToBoundary(rawStart, in: nsText)
            if start < safeCaretStart {
                let s = normalizeWhitespace(nsText.substring(with: NSRange(location: start, length: safeCaretStart - start)))
                if !s.isEmpty { beforeText = s }
            }
        }

        var selectedText: String?
        if safeCaretEnd > safeCaretStart && selectedLimit > 0 {
            let rawEnd = min(safeCaretEnd, safeCaretStart + selectedLimit)
            let end = rawEnd < safeCaretEnd ? snapBackwardToBoundary(rawEnd, in: nsText) : safeCaretEnd
            if end > safeCaretStart {
                let s = normalizeWhitespace(nsText.substring(with: NSRange(location: safeCaretStart, length: end - safeCaretStart)))
                if !s.isEmpty { selectedText = s }
            }
        }

        var afterText: String?
        if safeCaretEnd < totalLength && afterLimit > 0 {
            let rawEnd = min(totalLength, safeCaretEnd + afterLimit)
            let end = rawEnd < totalLength ? snapBackwardToBoundary(rawEnd, in: nsText) : totalLength
            if end > safeCaretEnd {
                let s = normalizeWhitespace(nsText.substring(with: NSRange(location: safeCaretEnd, length: end - safeCaretEnd)))
                if !s.isEmpty { afterText = s }
            }
        }

        return CursorSlice(before: beforeText, selected: selectedText, after: afterText)
    }

    /// Composes the ASR context according to the active speech model's capabilities:
    /// - `qwen-asr`: combines optional developer vocabulary + optional cursor context.
    /// - `apple-speech`: uses cursor context only (developer vocabulary is Qwen3-ASR only and would crowd out 64-term contextualStrings).
    /// - Other engines (`whisper`, `sensevoice`): returns `nil` (no text context input).
    static func composeForModel(
        speechModel: String,
        developerContextEnabled: Bool,
        cursorSnapshot: CursorContextSnapshot?,
        maxCursorChars: Int = 420
    ) -> String? {
        if speechModel.contains("qwen-asr") {
            return compose(
                developerContext: DeveloperASRContext.context(enabled: developerContextEnabled),
                cursorSnapshot: cursorSnapshot,
                maxCursorChars: maxCursorChars
            )
        }
        if speechModel == "apple-speech" {
            return compose(
                developerContext: nil,
                cursorSnapshot: cursorSnapshot,
                maxCursorChars: maxCursorChars
            )
        }
        return nil
    }

    /// Composes the final context string passed to Qwen3-ASR / Apple Speech recognition.
    /// Keeps cursor context concise so on-device prefill stays fast and avoids prompt echo.
    static func compose(
        developerContext: String?,
        cursorSnapshot: CursorContextSnapshot?,
        maxCursorChars: Int = 420
    ) -> String? {
        let dev = Qwen3ASRContextNormalizer.normalize(developerContext)
        let cursor = formatCursorContext(cursorSnapshot, maxChars: maxCursorChars)

        switch (dev, cursor) {
        case (nil, nil):
            return nil
        case let (d?, nil):
            return d
        case let (nil, c?):
            return c
        case let (d?, c?):
            return "\(d)\n\(c)"
        }
    }

    /// Formats a `CursorContextSnapshot` into compact plain text capped at `maxChars`.
    /// Prioritizes text closest to the cursor and avoids leaving a half-truncated window title.
    static func formatCursorContext(_ snapshot: CursorContextSnapshot?, maxChars: Int = 420) -> String? {
        guard let snapshot, snapshot.source != .none, maxChars > 0 else { return nil }

        let title = snapshot.windowTitle
            .map(normalizeWhitespace)
            .flatMap { $0.isEmpty ? nil : String($0.prefix(80)) }

        let rawBody: String
        switch snapshot.source {
        case .focusedInput:
            var focusedSegments: [String] = []
            if let before = snapshot.textBeforeCursor.map(normalizeWhitespace), !before.isEmpty {
                focusedSegments.append(before)
            }
            if let selected = snapshot.selectedText.map(normalizeWhitespace), !selected.isEmpty {
                focusedSegments.append(selected)
            }
            if let after = snapshot.textAfterCursor.map(normalizeWhitespace), !after.isEmpty {
                focusedSegments.append(after)
            }
            rawBody = focusedSegments.joined(separator: " ")
        case .windowFallback:
            rawBody = snapshot.windowVisibleText.map(normalizeWhitespace) ?? ""
        case .none:
            return nil
        }

        if rawBody.isEmpty {
            guard let title else { return nil }
            return String(title.prefix(maxChars)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Keep the tail of the body when truncating because text closest to the cursor is most relevant.
        let body = rawBody.count <= maxChars
            ? rawBody
            : String(rawBody.suffix(maxChars)).trimmingCharacters(in: .whitespacesAndNewlines)

        // Only prepend windowTitle if it fits cleanly without slicing the title mid-string.
        if let title, title.count + 1 + body.count <= maxChars {
            return "\(title)\n\(body)"
        }
        return body.isEmpty ? nil : body
    }

    private static let tokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"[A-Za-z][A-Za-z0-9._+/#:@-]{1,40}|[\p{Han}]{2,8}"#,
        options: []
    )

    /// Extracts deduplicated high-signal terms for `SFSpeechRecognitionRequest.contextualStrings`.
    static func extractContextualStrings(from context: String?, maxTerms: Int = 64) -> [String] {
        guard let normalized = Qwen3ASRContextNormalizer.normalize(context), maxTerms > 0 else {
            return []
        }

        var seen = Set<String>()
        var result: [String] = []
        result.reserveCapacity(min(maxTerms, 32))

        // First collect explicit comma/newline-delimited short phrases.
        for rawPiece in normalized.components(separatedBy: CharacterSet(charactersIn: ",\n;")) {
            let piece = rawPiece.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !piece.isEmpty, piece.count <= 32, !piece.contains("  ") else { continue }
            let wordCount = piece.split(whereSeparator: \.isWhitespace).count
            if wordCount <= 3 && seen.insert(piece).inserted {
                result.append(piece)
                if result.count >= maxTerms { return result }
            }
        }

        // Then extract technical identifiers and short CJK tokens from free-form surrounding text.
        if let tokenRegex {
            let ns = normalized as NSString
            let range = NSRange(location: 0, length: ns.length)
            for match in tokenRegex.matches(in: normalized, options: [], range: range) {
                let token = ns.substring(with: match.range)
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".,:;!?()[]{}\"'"))
                guard token.count >= 2, token.count <= 32 else { continue }
                if seen.insert(token).inserted {
                    result.append(token)
                    if result.count >= maxTerms { break }
                }
            }
        }

        return result
    }

    static func normalizeWhitespace(_ input: String) -> String {
        let collapsed = input
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Thread-safe one-shot continuation guard so the first racer (capture or timeout) resumes immediately.
private final class OnceResumeBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(returning value: T) {
        lock.lock()
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(returning: value)
    }
}

/// Reads read-only cursor/window text via macOS Accessibility with strict timeout and privacy guards.
enum CursorContextCapture {
    private static let ipcTimeoutSeconds: Float = 0.08
    private static let defaultBudgetSeconds: TimeInterval = 0.15
    private static let maxWalkDepth = 6
    private static let maxWalkNodes = 120
    private static let maxFallbackChars = 420

    /// Awaits a background capture task with a true non-blocking outer timeout.
    /// If the timeout expires first, returns `nil` immediately without waiting for the stalled task.
    static func awaitWithTimeout(
        _ task: Task<CursorContextSnapshot?, Never>,
        timeoutSeconds: TimeInterval = 0.16
    ) async -> CursorContextSnapshot? {
        let clampedTimeout = max(0.01, timeoutSeconds)
        return await withCheckedContinuation { continuation in
            let box = OnceResumeBox(continuation)
            let timerTask = Task.detached(priority: .userInitiated) {
                try? await Task.sleep(nanoseconds: UInt64(clampedTimeout * 1_000_000_000))
                box.resume(returning: nil)
            }
            Task.detached(priority: .userInitiated) {
                let value = await task.value
                timerTask.cancel()
                box.resume(returning: value)
            }
        }
    }

    /// Captures cursor or active-window context using a fresh `AXUIElementCreateApplication(pid)`
    /// instance so caller-owned `AXUIElement` objects never have their messaging timeout mutated.
    static func capture(
        pid: pid_t,
        appName: String,
        budgetSeconds: TimeInterval = defaultBudgetSeconds
    ) -> CursorContextSnapshot? {
        guard pid != 0, AXIsProcessTrusted() else { return nil }
        let startTime = CFAbsoluteTimeGetCurrent()
        let deadline = startTime + max(0.02, budgetSeconds)

        // Fresh AX application handle isolated from main-thread targetElement.
        let appElement = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(appElement, ipcTimeoutSeconds)

        let focusedElement = copyElementAttribute(appElement, attribute: kAXFocusedUIElementAttribute as CFString)
        if let focusedElement {
            _ = AXUIElementSetMessagingTimeout(focusedElement, ipcTimeoutSeconds)
        }

        // Hard privacy gate: never read context when secure input or a sensitive field is focused.
        if TargetAccessibility.isSensitiveDestination(element: focusedElement) {
            return nil
        }

        guard CFAbsoluteTimeGetCurrent() < deadline else { return nil }

        let focusedWindow = copyElementAttribute(appElement, attribute: kAXFocusedWindowAttribute as CFString)
        if let focusedWindow {
            _ = AXUIElementSetMessagingTimeout(focusedWindow, ipcTimeoutSeconds)
        }
        let windowTitle: String? = (focusedWindow != nil && CFAbsoluteTimeGetCurrent() < deadline)
            ? copyStringAttribute(focusedWindow!, attribute: kAXTitleAttribute as CFString)
                .map(ASRContextComposer.normalizeWhitespace)
                .flatMap { $0.isEmpty ? nil : $0 }
            : nil

        // 1. Primary path: read focused input's AXValue + AXSelectedTextRange (or AXSelectedText).
        if let focusedElement, CFAbsoluteTimeGetCurrent() < deadline {
            if let slice = readFocusedInput(element: focusedElement) {
                let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - startTime) * 1000)
                return CursorContextSnapshot(
                    appName: appName,
                    windowTitle: windowTitle,
                    textBeforeCursor: slice.before,
                    selectedText: slice.selected,
                    textAfterCursor: slice.after,
                    windowVisibleText: nil,
                    elapsedMs: elapsedMs,
                    source: .focusedInput
                )
            }
        }

        // 2. Fallback path: shallow bounded window walk (terminals, some Electron/WebView apps).
        if let focusedWindow, CFAbsoluteTimeGetCurrent() < deadline {
            if let visibleText = readWindowVisibleText(window: focusedWindow, deadline: deadline) {
                let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - startTime) * 1000)
                return CursorContextSnapshot(
                    appName: appName,
                    windowTitle: windowTitle,
                    textBeforeCursor: nil,
                    selectedText: nil,
                    textAfterCursor: nil,
                    windowVisibleText: visibleText,
                    elapsedMs: elapsedMs,
                    source: .windowFallback
                )
            }
        }

        if let windowTitle {
            let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - startTime) * 1000)
            return CursorContextSnapshot(
                appName: appName,
                windowTitle: windowTitle,
                textBeforeCursor: nil,
                selectedText: nil,
                textAfterCursor: nil,
                windowVisibleText: nil,
                elapsedMs: elapsedMs,
                source: .windowFallback
            )
        }

        return nil
    }

    private static func readFocusedInput(element: AXUIElement) -> ASRContextComposer.CursorSlice? {
        if let fullText = copyStringAttribute(element, attribute: kAXValueAttribute as CFString),
           !fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let selectedRange = copyRangeAttribute(element, attribute: kAXSelectedTextRangeAttribute as CFString)
            let slice = ASRContextComposer.sliceAroundCursor(text: fullText, selectedUTF16Range: selectedRange)
            if slice.before != nil || slice.selected != nil || slice.after != nil {
                return slice
            }
        }

        if let selected = copyStringAttribute(element, attribute: kAXSelectedTextAttribute as CFString) {
            let normalized = ASRContextComposer.normalizeWhitespace(selected)
            if !normalized.isEmpty {
                return ASRContextComposer.CursorSlice(before: nil, selected: String(normalized.prefix(120)), after: nil)
            }
        }

        return nil
    }

    private static func readWindowVisibleText(window: AXUIElement, deadline: CFAbsoluteTime) -> String? {
        var queue: [(element: AXUIElement, depth: Int)] = [(window, 0)]
        var index = 0
        var visited = 0
        var collected: [String] = []
        var seen = Set<String>()
        var totalChars = 0

        while index < queue.count && visited < maxWalkNodes && totalChars < maxFallbackChars {
            if CFAbsoluteTimeGetCurrent() >= deadline { break }
            let (node, depth) = queue[index]
            index += 1
            visited += 1

            _ = AXUIElementSetMessagingTimeout(node, ipcTimeoutSeconds)
            let role = copyStringAttribute(node, attribute: kAXRoleAttribute as CFString) ?? ""
            if role == "AXSecureTextField" { continue }
            if copyBoolAttribute(node, attribute: "AXProtectedContent" as CFString) == true { continue }

            if role == "AXStaticText" || role == "AXTextArea" || role == "AXTextField" {
                if CFAbsoluteTimeGetCurrent() >= deadline { break }
                if TargetAccessibility.isSensitiveDestination(element: node) {
                    continue
                }
                if CFAbsoluteTimeGetCurrent() >= deadline { break }
                let candidate = copyStringAttribute(node, attribute: kAXValueAttribute as CFString)
                    ?? (role == "AXStaticText" ? copyStringAttribute(node, attribute: kAXTitleAttribute as CFString) : nil)
                if let candidate {
                    let normalized = ASRContextComposer.normalizeWhitespace(candidate)
                    if !normalized.isEmpty && seen.insert(normalized).inserted {
                        let remaining = maxFallbackChars - totalChars
                        let clipped = String(normalized.prefix(remaining))
                        collected.append(clipped)
                        totalChars += clipped.count + 1
                    }
                }
            }

            guard depth < maxWalkDepth, CFAbsoluteTimeGetCurrent() < deadline else { continue }
            if let children = copyChildren(node) {
                for child in children where queue.count < maxWalkNodes {
                    queue.append((child, depth + 1))
                }
            }
        }

        let joined = collected.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    private static func copyElementAttribute(_ element: AXUIElement, attribute: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private static func copyStringAttribute(_ element: AXUIElement, attribute: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let str = value as? String else {
            return nil
        }
        return str
    }

    private static func copyBoolAttribute(_ element: AXUIElement, attribute: CFString) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let flag = value as? Bool else {
            return nil
        }
        return flag
    }

    private static func copyRangeAttribute(_ element: AXUIElement, attribute: CFString) -> CFRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range) else {
            return nil
        }
        return range
    }

    private static func copyChildren(_ element: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let array = value as? [AXUIElement] else {
            return nil
        }
        return array
    }
}
