import Foundation
#if canImport(LocalAuthentication)
import LocalAuthentication
#endif

@MainActor
public final class BiometricAuthService {
    public init() {}

    public var biometryDisplayName: String {
        #if canImport(LocalAuthentication)
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        switch context.biometryType {
        case .faceID:
            return "Face ID"
        case .touchID:
            return "Touch ID"
        case .opticID:
            return "Optic ID"
        case .none:
            return "Cihaz Parolası"
        @unknown default:
            return "Biyometrik Kilit"
        }
        #else
        return "Cihaz Parolası"
        #endif
    }

    public func authenticate(reason: String = "PrismTV erişimi için kimliğinizi doğrulayın.") async -> Bool {
        #if canImport(LocalAuthentication)
        let context = LAContext()
        context.localizedCancelTitle = "Vazgeç"
        var authError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) else {
            return true
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
        #else
        return true
        #endif
    }
}
