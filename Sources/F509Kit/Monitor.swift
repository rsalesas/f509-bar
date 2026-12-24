import Foundation
import Network
import Observation

@MainActor @Observable
public final class Monitor {
    public enum Phase: Equatable {
        case searching
        case notFound
        case needsPassword(String?)
        case online
        case unreachable
        case sessionTaken(retry: Date)
        case locked(until: Date)
        /// The saved password couldn't be used just now, as when the router is still starting up.
        case signInDelayed(retry: Date)
        case identityChanged
    }

    public private(set) var phase: Phase = .searching
    public private(set) var snapshot: Snapshot?
    public private(set) var esims: [ESIM] = []
    public private(set) var updated: Date?
    public private(set) var host: String?
    public private(set) var isSigningIn = false
    /// Faster updates while someone is looking.
    public var isPanelOpen = false { didSet { if isPanelOpen != oldValue, isPanelOpen { wake() } } }
    /// A profile can stay enabled while the physical SIM is the one in use.
    public var activeESIM: ESIM? { snapshot?.simSlot == 0 ? nil : esims.first(where: \.enabled) }

    private let credentials: CredentialStore
    private let defaults: UserDefaults
    private let candidates: @Sendable () -> [String]
    private let sessionPause: TimeInterval
    private let retryDelay: TimeInterval
    private var refusals = 0
    private var client: RouterClient?
    private var loop: Task<Void, Never>?
    private var sleeper: Task<Void, Never>?
    private let path = NWPathMonitor()
    private var lastKeepAlive = Date.distantPast
    private var lastESIM = Date.distantPast
    private var lastSuccess = Date.distantPast
    private var failures = 0

    private var fingerprint: String? {
        get { defaults.string(forKey: "routerFingerprint") }
        set { defaults.set(newValue, forKey: "routerFingerprint") }
    }

    public init(credentials: CredentialStore = KeychainStore(), defaults: UserDefaults = .standard,
                candidates: @escaping @Sendable () -> [String] = Discovery.candidates, sessionPause: TimeInterval = 300,
                retryDelay: TimeInterval = 60) {
        self.credentials = credentials
        self.defaults = defaults
        self.candidates = candidates
        self.sessionPause = sessionPause
        self.retryDelay = retryDelay
    }

    public func start() {
        guard loop == nil else { return }
        path.pathUpdateHandler = { [weak self] _ in Task { @MainActor in self?.networkChanged() } }
        path.start(queue: .global(qos: .utility))
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.tick()
                let nap = Task { try? await Task.sleep(for: .seconds(self.interval)); return }
                self.sleeper = nap
                await nap.value
            }
        }
    }

    private var interval: Double {
        switch phase {
        case .online: isPanelOpen ? 3 : 25
        case .unreachable, .notFound, .searching: isPanelOpen ? 5 : 30
        default: 30
        }
    }
    private func wake() { sleeper?.cancel() }
    private func networkChanged() {
        if phase != .online { client = nil }
        wake()
    }

    // MARK: User actions

    public func signIn(_ password: String) async {
        guard !password.isEmpty, !isSigningIn else { return }
        isSigningIn = true
        defer { isSigningIn = false }
        do {
            let c = try await connect()
            let print = try await c.identify()
            try await c.signIn(password: password)
            fingerprint = print
            do { try credentials.save(password) }
            catch { phase = .needsPassword("Signed in, but the Keychain refused to save the password."); await c.signOut(); return }
            try await read(c)
        } catch { handle(error) }
    }

    public func reconnect() {
        switch phase {
        case .sessionTaken, .signInDelayed: phase = .searching
        default: break
        }
        wake()
    }
    /// Whether the sign-in form can offer the password that worked before.
    public var hasSavedPassword: Bool { fingerprint != nil && (try? credentials.password()) != nil }
    public func useSavedPassword() { refusals = 0; phase = .searching; wake() }
    public func forget() async {
        await client?.signOut()
        credentials.clear()
        fingerprint = nil
        client = nil; snapshot = nil; esims = []; updated = nil
        phase = .needsPassword(nil)
    }
    public func stop() async { loop?.cancel(); path.cancel(); await client?.signOut() }

    // MARK: Polling

    public func tick() async {
        if isSigningIn { return }
        switch phase {
        case .sessionTaken(let t) where t > .now: return
        case .locked(let t) where t > .now: return
        case .signInDelayed(let t) where t > .now: return
        case .needsPassword: return
        // .identityChanged is looked at again: identifying sends no password, and the right router may be back.
        default: break
        }
        do {
            let c = try await connect()
            if await !c.isSignedIn {
                let saved: String?
                do { saved = try credentials.password() }
                catch { phase = .signInDelayed(retry: .now + retryDelay); return }
                guard let pw = saved, fingerprint != nil else {
                    phase = .needsPassword(nil); return
                }
                try await c.signIn(password: pw)
                lastKeepAlive = .now
            }
            try await read(c)
        } catch { handle(error) }
    }

    private func connect() async throws -> RouterClient {
        if let client { return client }
        let known = fingerprint
        var problem: Error = RouterError.notAnF509
        for h in candidates() {
            let c = RouterClient(host: h, fingerprint: known, timeout: 6)
            do {
                let print = try await c.identify()
                // Pin from here on, so the password can only go to the device just checked.
                let pinned = RouterClient(host: h, fingerprint: print)
                client = pinned; host = h
                return pinned
            } catch let e as RouterError {
                switch e {
                case .identityChanged, .loginRefused: problem = e
                default: break
                }
            }
        }
        throw problem
    }

    private func read(_ c: RouterClient) async throws {
        if Date.now.timeIntervalSince(lastKeepAlive) > 25 { try await c.keepAlive(); lastKeepAlive = .now }
        let s = try await c.snapshot()
        let changed = s.operatorName != snapshot?.operatorName || s.simSlot != snapshot?.simSlot || s.link != snapshot?.link
        snapshot = s; updated = .now; lastSuccess = .now; failures = 0; refusals = 0; phase = .online
        let age = Date.now.timeIntervalSince(lastESIM)
        if changed || age > (isPanelOpen ? 60 : 600) {
            lastESIM = .now
            do { esims = try await c.esims() } catch RouterError.badResponse { esims = [] }
        }
    }

    private func handle(_ error: Error) {
        guard let e = error as? RouterError else { return }
        switch e {
        case .unauthorized:
            // After a gap (sleep, router restart) the session simply expired. Otherwise someone
            // else signed in: step aside rather than fight them for the router's only session.
            let expired = failures > 0 || Date.now.timeIntervalSince(lastSuccess) > 90
            phase = expired ? .searching : .sessionTaken(retry: .now + sessionPause)
            failures = 0
            // A second refusal straight after signing back in then counts as someone else.
            lastSuccess = .now
            if expired { wake() }
        case .loginRefused(let left, let locked):
            if let locked { phase = .locked(until: .now + Double(locked)); client = nil; return }
            // A real "wrong password" counts down the attempts left. A router that is starting up can
            // refuse a good password too, so never delete the saved one: only the person can do that.
            let counted = (left ?? 0) > 0
            refusals += 1
            if !isSigningIn, refusals <= (counted ? 1 : 5), !counted || left! >= 3 {
                phase = .signInDelayed(retry: .now + retryDelay)
                return
            }
            phase = .needsPassword(counted
                ? "The router refused the password. \(left!) attempt\(left == 1 ? "" : "s") left."
                : "The router didn't accept the sign-in. If it has just started, wait a minute and try again.")
        case .identityChanged: client = nil; phase = .identityChanged
        case .notAnF509: client = nil; phase = .notFound
        case .unreachable, .badResponse:
            failures += 1
            if failures >= 2 || snapshot == nil { client = nil; phase = .unreachable }
        }
    }
}
