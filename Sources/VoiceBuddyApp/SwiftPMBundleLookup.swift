import Foundation
import ObjectiveC.runtime

/// Resolves SwiftPM `Bundle.module` lookups inside packaged macOS `.app` bundles.
///
/// SwiftPM's generated `resource_bundle_accessor.swift` searches
/// `Bundle.main.bundleURL.appendingPathComponent("<Target>.bundle")` (which points
/// to `<App>.app/<Target>.bundle` at the bundle root, where codesign forbids
/// unsealed directories) and then falls back to the compile-time build path.
/// Because `scripts/build.sh` places resource bundles inside `Contents/Resources/`,
/// packaged CI builds crash with `Swift.fatalError` whenever any dependency
/// accesses `Bundle.module` (e.g., `KeyboardShortcuts`, `Hub`, `LaunchAtLogin`).
enum SwiftPMBundleLookup {
    static func fallbackPath(
        forRequestedPath requestedPath: String,
        mainBundleURL: URL,
        resourceURL: URL?,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> String? {
        guard let resourceURL else { return nil }

        let requestedURL = URL(fileURLWithPath: requestedPath)
        let bundleName = requestedURL.lastPathComponent
        guard bundleName.hasSuffix(".bundle"), bundleName.count > ".bundle".count else {
            return nil
        }

        // Compare directories by filesystem identity instead of normalized strings.
        // `standardizedFileURL` resolves symlinks only for path components that exist:
        // for a missing `<App>.app/<Name>.bundle` it can turn the main bundle path
        // `/private/tmp/App.app` into `/tmp/App.app`, while the requested path keeps
        // `/private/tmp/...`, making a string comparison reject a valid lookup.
        guard sameDirectory(requestedURL.deletingLastPathComponent(), mainBundleURL) else {
            return nil
        }

        guard !fileExists(requestedURL.path) else {
            return nil
        }

        let candidates = [
            resourceURL.appendingPathComponent(bundleName),
            mainBundleURL.appendingPathComponent("Contents/Resources").appendingPathComponent(bundleName)
        ]
        for candidate in candidates {
            let path = candidate.path
            guard path != requestedURL.path, fileExists(path) else { continue }
            return path
        }

        return nil
    }

    private static func sameDirectory(_ lhs: URL, _ rhs: URL) -> Bool {
        let manager = FileManager.default
        if let lhsID = manager.fileSystemIdentifier(for: lhs.path),
           let rhsID = manager.fileSystemIdentifier(for: rhs.path) {
            return lhsID == rhsID
        }
        return lhs.standardizedFileURL.path == rhs.standardizedFileURL.path
    }
}

private extension FileManager {
    func fileSystemIdentifier(for path: String) -> NSNumber? {
        guard let attributes = try? attributesOfItem(atPath: path) else { return nil }
        return attributes[.systemFileNumber] as? NSNumber
    }
}

extension Bundle {
    private static let installSwiftPMResourceBundleFallbackOnce: Void = {
        // Warm Bundle.main URLs before exchanging implementations.
        _ = Bundle.main.bundleURL
        _ = Bundle.main.resourceURL

        let originalSelector = NSSelectorFromString("initWithPath:")
        let swizzledSelector = #selector(Bundle.vb_swiftPMInitWithPath(_:))
        guard let originalMethod = class_getInstanceMethod(Bundle.self, originalSelector),
              let swizzledMethod = class_getInstanceMethod(Bundle.self, swizzledSelector)
        else {
            return
        }

        method_exchangeImplementations(originalMethod, swizzledMethod)
    }()

    /// Installs an idempotent `-[NSBundle initWithPath:]` fallback that redirects
    /// missing `<App>.app/<Name>.bundle` lookups to `<App>.app/Contents/Resources/<Name>.bundle`.
    static func installSwiftPMResourceBundleFallback() {
        _ = installSwiftPMResourceBundleFallbackOnce
    }

    @objc private func vb_swiftPMInitWithPath(_ path: String) -> Bundle? {
        let resolvedPath = SwiftPMBundleLookup.fallbackPath(
            forRequestedPath: path,
            mainBundleURL: Bundle.main.bundleURL,
            resourceURL: Bundle.main.resourceURL
        ) ?? path
        return vb_swiftPMInitWithPath(resolvedPath)
    }
}
