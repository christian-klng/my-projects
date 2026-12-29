import Foundation
import Security

/// Passwords in the user's login keychain.
enum Keychain {
    private static let service = Bundle.main.bundleIdentifier ?? "My Projects"

    static func password(for account: String) throws -> String? {
        var query = query(for: account)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return (result as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Saves the password, or removes it for `nil`.
    static func setPassword(_ password: String?, for account: String) throws {
        let query = query(for: account)
        guard let password else {
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecItemNotFound { try check(status) }
            return
        }
        let value = [kSecValueData: Data(password.utf8)] as CFDictionary
        let status = SecItemUpdate(query as CFDictionary, value)
        if status == errSecItemNotFound {
            try check(SecItemAdd(query.merging([kSecValueData: Data(password.utf8)]) { $1 } as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    private static func query(for account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    private static func check(_ status: OSStatus) throws {
        guard status != errSecSuccess else { return }
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
            NSLocalizedDescriptionKey: SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)",
        ])
    }
}
