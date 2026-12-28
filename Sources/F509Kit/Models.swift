import Foundation

public enum LinkState: Sendable, Equatable {
    case connected, noService, radioOff, disconnected, noSIM, simLocked, dataLimitReached, other(Int?)

    public var label: String {
        switch self {
        case .connected: "Connected"
        case .noService: "No service"
        case .radioOff: "Radio off"
        case .disconnected: "Disconnected"
        case .noSIM: "No SIM"
        case .simLocked: "SIM locked"
        case .dataLimitReached: "Data limit reached"
        case .other(let code): code.map { "Not connected (status \($0))" } ?? "Unknown"
        }
    }
}

public enum Quality: Int, Sendable, Comparable {
    case poor, fair, good, excellent
    public static func < (a: Quality, b: Quality) -> Bool { a.rawValue < b.rawValue }
    public var label: String { ["Poor", "Fair", "Good", "Excellent"][rawValue] }

    /// The weaker of signal power (RSRP, dBm) and signal cleanliness (SINR, dB).
    public static func rate(rsrp: Double?, sinr: Double?) -> Quality? {
        func grade(_ v: Double, _ steps: [Double]) -> Quality { Quality(rawValue: steps.filter { v >= $0 }.count)! }
        return [rsrp.map { grade($0, [-110, -100, -85]) }, sinr.map { grade($0, [0, 10, 20]) }].compactMap { $0 }.min()
    }
}

public struct Band: Sendable, Equatable {
    public var name: String
    public var technology: String?
    public var bandwidthMHz: Double?
    public var rsrp, rsrq, sinr: Double?
    public var quality: Quality? { Quality.rate(rsrp: rsrp, sinr: sinr) }

    init(_ j: JSON) {
        let tech = j["networkType"].text
        let numbers = j["bands"].array.isEmpty ? [j["bands"].text].compactMap { $0 } : j["bands"].array.compactMap(\.text)
        let prefix = tech == "NR" ? "n" : tech == "LTE" ? "B" : ""
        name = numbers.isEmpty ? "–" : numbers.map { prefix + $0 }.joined(separator: " + ")
        technology = tech == "NR" ? "5G" : tech
        // The router reports 0 for "not measured", as its own web page treats it.
        func measured(_ k: String) -> Double? { j[k].double.flatMap { $0 == 0 || abs($0) > 1000 ? nil : $0 } }
        bandwidthMHz = j["bandwidth"].double.flatMap { $0 > 0 ? $0 / 1000 : nil }
        rsrp = measured("rsrp"); rsrq = measured("rsrq"); sinr = measured("sinr")
    }
}

public struct Battery: Sendable, Equatable {
    public var percent: Int?
    public var charging: Bool
    init(_ j: JSON) {
        percent = j["remaining_charge"].int.map { min(100, max(0, $0)) }
        charging = j["status"].text == "1"
    }
}

public struct Traffic: Sendable, Equatable {
    public var uplink, downlink: String?
    public var totalBytes: Double?
    public var monthlyEnabled: Bool
    public var monthlyBytes, monthlyAllowance: Double?
    public var resetDay: Int?

    init(_ j: JSON) {
        uplink = Self.rate(j["uplink_rate"]); downlink = Self.rate(j["downlink_rate"])
        totalBytes = j["data_usage"].double
        monthlyEnabled = j["monthly_data_statistics"].bool ?? false
        monthlyBytes = j["monthly_data_usage"].double
        monthlyAllowance = (j["data_limit"].bool ?? false) ? j["monthly_total_allowance"].double.flatMap { $0 > 0 ? $0 : nil } : nil
        resetDay = j["start_date"].int
    }
    /// The router's page prints these as they come, so text carries its own unit.
    static func rate(_ j: JSON) -> String? { j.text }
}

public struct ESIM: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var carrier: String?
    public var iccidTail: String?
    public var enabled: Bool
    init(_ j: JSON, index: Int) {
        id = j["profile_id"].text ?? "\(index)"
        carrier = j["carrier_name"].text
        name = j["nickname"].text ?? carrier ?? "eSIM \(index + 1)"
        iccidTail = j["iccid"].text.map { String($0.suffix(4)) }
        enabled = j["state"].text == "enabled"
    }
}

/// A choice of mobile networks, from the router's own list.
public struct NetworkMode: Sendable, Equatable, Identifiable {
    /// The number the router expects when setting the mode. It reports the mode in use with other numbers.
    public let id: Int
    public let label: String

    init?(_ j: JSON) {
        guard let id = j["value"].int, let entry = j["entry"].text else { return nil }
        self.id = id
        label = switch id {
        case 28: "Automatic (5G, 4G, 3G)"
        case 1002: "5G SA Only"
        case 12: "4G and 3G"
        case 0: "3G Only"
        default: entry
        }
    }
    /// From the router's page, except 11, seen on a real F509, and 28, which follows Android's numbering.
    static func id(reported: Int) -> Int? {
        [31: 28, 28: 28, 23: 1002, 24: 1001, 12: 12, 11: 11, 2: 0][reported]
    }
}

public struct Snapshot: Sendable, Equatable {
    public var link: LinkState
    public var operatorName: String?
    public var networkType: String?
    public var bars: Int?
    public var isRoaming: Bool
    /// 0 is the first SIM, 1 the second, which is the eSIM on the F509 seen so far.
    public var simSlot: Int?
    public var connectedSeconds: Int?
    public var supportsESIM: Bool
    public var bands: [Band]
    public var modes: [NetworkMode]
    /// The router's number for the mode in use, which may be one we don't know.
    public var reportedMode: Int?
    public var mode: NetworkMode? { reportedMode.flatMap(NetworkMode.id(reported:)).flatMap { id in modes.first { $0.id == id } } }
    public var battery: Battery?
    public var traffic: Traffic?
    public var quality: Quality? { link == .connected ? bands.first?.quality : nil }

    public init(internet j: JSON, bands b: JSON?, battery: JSON?, traffic: JSON?) {
        let sim = j["sim"], net = j["internet"]
        operatorName = sim["operator_name"].text
        networkType = net["network_type"].text
        bars = sim["signal_strength"].int.map { min(4, max(0, $0)) }
        isRoaming = sim["network_roaming_status"].bool ?? false
        simSlot = sim["current_slot"].int
        connectedSeconds = net["connected_time"].int
        supportsESIM = sim["is_support_ESIM"].bool ?? false
        bands = (b?["band_Infos"].array ?? []).map(Band.init)
        modes = net["networkType_map_list"].array.compactMap(NetworkMode.init)
        reportedMode = net["network_mode_value"].int
        self.battery = battery.map(Battery.init)
        self.traffic = traffic.map(Traffic.init)
        // Codes as interpreted by the router's own dashboard.
        if sim["is_data_limited"].bool == true { link = .dataLimitReached }
        else if sim["current_slot"].int == -1 { link = .noSIM }
        else {
            switch sim["sim_status_value"].int {
            case 8: link = .connected
            case 1, 10: link = .noService
            case 3: link = .radioOff
            case 6: link = .disconnected
            case let code: link = .other(code)
            }
        }
    }
}

public enum Format {
    /// Binary units, matching the router's own page.
    public static func bytes(_ b: Double) -> String {
        let gb = b / 1_073_741_824
        return gb >= 1 ? String(format: "%.2f GB", gb) : String(format: "%.1f MB", b / 1_048_576)
    }
    public static func duration(_ s: Int) -> String {
        let d = s / 86400, h = s % 86400 / 3600, m = s % 3600 / 60
        return d > 0 ? "\(d)d \(h)h" : h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}
