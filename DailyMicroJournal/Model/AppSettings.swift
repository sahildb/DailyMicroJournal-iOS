import CommonCrypto
import Foundation
import Observation

enum ThemeMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

/// The colours of the app. Light and dark is a separate choice.
enum ColorTheme: String, CaseIterable, Identifiable {
    case warmCream, softSage, blushPink, lavender

    var id: String { rawValue }

    var label: String {
        switch self {
        case .warmCream: "Warm Cream"
        case .softSage: "Soft Sage"
        case .blushPink: "Blush Pink"
        case .lavender: "Lavender"
        }
    }
}

@MainActor
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    var theme: ThemeMode { didSet { defaults.set(theme.rawValue, forKey: Key.theme) } }
    var color: ColorTheme { didSet { defaults.set(color.rawValue, forKey: Key.color) } }
    var reminderOn: Bool { didSet { defaults.set(reminderOn, forKey: Key.reminderOn) } }
    /// Minutes after midnight.
    var reminderMinutes: Int { didSet { defaults.set(reminderMinutes, forKey: Key.reminderMinutes) } }
    /// The Daily Question and Gratitude shortcuts on Home.
    var prompts: Bool { didSet { defaults.set(prompts, forKey: Key.prompts) } }
    var biometric: Bool { didSet { defaults.set(biometric, forKey: Key.biometric) } }
    /// Salted hash of the PIN, nil while the app is not locked.
    private(set) var pinHash: String?
    /// How many digits the PIN has.
    private(set) var pinLength: Int

    var isLocked: Bool { pinHash != nil }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = defaults.string(forKey: Key.theme).flatMap(ThemeMode.init) ?? .system
        color = defaults.string(forKey: Key.color).flatMap(ColorTheme.init) ?? .warmCream
        reminderOn = defaults.bool(forKey: Key.reminderOn)
        reminderMinutes = defaults.object(forKey: Key.reminderMinutes) as? Int ?? 21 * 60
        prompts = defaults.object(forKey: Key.prompts) as? Bool ?? true
        biometric = defaults.bool(forKey: Key.biometric)
        pinHash = defaults.string(forKey: Key.pinHash)
        pinLength = defaults.integer(forKey: Key.pinLength)
    }

    func setPin(_ pin: String) async {
        let hash = await Task.detached { Pin.hash(pin) }.value
        pinLength = pin.count
        pinHash = hash
        defaults.set(hash, forKey: Key.pinHash)
        defaults.set(pin.count, forKey: Key.pinLength)
    }

    func removePin() {
        pinHash = nil
        pinLength = 0
        biometric = false
        defaults.removeObject(forKey: Key.pinHash)
        defaults.removeObject(forKey: Key.pinLength)
    }

    private enum Key {
        static let theme = "theme"
        static let color = "color"
        static let reminderOn = "reminder_on"
        static let reminderMinutes = "reminder_minutes"
        static let pinHash = "pin_hash"
        static let pinLength = "pin_length"
        static let biometric = "biometric"
        static let prompts = "prompts"
    }
}

/// Salted PBKDF2, stored as "salt:hash". The PIN itself is never written to disk.
enum Pin {
    static let lengths = 4...8

    static func hash(_ pin: String) -> String {
        var generator = SystemRandomNumberGenerator()
        let salt = (0..<16).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return "\(Data(salt).base64EncodedString()):\(derive(pin, salt: salt).base64EncodedString())"
    }

    static func matches(_ pin: String, stored: String) -> Bool {
        let parts = stored.split(separator: ":").map { Data(base64Encoded: String($0)) }
        guard parts.count == 2, let salt = parts[0], let expected = parts[1] else { return false }
        let actual = derive(pin, salt: Array(salt))
        guard actual.count == expected.count else { return false }
        // Takes as long for a near miss as for a wild guess.
        return zip(actual, expected).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private static func derive(_ pin: String, salt: [UInt8]) -> Data {
        var key = [UInt8](repeating: 0, count: 32)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), pin, pin.utf8.count, salt, salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 100_000, &key, key.count)
        precondition(status == kCCSuccess, "PBKDF2 failed")
        return Data(key)
    }
}
