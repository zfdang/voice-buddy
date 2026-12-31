import ApplicationServices
import Foundation
import Carbon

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
        let clampedEnd = clampedStart + min(max(0, rawRange.length), totalLength - clampedStart)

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

    static func supportsCursorContext(_ speechModel: String) -> Bool {
        switch speechModel {
        case "qwen-asr-0.6b", "qwen-asr-1.7b", "apple-speech": return true
        default: return false
        }
    }

    /// Composes the ASR context according to the active speech model's capabilities:
    /// - `qwen-asr`: combines optional developer vocabulary + optional cursor context.
    /// - `apple-speech`: uses cursor context only (developer vocabulary is Qwen3-ASR only and would crowd out 64-term contextualStrings).
    /// - Other engines (`whisper`, `sensevoice`, `cohere`): returns `nil` (no text context input).
    static func composeForModel(
        speechModel: String,
        developerContextEnabled: Bool,
        cursorSnapshot: CursorContextSnapshot?,
        maxCursorChars: Int = 420
    ) -> String? {
        guard supportsCursorContext(speechModel) else { return nil }
        return compose(
            developerContext: DeveloperASRContext.context(
                enabled: developerContextEnabled && speechModel != "apple-speech"
            ),
            cursorSnapshot: cursorSnapshot,
            maxCursorChars: maxCursorChars
        )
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
        // Finishing the stream wakes a cancelled or timed-out waiter even if AX is blocked.
        let (stream, continuation) = AsyncStream<CursorContextSnapshot>.makeStream()
        let timer = Task {
            do {
                try await Task.sleep(for: .seconds(max(0.01, timeoutSeconds)))
            } catch { return }
            continuation.finish()
        }
        Task {
            if let snapshot = await task.value {
                continuation.yield(snapshot)
            }
            continuation.finish()
        }
        defer {
            timer.cancel()
            task.cancel()
            continuation.finish()
        }
        var iterator = stream.makeAsyncIterator()
        let snapshot = await iterator.next()
        return Task.isCancelled ? nil : snapshot
    }

    /// Captures cursor or active-window context using a fresh `AXUIElementCreateApplication(pid)`
    /// instance so caller-owned `AXUIElement` objects never have their messaging timeout mutated.
    static func capture(
        pid: pid_t,
        appName: String,
        budgetSeconds: TimeInterval = defaultBudgetSeconds
    ) -> CursorContextSnapshot? {
        let reader = Reader(start: ProcessInfo.processInfo.systemUptime, budget: budgetSeconds)
        guard pid > 0, AXIsProcessTrusted() else { return nil }
        return try? reader.snapshot(app: AXUIElementCreateApplication(pid), appName: appName)
    }

    enum ReadFailure: Error { case unavailable }

    static func ipcTimeout(remaining: TimeInterval) throws -> Float {
        guard !Task.isCancelled, remaining >= 0.001 else { throw ReadFailure.unavailable }
        return min(ipcTimeoutSeconds, Float(remaining))
    }

    // Missing optional metadata is normal. Transport failures and malformed values must
    // propagate, so an unresponsive app cannot accidentally authorize a broader read.
    static func safeRole(read: (String) throws -> CFTypeRef?) throws -> String? {
        func string(_ key: String) throws -> String? {
            guard let value = try read(key) else { return nil }
            guard let text = value as? String else { throw ReadFailure.unavailable }
            return text
        }
        guard let role = try string(kAXRoleAttribute), !role.isEmpty, role != "AXSecureTextField",
              try string(kAXSubroleAttribute) != "AXSecureTextField" else { return nil }
        for key in ["AXProtectedContent", kAXHiddenAttribute] {
            if let value = try read(key) {
                guard let flag = value as? Bool, !flag else { return nil }
            }
        }
        for key in [kAXPlaceholderValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
                    kAXHelpAttribute, kAXIdentifierAttribute] {
            if let text = try string(key), TargetAccessibility.containsSensitiveKeyword(text) { return nil }
        }
        return role
    }

    private struct Reader {
        let start: TimeInterval
        let budget: TimeInterval
        var elapsed: TimeInterval { ProcessInfo.processInfo.systemUptime - start }

        func check() throws -> Float {
            guard !IsSecureEventInputEnabled() else { throw ReadFailure.unavailable }
            return try ipcTimeout(remaining: budget - elapsed)
        }

        func prepare(_ element: AXUIElement) throws {
            guard AXUIElementSetMessagingTimeout(element, try check()) == .success else {
                throw ReadFailure.unavailable
            }
        }

        func attribute(_ element: AXUIElement, _ name: String) throws -> CFTypeRef? {
            try prepare(element)
            var value: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(element, name as CFString, &value)
            _ = try check()
            switch status {
            case .success: return value
            case .attributeUnsupported, .noValue: return nil
            default: throw ReadFailure.unavailable
            }
        }

        func element(_ parent: AXUIElement, _ name: String) throws -> AXUIElement {
            guard let value = try attribute(parent, name), CFGetTypeID(value) == AXUIElementGetTypeID()
            else { throw ReadFailure.unavailable }
            return value as! AXUIElement
        }

        func snapshot(app: AXUIElement, appName: String) throws -> CursorContextSnapshot? {
            let focus = try element(app, kAXFocusedUIElementAttribute)
            guard let role = try safeRole(read: { try attribute(focus, $0) }) else { return nil }
            let slice: ASRContextComposer.CursorSlice?
            var visible: String?
            if let count = try characterCount(focus) {
                guard count > 0 else { return nil }
                let range = try selection(focus)
                if count <= 512, let text = try attribute(focus, kAXValueAttribute) as? String {
                    slice = ASRContextComposer.sliceAroundCursor(text: text, selectedUTF16Range: range)
                } else {
                    slice = try boundedSlice(count: count, selection: range) { try string(focus, range: $0) }
                }
            } else {
                guard mayUseWindow(role: role), try lacksValue(focus) else { return nil }
                slice = nil
                visible = try windowText(element(focus, kAXWindowAttribute))
            }
            guard slice?.before != nil || slice?.selected != nil || slice?.after != nil || visible != nil,
                  CFEqual(focus, try element(app, kAXFocusedUIElementAttribute)) else { return nil }
            _ = try check()
            return CursorContextSnapshot(
                appName: appName, windowTitle: nil, textBeforeCursor: slice?.before,
                selectedText: slice?.selected, textAfterCursor: slice?.after,
                windowVisibleText: visible, elapsedMs: Int(elapsed * 1000),
                source: slice == nil ? .windowFallback : .focusedInput
            )
        }

        func characterCount(_ node: AXUIElement) throws -> Int? {
            guard let value = try attribute(node, kAXNumberOfCharactersAttribute) else { return nil }
            guard let count = value as? Int, count >= 0 else { throw ReadFailure.unavailable }
            return count
        }

        // Inspect capabilities without transferring an unbounded AXValue.
        func lacksValue(_ node: AXUIElement) throws -> Bool {
            try prepare(node)
            var names: CFArray?
            guard AXUIElementCopyAttributeNames(node, &names) == .success,
                  let keys = names as? [String] else { return false }
            _ = try check()
            return !keys.contains(kAXValueAttribute)
        }

        func string(_ node: AXUIElement, range: CFRange) throws -> String {
            var requested = range
            guard let parameter = AXValueCreate(.cfRange, &requested) else { throw ReadFailure.unavailable }
            try prepare(node)
            var result: CFTypeRef?
            let status = AXUIElementCopyParameterizedAttributeValue(
                node, kAXStringForRangeParameterizedAttribute as CFString, parameter, &result
            )
            _ = try check()
            guard status == .success, let text = result as? String, text.utf16.count <= range.length
            else { throw ReadFailure.unavailable }
            return text
        }

        func selection(_ focus: AXUIElement) throws -> CFRange? {
            guard let value = try attribute(focus, kAXSelectedTextRangeAttribute) else { return nil }
            var range = CFRange()
            guard CFGetTypeID(value) == AXValueGetTypeID(),
                  AXValueGetValue(value as! AXValue, .cfRange, &range),
                  range.location >= 0, range.length >= 0 else { throw ReadFailure.unavailable }
            return range
        }

        func windowText(_ window: AXUIElement) throws -> String? {
            var queue = [(window, 0)]
            var index = 0
            var collected: [String] = []
            var remaining = maxFallbackChars
            while index < queue.count, remaining > 0 {
                let (node, depth) = queue[index]
                index += 1
                guard let role = try safeRole(read: { try attribute(node, $0) }) else { continue }
                if role == kAXStaticTextRole {
                    guard let count = try characterCount(node), count > 0 else { continue }
                    let text: String
                    if count <= remaining, let value = try attribute(node, kAXValueAttribute) as? String {
                        text = value
                    } else {
                        text = try string(node, range: CFRange(location: 0, length: min(count, remaining)))
                    }
                    let part = ASRContextComposer.normalizeWhitespace(String(text.prefix(remaining)))
                    if !part.isEmpty, !collected.contains(part) {
                        collected.append(part)
                        remaining -= part.count + 1
                    }
                } else if depth < maxWalkDepth, queue.count < maxWalkNodes,
                          role == kAXWindowRole || mayUseWindow(role: role) {
                    try prepare(node)
                    var children: CFArray?
                    let status = AXUIElementCopyAttributeValues(
                        node, kAXVisibleChildrenAttribute as CFString, 0, maxWalkNodes - queue.count, &children
                    )
                    _ = try check()
                    guard status == .success, let nodes = children as? [AXUIElement] else { continue }
                    for child in nodes.prefix(maxWalkNodes - queue.count) {
                        queue.append((child, depth + 1))
                    }
                }
            }
            return collected.isEmpty ? nil : collected.joined(separator: " ")
        }
    }

    // Keep the two ends of a large selection separate. Padding lets the slicer
    // align the output to composed characters at the edges of the requested range.
    static func boundedSlice(
        count: Int, selection: CFRange?, read: (CFRange) throws -> String
    ) throws -> ASRContextComposer.CursorSlice? {
        guard count > 0 else { return nil }
        let start = selection?.location ?? count
        let length = selection?.length ?? 0
        guard start >= 0, start <= count, length >= 0, length <= count - start else { return nil }
        let end = start + length
        let lower = max(0, start - 276)
        let upper = end + min(116, count - end)
        let firstEnd = length > 136 ? start + 136 : upper
        let first = try read(CFRange(location: lower, length: firstEnd - lower))
        let slice = ASRContextComposer.sliceAroundCursor(
            text: first, selectedUTF16Range: CFRange(location: start - lower, length: min(136, length))
        )
        guard firstEnd < end else { return slice }
        let tail = try read(CFRange(location: end - 16, length: upper - end + 16))
        let after = ASRContextComposer.sliceAroundCursor(
            text: tail, selectedUTF16Range: CFRange(location: 16, length: 0)
        ).after
        return .init(before: slice.before, selected: slice.selected, after: after)
    }

    // Never expand a failed or empty editable field into a scan of its siblings.
    static func mayUseWindow(role: String) -> Bool {
        [kAXGroupRole, kAXScrollAreaRole, "AXWebArea", "AXDocument"].contains(role)
    }
}
