import XCTest
@testable import F509Bar
@testable import UpdateKit

@MainActor final class UpdatePrivacyTests: XCTestCase {
    /// The whole of what an update check says about the person running it.
    func testUpdateCheckSendsOnlyVersions() {
        let ua = Updates.configuration.userAgentValue(for: .check) ?? ""
        XCTAssertNotNil(ua.wholeMatch(of: /F509Bar\/\S+ \((build \S+; )?macOS [0-9.]+\) UpdateKit \(check(; first [a-z ]+)?\)/), ua)
    }
    func testUpdatesGoOnlyToOurHostOverHTTPS() {
        let u = Updates.configuration.manifestURL
        XCTAssertEqual(u.scheme, "https"); XCTAssertEqual(u.host(), "dl.salesas.com"); XCTAssertNil(u.query())
    }
}
