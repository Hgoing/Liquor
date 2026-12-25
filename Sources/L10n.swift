// L10n: English / Korean localization (follows macOS system language by default; live-switchable).
import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case en
    case ko
    var id: String { rawValue }
}

enum L10n {
    private static let lock = NSLock()
    private static var _mode: AppLanguage = {
        if let env = ProcessInfo.processInfo.environment["LIQUOR_LANG"]?.lowercased(),
           let parsed = AppLanguage(rawValue: env) { return parsed }
        if let saved = UserDefaults.standard.string(forKey: "appLanguage"),
           let parsed = AppLanguage(rawValue: saved) { return parsed }
        return .system
    }()

    static var mode: AppLanguage {
        get { lock.lock(); defer { lock.unlock() }; return _mode }
        set {
            lock.lock(); _mode = newValue; lock.unlock()
            UserDefaults.standard.set(newValue.rawValue, forKey: "appLanguage")
        }
    }

    static var isKorean: Bool {
        switch mode {
        case .ko: return true
        case .en: return false
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return preferred.hasPrefix("ko")
        }
    }
}

/// Returns English or Korean copy according to active language (English on non-Korean macOS).
@inline(__always)
func L(_ en: String, _ ko: String) -> String {
    L10n.isKorean ? ko : en
}
