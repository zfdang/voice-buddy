import XCTest
@testable import VoiceBuddyApp

final class SwiftPMBundleLookupTests: XCTestCase {
    func testRedirectsMissingAppRootBundleToContentsResources() {
        let mainURL = URL(fileURLWithPath: "/Applications/Voice Buddy.app")
        let resourceURL = URL(fileURLWithPath: "/Applications/Voice Buddy.app/Contents/Resources")
        let requested = "/Applications/Voice Buddy.app/KeyboardShortcuts_KeyboardShortcuts.bundle"
        let expected = "/Applications/Voice Buddy.app/Contents/Resources/KeyboardShortcuts_KeyboardShortcuts.bundle"

        let resolved = SwiftPMBundleLookup.fallbackPath(
            forRequestedPath: requested,
            mainBundleURL: mainURL,
            resourceURL: resourceURL,
            fileExists: { $0 == expected }
        )

        XCTAssertEqual(resolved, expected)
    }

    func testRedirectsWhenRequestedPathUsesSymlinkedParentDirectory() throws {
        let manager = FileManager.default
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("VoiceBuddyBundleLookup-\(UUID().uuidString)")
        let app = root.appendingPathComponent("Voice Buddy.app")
        let resources = app.appendingPathComponent("Contents/Resources")
        let bundleName = "VoiceBuddy_VoiceBuddyApp.bundle"
        let expected = resources.appendingPathComponent(bundleName).path
        defer { try? manager.removeItem(at: root) }

        try manager.createDirectory(at: resources.appendingPathComponent(bundleName), withIntermediateDirectories: true)
        let linkedRoot = root.appendingPathComponent("linked")
        try manager.createSymbolicLink(at: linkedRoot, withDestinationURL: root)
        let appAlias = root.appendingPathComponent("Alias.app")
        try manager.createSymbolicLink(at: appAlias, withDestinationURL: app)

        // The requested bundle does not exist, so standardizedFileURL cannot resolve
        // the symlink in its parent directory; the main bundle URL can.
        let requested = linkedRoot.appendingPathComponent("Voice Buddy.app")
            .appendingPathComponent(bundleName).path
        let resolved = SwiftPMBundleLookup.fallbackPath(
            forRequestedPath: requested,
            mainBundleURL: app,
            resourceURL: resources
        )

        XCTAssertEqual(resolved, expected)
        XCTAssertEqual(
            SwiftPMBundleLookup.fallbackPath(
                forRequestedPath: appAlias.appendingPathComponent(bundleName).path,
                mainBundleURL: app,
                resourceURL: resources
            ),
            expected
        )
    }

    func testDoesNotRedirectIdenticalInodesFromDifferentVolumes() throws {
        let manager = FileManager.default
        let mainURL = URL(fileURLWithPath: "/")
        let externalURL = URL(fileURLWithPath: "/System/Volumes/Preboot")
        guard let main = try? manager.attributesOfItem(atPath: mainURL.path),
              let external = try? manager.attributesOfItem(atPath: externalURL.path),
              let inode = main[.systemFileNumber] as? NSNumber,
              inode == external[.systemFileNumber] as? NSNumber,
              let mainVolume = main[.systemNumber] as? NSNumber,
              let externalVolume = external[.systemNumber] as? NSNumber,
              mainVolume != externalVolume else {
            throw XCTSkip("Requires two mounted volumes with identical root inodes")
        }

        let resources = mainURL.appendingPathComponent("Contents/Resources")
        let bundleName = "VoiceBuddy_VoiceBuddyApp.bundle"
        XCTAssertNil(SwiftPMBundleLookup.fallbackPath(
            forRequestedPath: externalURL.appendingPathComponent(bundleName).path,
            mainBundleURL: mainURL,
            resourceURL: resources,
            fileExists: { $0 == resources.appendingPathComponent(bundleName).path }
        ))
    }

    func testDoesNotRedirectWhenRequestedBundleAlreadyExistsAtRoot() {
        let mainURL = URL(fileURLWithPath: "/tmp/Build/Products")
        let resourceURL = URL(fileURLWithPath: "/tmp/Build/Products/Contents/Resources")
        let requested = "/tmp/Build/Products/KeyboardShortcuts_KeyboardShortcuts.bundle"

        let resolved = SwiftPMBundleLookup.fallbackPath(
            forRequestedPath: requested,
            mainBundleURL: mainURL,
            resourceURL: resourceURL,
            fileExists: { _ in true }
        )

        XCTAssertNil(resolved)
    }

    func testDoesNotRedirectNonBundleOrNestedOrExternalPaths() {
        let mainURL = URL(fileURLWithPath: "/Applications/Voice Buddy.app")
        let resourceURL = URL(fileURLWithPath: "/Applications/Voice Buddy.app/Contents/Resources")

        XCTAssertNil(
            SwiftPMBundleLookup.fallbackPath(
                forRequestedPath: "/Applications/Voice Buddy.app/Contents/Info.plist",
                mainBundleURL: mainURL,
                resourceURL: resourceURL,
                fileExists: { $0.contains("/Contents/Resources/") }
            )
        )
        XCTAssertNil(
            SwiftPMBundleLookup.fallbackPath(
                forRequestedPath: "/Applications/Voice Buddy.app/Contents/Subdir/Foo.bundle",
                mainBundleURL: mainURL,
                resourceURL: resourceURL,
                fileExists: { $0.contains("/Contents/Resources/") }
            )
        )
        XCTAssertNil(
            SwiftPMBundleLookup.fallbackPath(
                forRequestedPath: "/tmp/Other.bundle",
                mainBundleURL: mainURL,
                resourceURL: resourceURL,
                fileExists: { $0.contains("/Contents/Resources/") }
            )
        )
    }

    func testDoesNotRedirectWhenResourceBundleAlsoMissing() {
        let mainURL = URL(fileURLWithPath: "/Applications/Voice Buddy.app")
        let resourceURL = URL(fileURLWithPath: "/Applications/Voice Buddy.app/Contents/Resources")

        let resolved = SwiftPMBundleLookup.fallbackPath(
            forRequestedPath: "/Applications/Voice Buddy.app/Missing_Missing.bundle",
            mainBundleURL: mainURL,
            resourceURL: resourceURL,
            fileExists: { _ in false }
        )

        XCTAssertNil(resolved)
    }

    func testInstalledSwizzleSafelyHandlesMissingPathWithoutCrash() {
        Bundle.installSwiftPMResourceBundleFallback()
        XCTAssertNil(Bundle(path: "/nonexistent/KeyboardShortcuts_KeyboardShortcuts.bundle"))
    }
}
