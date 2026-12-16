import XCTest
@testable import F509Kit

final class ParsingTests: XCTestCase {
    func j(_ s: String) -> JSON { try! JSON(data: Data(s.utf8)) }

    func testPasswordEncodingMatchesWebPage() {
        XCTAssertEqual(RouterClient.encode("Ab1"), "004100620031")
        XCTAssertEqual(RouterClient.encode("é😀"), "00E91F600")
    }
    func testSIMStates() {
        func link(_ sim: String) -> LinkState {
            Snapshot(internet: j("{\"sim\":\(sim),\"internet\":{}}"), bands: nil, battery: nil, traffic: nil).link
        }
        XCTAssertEqual(link(#"{"sim_status_value":8,"current_slot":0}"#), .connected)
        XCTAssertEqual(link(#"{"sim_status_value":"6"}"#), .disconnected)
        XCTAssertEqual(link(#"{"sim_status_value":8,"current_slot":-1}"#), .noSIM)
        XCTAssertEqual(link(#"{"sim_status_value":8,"is_data_limited":true}"#), .dataLimitReached)
        XCTAssertEqual(link(#"{}"#), .other(nil))
    }
    /// Response shapes as sent by a real F509 (firmware 1.01.01WW), with made-up values.
    func testRealRouterResponses() {
        let s = Snapshot(
            internet: j(#"{"internet":{"connected_time":"5400","data_roaming_enable":true,"network_type":"4G"},"sim":{"connect_status":4,"current_slot":1,"is_data_limited":false,"is_support_ESIM":true,"network_roaming_status":true,"operator_name":"Example Mobile","rsrp":0,"signal_strength":4,"sim_status":"Connected","sim_status_value":8}}"#),
            bands: j(#"{"band_Infos":[{"bands":[20],"bandwidth":20000,"networkType":"LTE","rsrp":-79,"rsrq":-5,"rssi":-75,"sinr":29}],"is_5G_plus":false}"#),
            battery: j(#"{"power_save_mode":true,"remaining_charge":99,"status":"0"}"#),
            traffic: j(#"{"data_limit":0,"data_usage":2147483648,"downlink_rate":"3.2 KB/s","monthly_data_statistics":0,"monthly_data_usage":2147480000,"monthly_total_allowance":0,"start_date":1,"uplink_rate":"1.1 KB/s"}"#))
        XCTAssertEqual(s.link, .connected); XCTAssertEqual(s.connectedSeconds, 5400); XCTAssertTrue(s.isRoaming)
        XCTAssertEqual(s.bands.first?.name, "B20"); XCTAssertEqual(s.quality, .excellent); XCTAssertEqual(s.bars, 4)
        XCTAssertEqual(s.battery, Battery(j(#"{"remaining_charge":"99","status":0}"#)))
        XCTAssertEqual(s.traffic?.monthlyEnabled, false); XCTAssertEqual(s.traffic?.downlink, "3.2 KB/s")
        XCTAssertEqual(s.traffic?.totalBytes.map(Format.bytes), "2.00 GB")
    }
    func testZeroSignalMeansNotMeasured() {
        let b = Band(j(#"{"bands":[78],"networkType":"NR","rsrp":0,"sinr":0,"bandwidth":100000}"#))
        XCTAssertEqual(b.name, "n78"); XCTAssertNil(b.rsrp); XCTAssertNil(b.quality); XCTAssertEqual(b.bandwidthMHz, 100)
    }
    func testQualityIsTheWeakerMeasure() {
        XCTAssertEqual(Quality.rate(rsrp: -80, sinr: -3), .poor)
        XCTAssertEqual(Quality.rate(rsrp: -94, sinr: 14), .good)
        XCTAssertNil(Quality.rate(rsrp: nil, sinr: nil))
    }
    func testOnlyPrivateAddressesAreProbed() {
        XCTAssertTrue(Discovery.isPrivate("192.168.125.1")); XCTAssertFalse(Discovery.isPrivate("8.8.8.8"))
        XCTAssertTrue(Discovery.candidates().contains(Discovery.factoryAddress))
    }
}
