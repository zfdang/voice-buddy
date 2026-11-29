import Foundation

/// Resolves localized strings from `Localizable.xcstrings` (or compiled `.lproj` bundles)
/// while supporting live in-app switching between `"system"`, `"en"`, and `"zh"`.
enum AppLocalizer {
    private struct XCStringsCatalog: Decodable {
        struct Entry: Decodable {
            struct Localization: Decodable {
                struct StringUnit: Decodable {
                    let value: String
                }
                let stringUnit: StringUnit?
            }
            let localizations: [String: Localization]?
        }
        let strings: [String: Entry]
    }

    private static let resourceBundleName = "VoiceBuddy_VoiceBuddyApp.bundle"

    /// Locates the SwiftPM resource bundle without evaluating `Bundle.module` first.
    /// A packaged app keeps the bundle in `Contents/Resources`, while `swift test`
    /// and development builds keep it next to the build products.
    private static let resourceBundle: Bundle? = {
        let manager = FileManager.default
        let roots = [
            Bundle.main.resourceURL,
            Bundle.main.bundleURL.appendingPathComponent("Contents/Resources"),
            Bundle.main.bundleURL
        ]
        for root in roots.compactMap({ $0 }) {
            let path = root.appendingPathComponent(resourceBundleName).path
            if manager.fileExists(atPath: path), let bundle = Bundle(path: path) {
                return bundle
            }
        }
        return Bundle.module
    }()

    private static let catalogStrings: [String: [String: String]] = {
        guard let url = resourceBundle?.url(forResource: "Localizable", withExtension: "xcstrings"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(XCStringsCatalog.self, from: data) else {
            return [:]
        }
        var table: [String: [String: String]] = [:]
        for (key, entry) in decoded.strings {
            guard let localizations = entry.localizations else { continue }
            var langMap: [String: String] = [:]
            for (lang, loc) in localizations {
                if let val = loc.stringUnit?.value {
                    langMap[lang] = val
                }
            }
            table[key] = langMap
        }
        return table
    }()

    static func isChinese(interfaceLanguage: String, preferredLanguages: [String] = Locale.preferredLanguages) -> Bool {
        interfaceLanguage == "zh" || (interfaceLanguage == "system" && preferredLanguages.first?.hasPrefix("zh") == true)
    }

    static func string(_ key: String, interfaceLanguage: String, bundle: Bundle? = nil) -> String {
        let useChinese = isChinese(interfaceLanguage: interfaceLanguage)
        let targetLang = useChinese ? "zh-Hans" : "en"
        let resolvedBundle = bundle ?? resourceBundle

        // 1. Prefer compiled `.lproj` when built via Xcode IDE.
        if let lprojPath = resolvedBundle?.path(forResource: targetLang, ofType: "lproj"),
           let lprojBundle = Bundle(path: lprojPath) {
            let localized = lprojBundle.localizedString(forKey: key, value: nil, table: nil)
            if localized != key || !useChinese {
                return localized
            }
        }

        // 2. Use parsed `Localizable.xcstrings` catalog (standard SwiftPM CLI resource bundle).
        if resolvedBundle === resourceBundle,
           let value = catalogStrings[key]?[targetLang] {
            return value
        }
        return key
    }

    static func formatted(_ key: String, interfaceLanguage: String, _ args: CVarArg...) -> String {
        let format = string(key, interfaceLanguage: interfaceLanguage)
        return String(format: format, arguments: args)
    }

    static func choose(en: String, zh: String, interfaceLanguage: String) -> String {
        isChinese(interfaceLanguage: interfaceLanguage) ? zh : en
    }

    static var catalogCountForTesting: Int {
        catalogStrings.count
    }
}
