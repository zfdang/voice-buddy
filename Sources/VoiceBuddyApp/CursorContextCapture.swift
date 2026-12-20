import ApplicationServices
import Foundation

/// Safe, Sendable wrapper for passing an `AXUIElement` to a background capture task.
struct UncheckedSendableAXElement: @unchecked Sendable {
    let element: AXUIElement
}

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
            let start = max(0, totalLength - beforeLimit)
            let safeRange = nsText.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: totalLength - start))
            let tail = normalizeWhitespace(nsText.substring(with: safeRange))
            return CursorSlice(before: tail.isEmpty ? nil : tail, selected: nil, after: nil)
        }

        let clampedStart = max(0, min(rawRange.location, totalLength))
        let clampedEnd = max(clampedStart, min(clampedStart + max(0, rawRange.length), totalLength))

        var beforeText: String?
        if clampedStart > 0 && beforeLimit > 0 {
            let start = max(0, clampedStart - beforeLimit)
            let rawNS = NSRange(location: start, length: clampedStart - start)
            let safe = nsText.rangeOfComposedCharacterSequences(for: rawNS)
            let clippedLength = max(0, min(safe.location + safe.length, clampedStart) - safe.location)
            if clippedLength > 0 {
                let s = normalizeWhitespace(nsText.substring(with: NSRange(location: safe.location, length: clippedLength)))
                if !s.isEmpty { beforeText = s }
            }
        }

        var selectedText: String?
        if clampedEnd > clampedStart && selectedLimit > 0 {
            let len = min(clampedEnd - clampedStart, selectedLimit)
            let safe = nsText.rangeOfComposedCharacterSequences(for: NSRange(location: clampedStart, length: len))
            let s = normalizeWhitespace(nsText.substring(with: safe))
            if !s.isEmpty { selectedText = s }
        }

        var afterText: String?
        if clampedEnd < totalLength && afterLimit > 0 {
            let len = min(totalLength - clampedEnd, afterLimit)
            let safe = nsText.rangeOfComposedCharacterSequences(for: NSRange(location: clampedEnd, length: len))
            let clippedStart = max(clampedEnd, safe.location)
            let clippedEnd = min(totalLength, safe.location + safe.length)
            if clippedEnd > clippedStart {
                let s = normalizeWhitespace(nsText.substring(with: NSRange(location: clippedStart, length: clippedEnd - clippedStart)))
                if !s.isEmpty { afterText = s }
            }
        }

        return CursorSlice(before: beforeText, selected: selectedText, after: afterText)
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
    static func formatCursorContext(_ snapshot: CursorContextSnapshot?, maxChars: Int = 420) -> String? {
        guard let snapshot, snapshot.source != .none, maxChars > 0 else { return nil }

        var parts: [String] = []
        if let title = snapshot.windowTitle.map(normalizeWhitespace), !title.isEmpty {
            parts.append(String(title.prefix(80)))
        }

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
            let joined = focusedSegments.joined(separator: " ")
            if !joined.isEmpty {
                parts.append(joined)
            }
        case .windowFallback:
            if let visible = snapshot.windowVisibleText.map(normalizeWhitespace), !visible.isEmpty {
                parts.append(visible)
            }
        case .none:
            return nil
        }

        let combined = parts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !combined.isEmpty else { return nil }
        if combined.count <= maxChars {
            return combined
        }
        // Keep the tail when truncating because text closest to the cursor is most relevant.
        return String(combined.suffix(maxChars)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let tokenRegex = try! NSRegularExpression(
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

        // First collect explicit comma/newline-delimited short phrases (e.g., DeveloperASRContext terms).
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

/// Reads read-only cursor/window text via macOS Accessibility with strict timeout and privacy guards.
enum CursorContextCapture {
    private static let ipcTimeoutSeconds: Float = 0.08
    private static let defaultBudgetSeconds: TimeInterval = 0.15
    private static let maxWalkDepth = 6
    private static let maxWalkNodes = 120
    private static let maxFallbackChars = 420

    static func capture(
        pid: pid_t,
        appName: String,
        focusedElement: UncheckedSendableAXElement?,
        budgetSeconds: TimeInterval = defaultBudgetSeconds
    ) -> CursorContextSnapshot? {
        guard pid != 0, AXIsProcessTrusted() else { return nil }
        let startTime = CFAbsoluteTimeGetCurrent()
        let deadline = startTime + max(0.02, budgetSeconds)

        // Hard privacy gate: never read context when secure input or a sensitive field is focused.
        if TargetAccessibility.isSensitiveDestination(element: focusedElement?.element) {
            return nil
        }

        let appElement = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(appElement, ipcTimeoutSeconds)

        let focusedWindow = copyElementAttribute(appElement, attribute: kAXFocusedWindowAttribute as CFString)
        if let focusedWindow {
            _ = AXUIElementSetMessagingTimeout(focusedWindow, ipcTimeoutSeconds)
        }
        let windowTitle = focusedWindow.flatMap { copyStringAttribute($0, attribute: kAXTitleAttribute as CFString) }
            .map(ASRContextComposer.normalizeWhitespace)
            .flatMap { $0.isEmpty ? nil : $0 }

        // 1. Primary path: read focused input's AXValue + AXSelectedTextRange (or AXSelectedText).
        if let element = focusedElement?.element, CFAbsoluteTimeGetCurrent() < deadline {
            _ = AXUIElementSetMessagingTimeout(element, ipcTimeoutSeconds)
            if let slice = readFocusedInput(element: element) {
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
            if TargetAccessibility.isSensitiveDestination(element: node) {
                continue
            }

            let role = copyStringAttribute(node, attribute: kAXRoleAttribute as CFString) ?? ""
            if role == "AXStaticText" || role == "AXTextArea" || role == "AXTextField" {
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

            guard depth < maxWalkDepth else { continue }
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
