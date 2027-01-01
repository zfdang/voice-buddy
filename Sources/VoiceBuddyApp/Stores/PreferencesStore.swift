import Foundation
import KeyboardShortcuts
import Observation
import VoiceBuddyCore

/// Owns persisted user preferences and live localization helpers.
@MainActor
@Observable
final class PreferencesStore {
    private let defaultsKey: String
    private let defaults: UserDefaults

    @ObservationIgnored var onPreferencesChanged: ((Preferences, Preferences) -> Void)?

    var preferences: Preferences {
        didSet {
            save()
            onPreferencesChanged?(oldValue, preferences)
        }
    }

    init(
        defaults: UserDefaults = .standard,
        defaultsKey: String = "VoiceBuddy.preferences",
        dictationShortcut: KeyboardShortcuts.Name = .toggleDictation
    ) {
        self.defaults = defaults
        self.defaultsKey = defaultsKey
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(Preferences.self, from: data) else {
            self.preferences = Preferences()
            return
        }
        self.preferences = decoded

        // Only former Fn users need a fallback. Saving drops the legacy flag so
        // clearing the shortcut later remains an intentional, persistent choice.
        struct LegacyShortcut: Decodable { let useFnKey: Bool }
        if (try? JSONDecoder().decode(LegacyShortcut.self, from: data))?.useFnKey == true {
            if dictationShortcut.shortcut == nil {
                KeyboardShortcuts.reset(dictationShortcut)
            }
            save()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(preferences) {
            defaults.set(data, forKey: defaultsKey)
        }
    }

    func t(_ key: String) -> String {
        AppLocalizer.string(key, interfaceLanguage: preferences.interfaceLanguage)
    }

    func formatted(_ key: String, _ args: CVarArg...) -> String {
        let template = AppLocalizer.string(key, interfaceLanguage: preferences.interfaceLanguage)
        return String(format: template, arguments: args)
    }

    func label(_ en: String, _ zh: String) -> String {
        AppLocalizer.choose(en: en, zh: zh, interfaceLanguage: preferences.interfaceLanguage)
    }
}
