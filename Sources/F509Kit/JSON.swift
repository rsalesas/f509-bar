import Foundation

/// Tolerant JSON access. The router is loose with types (numbers as strings, "1" for true).
public struct JSON: @unchecked Sendable {
    let raw: Any?
    init(_ raw: Any?) { self.raw = raw is NSNull ? nil : raw }
    public init(data: Data) throws { self.init(try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) }

    public subscript(key: String) -> JSON { JSON((raw as? [String: Any])?[key]) }
    public var exists: Bool { raw != nil }
    public var array: [JSON] { (raw as? [Any])?.map(JSON.init) ?? [] }

    public var double: Double? {
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }
    public var int: Int? { double.flatMap { $0.isFinite && abs($0) < 9e18 ? Int($0) : nil } }
    public var bool: Bool? {
        if let n = raw as? NSNumber { return n.boolValue }
        switch (raw as? String)?.lowercased() {
        case "1", "true": return true
        case "0", "false": return false
        default: return nil
        }
    }
    /// Text, with the router's placeholders for "nothing" removed.
    public var text: String? {
        let s: String
        if let v = raw as? String { s = v } else if let n = raw as? NSNumber { s = n.stringValue } else { return nil }
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: "\" ").union(.whitespacesAndNewlines))
        return ["", "--", "-", "null", "unknown"].contains(t.lowercased()) ? nil : t
    }
}
