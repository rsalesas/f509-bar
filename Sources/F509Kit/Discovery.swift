import Foundation
import SystemConfiguration

public enum Discovery {
    public static let factoryAddress = "192.168.125.1"

    /// The gateway of every active network, then the factory address.
    public static func candidates() -> [String] {
        var out: [String] = []
        if let store = SCDynamicStoreCreate(nil, "F509Bar" as CFString, nil, nil) {
            let services = SCDynamicStoreCopyKeyList(store, "State:/Network/Service/.*/IPv4" as CFString) as? [String] ?? []
            for key in ["State:/Network/Global/IPv4"] + services {
                if let d = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any], let r = d["Router"] as? String { out.append(r) }
            }
        }
        out.append(factoryAddress)
        var seen = Set<String>()
        return out.filter { isPrivate($0) && seen.insert($0).inserted }
    }

    /// Never probe a public address: a router is always on a private one.
    static func isPrivate(_ ip: String) -> Bool {
        let p = ip.split(separator: ".").compactMap { Int($0) }
        guard p.count == 4 else { return false }
        return p[0] == 10 || (p[0] == 172 && (16...31).contains(p[1])) || (p[0] == 192 && p[1] == 168)
    }
}
