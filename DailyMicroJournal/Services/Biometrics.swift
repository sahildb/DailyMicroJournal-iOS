import LocalAuthentication

/// Face ID or Touch ID. It is on top of the PIN, never instead of it.
enum Biometrics {
    enum Status {
        /// Ready to use.
        case ready
        /// The phone has a sensor, but nothing is saved on it, or the app may not use it.
        case notSetUp
        case unavailable
    }

    private static func check() -> (status: Status, type: LABiometryType) {
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) {
            return (.ready, context.biometryType)
        }
        guard context.biometryType != .none else { return (.unavailable, .none) }
        return (.notSetUp, context.biometryType)
    }

    static var status: Status { check().status }

    /// What this phone calls it.
    static var name: String {
        switch check().type {
        case .faceID: "Face ID"
        case .opticID: "Optic ID"
        default: "Touch ID"
        }
    }

    static var symbol: String {
        switch check().type {
        case .faceID: "faceid"
        case .opticID: "opticid"
        default: "touchid"
        }
    }

    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        // The PIN is the way round it, so there is no passcode button.
        context.localizedFallbackTitle = ""
        return (try? await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                                  localizedReason: reason)) ?? false
    }
}
