import Foundation
import ObjectiveC
import PistaSolKit

/// The app's own language choice; "system" follows the iPhone's language list.
enum AppLanguage: String, CaseIterable, Identifiable {
    // pt is Brazilian Portuguese, for Portugal too: the general code is found by whoever reads either
    case system, en, es, ca, pt, uk

    var id: String { rawValue }

    /// Each language is named in itself, as language pickers usually do.
    var nativeName: String {
        switch self {
        case .system: String(localized: "Same as iPhone", bundle: .app)
        case .en: "English"
        case .es: "Español"
        case .ca: "Català"
        case .pt: "Português (Brasil)"
        case .uk: "Українська"
        }
    }

    static let storageKey = "PSLanguage"

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .system
    }

    /// The language to start in. The iPhone's Settings have a choice of language for the app too, which the system
    /// keeps where the app keeps its own: whichever was made last holds.
    static func atLaunch() -> AppLanguage {
        let defaults = UserDefaults.standard
        let stored = Bundle.main.bundleIdentifier.flatMap(defaults.persistentDomain(forName:)) ?? [:]
        let inSettings = (stored["AppleLanguages"] as? [String])?.first
        var language = current
        // an app's own choice is written to both: when the two differ, the iPhone's is the newer
        if language != .system, language.rawValue == stored[storageKey] as? String, !language.isWritten(inSettings) {
            language = .system
            defaults.set(language.rawValue, forKey: storageKey)
        }
        // following the iPhone, the app has started in the right language already
        if language != .system { language.apply() }
        return language
    }

    /// Whether a language tag names this language, with a region after it ("uk-ES") or without.
    private func isWritten(_ tag: String?) -> Bool {
        guard let tag else { return false }
        return tag == rawValue || tag.hasPrefix(rawValue + "-")
    }

    /// Locale for formatting dates and numbers in the chosen language.
    var locale: Locale { self == .system ? .autoupdatingCurrent : Locale(identifier: rawValue) }

    /// Switches every localized string lookup in the app to this language right away, and keeps it for the next launch.
    func apply() {
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
        if self == .system {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            // the strings the app launched with may be another language's: look up the iPhone's own list
            // (with the app's choice removed, the defaults answer with the system's)
            let iPhone = UserDefaults.standard.stringArray(forKey: "AppleLanguages") ?? Locale.preferredLanguages
            let code = Bundle.preferredLocalizations(from: Bundle.main.localizations, forPreferences: iPhone)
                .first { $0 != "Base" }
            LanguageBundle.install(code)
        } else {
            UserDefaults.standard.set([rawValue], forKey: "AppleLanguages")
            LanguageBundle.install(rawValue)
        }
    }
}

nonisolated(unsafe) private var overrideKey: UInt8 = 0

extension Bundle {
    /// Strings for the language chosen in Settings; pass to String(localized:bundle:), which ignores Bundle.main's override.
    static var app: Bundle {
        (objc_getAssociatedObject(Bundle.main, &overrideKey) as? Bundle) ?? .main
    }
}

/// Bundle.main answers string lookups from the chosen .lproj, so SwiftUI Text and String(localized:) follow the in-app choice.
private final class LanguageBundle: Bundle, @unchecked Sendable {
    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        if let bundle = objc_getAssociatedObject(self, &overrideKey) as? Bundle {
            return bundle.localizedString(forKey: key, value: value, table: tableName)
        }
        return super.localizedString(forKey: key, value: value, table: tableName)
    }

    static func install(_ code: String?) {
        if !(Bundle.main is LanguageBundle) { object_setClass(Bundle.main, LanguageBundle.self) }
        let target = code.flatMap { Bundle.main.path(forResource: $0, ofType: "lproj") }.flatMap(Bundle.init(path:))
        objc_setAssociatedObject(Bundle.main, &overrideKey, target, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
}

extension CityEntry {
    /// The size of its download, in the app's language (the system's formatter keeps to the one the app started in).
    var sizeText: String {
        Int64(totalBytes).formatted(.byteCount(style: .file).locale(AppLanguage.current.locale))
    }
}
