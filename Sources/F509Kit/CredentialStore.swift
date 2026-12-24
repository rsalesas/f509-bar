import Foundation
import Security

public protocol CredentialStore: Sendable {
    /// nil when none is saved. Throws when one may be saved but can't be read right now.
    func password() throws -> String?
    func save(_ password: String) throws
    func clear()
}

public struct KeychainStore: CredentialStore {
    let service: String
    public init(service: String = "F509Bar") { self.service = service }
    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "admin"]
    }
    public func password() throws -> String? {
        var out: CFTypeRef?
        let q = query.merging([kSecReturnData: true]) { $1 }
        let s = SecItemCopyMatching(q as CFDictionary, &out)
        if s == errSecItemNotFound { return nil }
        guard s == errSecSuccess, let d = out as? Data else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(s)) }
        return String(data: d, encoding: .utf8)
    }
    public func save(_ password: String) throws {
        let new: [CFString: Any] = [kSecValueData: Data(password.utf8), kSecAttrLabel: "F509 router admin password"]
        // Update in place, so a failure never loses the password already there.
        var s = SecItemUpdate(query as CFDictionary, new as CFDictionary)
        if s == errSecItemNotFound { s = SecItemAdd(query.merging(new) { $1 } as CFDictionary, nil) }
        guard s == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(s)) }
    }
    public func clear() { SecItemDelete(query as CFDictionary) }
}
