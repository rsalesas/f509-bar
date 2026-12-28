import CryptoKit
import Foundation

public enum RouterError: Error, Equatable {
    case unreachable(String)
    case notAnF509
    case identityChanged
    case unauthorized
    case loginRefused(attemptsLeft: Int?, lockedSeconds: Int?)
    case badResponse(String)
}

/// Accepts the router's self-issued certificate, but only the one we expect once it is known.
private final class PinningDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let expected: String?
    private var _seen: String?
    var seen: String? { lock.withLock { _seen } }
    var mismatch: Bool { expected != nil && seen != nil && seen != expected }
    init(expected: String?) { self.expected = expected }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first
        else { return (.cancelAuthenticationChallenge, nil) }
        let print = SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02x", $0) }.joined()
        lock.withLock { _seen = print }
        if let expected, expected != print { return (.cancelAuthenticationChallenge, nil) }
        return (.useCredential, URLCredential(trust: trust))
    }
}

/// Talks to one router. Besides sign-in, session keep-alive and sign-out it only reads,
/// except for `setNetworkMode`.
public actor RouterClient {
    public nonisolated let host: String
    private let delegate: PinningDelegate
    private let session: URLSession
    private var token: String?

    public init(host: String, fingerprint: String?, timeout: TimeInterval = 10) {
        self.host = host
        delegate = PinningDelegate(expected: fingerprint)
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = timeout
        c.waitsForConnectivity = false
        c.connectionProxyDictionary = [:]
        c.httpShouldSetCookies = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: c, delegate: delegate, delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }

    public var isSignedIn: Bool { token != nil }

    private func send(_ path: String, form: [String: String]? = nil, timeout: TimeInterval? = nil) async throws -> (Int, JSON) {
        var r = URLRequest(url: URL(string: "https://\(host)\(path)")!)
        if let timeout { r.timeoutInterval = timeout }
        if let token { r.setValue(token, forHTTPHeaderField: "Authorization") }
        if let form {
            r.httpMethod = "POST"
            r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            // Only hex digits, numbers and plain words are ever sent, so no escaping is needed.
            r.httpBody = Data(form.map { "\($0)=\($1)" }.joined(separator: "&").utf8)
        }
        do {
            let (data, response) = try await session.data(for: r)
            guard let json = try? JSON(data: data) else { throw RouterError.badResponse(path) }
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, json)
        } catch let e as URLError {
            if delegate.mismatch { throw RouterError.identityChanged }
            if e.code == .cancelled { throw CancellationError() }
            throw RouterError.unreachable(e.localizedDescription)
        }
    }

    /// Checks, without signing in, that this is an F509. Returns its certificate fingerprint.
    public func identify() async throws -> String {
        let (_, j) = try await send("/api/auth/first")
        guard j["code"].int == 0, j["data"]["first_login"].exists, let print = delegate.seen else { throw RouterError.notAnF509 }
        if let wait = j["data"]["timeLeft"].int, wait > 0 { throw RouterError.loginRefused(attemptsLeft: nil, lockedSeconds: wait) }
        return print
    }

    public func signIn(password: String) async throws {
        token = nil
        let (_, j) = try await send("/api/auth/login", form: ["password": Self.encode(password)])
        guard j["code"].int == 0, let t = j["data"]["token"].text else {
            let locked = j["data"]["timeLeft"].int.flatMap { $0 > 0 ? $0 : nil }
            throw RouterError.loginRefused(attemptsLeft: j["data"]["remainTimes"].int, lockedSeconds: locked)
        }
        token = t
    }

    public func signOut() async {
        guard token != nil else { return }
        _ = try? await send("/api/auth/logout", form: [:])
        token = nil
    }

    /// What the router's own page sends every 30 seconds to keep its session open.
    public func keepAlive() async throws { _ = try await value("/api/auth/refresh", form: ["type": "1"]) }

    public func snapshot() async throws -> Snapshot {
        // One at a time: the router is a small device. Only the first is essential.
        let internet = try await value("/api/mobile/internet")
        let bands = try await optional("/api/mobile/band")
        let battery = try await optional("/api/battery")
        let traffic = try await optional("/api/traffic/setting")
        return Snapshot(internet: internet, bands: bands, battery: battery, traffic: traffic)
    }

    public func esims() async throws -> [ESIM] {
        try await value("/api/esim/profiles")["profiles"].array.enumerated().map { ESIM($1, index: $0) }
    }

    /// The one setting this app changes. The router can take a while to answer; its own page allows a minute.
    public func setNetworkMode(_ mode: NetworkMode) async throws {
        _ = try await value("/api/mobile/internet", form: ["network_type": "\(mode.id)"], timeout: 60)
    }

    private func value(_ path: String, form: [String: String]? = nil, timeout: TimeInterval? = nil) async throws -> JSON {
        let (status, j) = try await send(path, form: form, timeout: timeout)
        if status == 401 || j["code"].int == 401 { token = nil; throw RouterError.unauthorized }
        guard j["code"].int == 0 else { throw RouterError.badResponse(path) }
        return j["data"]
    }
    private func optional(_ path: String) async throws -> JSON? {
        do { return try await value(path) } catch RouterError.badResponse { return nil }
    }

    /// The router expects each UTF-16 unit as four uppercase hex digits (surrogate pairs combined).
    static func encode(_ s: String) -> String {
        s.unicodeScalars.map { String(format: "%04X", $0.value) }.joined()
    }
}
