import XCTest
@testable import F509Kit

final class MemoryStore: CredentialStore, @unchecked Sendable {
    var value: String?
    var unreadable = false
    func password() throws -> String? { if unreadable { throw CocoaError(.fileReadUnknown) }; return value }
    func save(_ p: String) throws { value = p }
    func clear() { value = nil }
}

/// Runs against tools/mock_router.py; start it with tools/test.sh.
@MainActor final class MonitorTests: XCTestCase {
    static let a = "127.0.0.1:18443", b = "127.0.0.1:18444"

    func make(_ hosts: [String], store: MemoryStore = MemoryStore(), suite: String = UUID().uuidString, retryDelay: TimeInterval = 0) -> Monitor {
        let name = "F509Test-\(suite)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return Monitor(credentials: store, defaults: UserDefaults(suiteName: name)!, candidates: { hosts }, retryDelay: retryDelay, modePoll: 0.01)
    }
    override func setUp() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["F509_MOCK"] == nil, "run tools/test.sh")
    }

    func testFindsSignsInAndReads() async throws {
        let store = MemoryStore(), m = make(["127.0.0.1:9", Self.a], store: store)
        await m.tick()
        XCTAssertEqual(m.phase, .needsPassword(nil)); XCTAssertEqual(m.host, Self.a)
        await m.signIn("test-password")
        XCTAssertEqual(m.phase, .online); XCTAssertEqual(store.value, "test-password")
        XCTAssertEqual(m.snapshot?.link, .connected)
        XCTAssertEqual(m.snapshot?.battery?.percent, 76)
        XCTAssertEqual(m.snapshot?.bands.map(\.name), ["B3", "n78"])
        XCTAssertEqual(m.activeESIM?.name, "Travel")
    }
    func testNotFound() async {
        let m = make(["127.0.0.1:9"]); await m.tick(); XCTAssertEqual(m.phase, .notFound)
    }
    func testWrongPasswordIsNeverRetriedOrSaved() async {
        let store = MemoryStore(), m = make([Self.a], store: store)
        await m.signIn("wrong")
        guard case .needsPassword(let why?) = m.phase else { return XCTFail("\(m.phase)") }
        XCTAssertTrue(why.contains("left")); XCTAssertNil(store.value)
        await m.tick()
        XCTAssertEqual(m.phase, .needsPassword(why))
    }
    func testStepsAsideWhenSomeoneElseSignsIn() async throws {
        let m = make([Self.a]); await m.signIn("test-password"); XCTAssertEqual(m.phase, .online)
        _ = try? await RouterClientKick.kick(Self.a)
        await m.tick()
        guard case .sessionTaken = m.phase else { return XCTFail("\(m.phase)") }
        await m.tick()
        guard case .sessionTaken = m.phase else { return XCTFail("signed back in too early") }
        m.reconnect(); await m.tick()
        XCTAssertEqual(m.phase, .online)
    }
    func testRouterRestartKeepsThePassword() async throws {
        for attemptsLeft in ["", "4"] {
            let store = MemoryStore(), m = make([Self.a], store: store)
            await m.signIn("test-password"); XCTAssertEqual(m.phase, .online)
            try await RouterClientKick.kick(Self.a, "boot" + attemptsLeft)
            await m.tick(); m.reconnect(); await m.tick()
            guard case .signInDelayed = m.phase else { XCTFail("\(m.phase)"); continue }
            XCTAssertEqual(store.value, "test-password")
            try await RouterClientKick.kick(Self.a, "ready")
            await m.tick()
            XCTAssertEqual(m.phase, .online)
        }
    }
    func testRefusedSavedPasswordStopsBeforeLockingButIsKept() async throws {
        let store = MemoryStore(), m = make([Self.a], store: store)
        await m.signIn("test-password")
        try await RouterClientKick.kick(Self.a, "boot2")
        await m.tick(); m.reconnect(); await m.tick()
        guard case .needsPassword = m.phase else { return XCTFail("\(m.phase)") }
        XCTAssertTrue(m.hasSavedPassword)
        try await RouterClientKick.kick(Self.a, "ready")
        m.useSavedPassword(); await m.tick()
        XCTAssertEqual(m.phase, .online)
    }
    func testUnreadableKeychainIsNotAMissingPassword() async throws {
        let store = MemoryStore(), m = make([Self.a], store: store)
        await m.signIn("test-password")
        store.unreadable = true
        _ = try? await RouterClientKick.kick(Self.a)
        await m.tick(); m.reconnect(); await m.tick()
        guard case .signInDelayed = m.phase else { return XCTFail("\(m.phase)") }
        store.unreadable = false; await m.tick()
        XCTAssertEqual(m.phase, .online)
    }
    func testChangesNetworkMode() async throws {
        let m = make([Self.a]); await m.signIn("test-password")
        XCTAssertEqual(m.snapshot?.mode?.id, 28); XCTAssertEqual(m.snapshot?.modes.count, 6)
        for mode in (m.snapshot?.modes ?? []).reversed() {
            await m.setMode(mode)
            XCTAssertEqual(m.snapshot?.mode, mode); XCTAssertNil(m.modeProblem); XCTAssertNil(m.changingMode)
        }
    }
    func testRefusedOrUnknownNetworkModeIsReported() async throws {
        let m = make([Self.a]); await m.signIn("test-password")
        let lte = try XCTUnwrap(m.snapshot?.modes.first { $0.id == 11 })
        try await RouterClientKick.kick(Self.a, "refuse")
        await m.setMode(lte)
        XCTAssertNotNil(m.modeProblem); XCTAssertEqual(m.phase, .online); XCTAssertEqual(m.snapshot?.mode?.id, 28)
        try await RouterClientKick.kick(Self.a, "mode99"); await m.tick()
        XCTAssertNil(m.snapshot?.mode); XCTAssertEqual(m.snapshot?.reportedMode, 99)
        try await RouterClientKick.kick(Self.a, "mode31")
    }
    func testNetworkModeIsNotRetriedAfterLosingTheSession() async throws {
        let m = make([Self.a]); await m.signIn("test-password")
        let lte = try XCTUnwrap(m.snapshot?.modes.first { $0.id == 11 })
        try await RouterClientKick.kick(Self.a)
        await m.setMode(lte)
        XCTAssertNotNil(m.modeProblem)
        guard case .sessionTaken = m.phase else { return XCTFail("\(m.phase)") }
        m.reconnect(); await m.tick()
        XCTAssertEqual(m.phase, .online); XCTAssertEqual(m.snapshot?.mode?.id, 28)
    }
    func testStepsAsideForTheRouterPage() async throws {
        let m = make([Self.a]); await m.signIn("test-password")
        async let reading: Void = m.tick()
        await m.stepAside(); await reading; await m.tick()
        guard case .steppedAside = m.phase else { return XCTFail("\(m.phase)") }
        m.reconnect(); await m.tick()
        XCTAssertEqual(m.phase, .online)
    }
    func testPasswordIsNotSentToADifferentRouter() async {
        let store = MemoryStore(), suite = UUID().uuidString
        let m = make([Self.a], store: store, suite: suite); await m.signIn("test-password"); XCTAssertEqual(m.phase, .online)
        let other = make([Self.b], store: store, suite: suite); await other.tick()
        XCTAssertEqual(other.phase, .identityChanged); XCTAssertEqual(store.value, "test-password")
    }
}

enum RouterClientKick {
    final class Trust: NSObject, URLSessionDelegate {
        func urlSession(_ s: URLSession, didReceive c: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
            (.useCredential, c.protectionSpace.serverTrust.map(URLCredential.init(trust:)))
        }
    }
    static func kick(_ host: String, _ action: String = "kick") async throws {
        var r = URLRequest(url: URL(string: "https://\(host)/mock/\(action)")!); r.httpMethod = "POST"
        _ = try await URLSession(configuration: .ephemeral, delegate: Trust(), delegateQueue: nil).data(for: r)
    }
}
