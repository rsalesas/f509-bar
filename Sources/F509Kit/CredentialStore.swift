import Foundation
import Security

public protocol CredentialStore: Sendable {
    func password() -> String?
    func save(_ password: String) throws
    func clear()
}

public struct KeychainStore: CredentialStore {
    let service: String
    public init(service: String = "F509Bar") { self.service = service }
    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "admin"]
    }
    public func password() -> String? {
        var out: CFTypeRef?
        let q = query.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    public func save(_ password: String) throws {
        clear()
        let q = query.merging([kSecValueData: Data(password.utf8), kSecAttrLabel: "F509 router admin password"]) { $1 }
        let s = SecItemAdd(q as CFDictionary, nil)
        guard s == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(s)) }
    }
    public func clear() { SecItemDelete(query as CFDictionary) }
}
