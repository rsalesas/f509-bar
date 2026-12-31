import F509Kit
import ServiceManagement
import SwiftUI
import UpdateKit

struct PanelView: View {
    let monitor: Monitor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch monitor.phase {
            case .searching where monitor.snapshot == nil:
                HStack { ProgressView().controlSize(.small); Text("Looking for the router…") }
            case .notFound:
                Notice(icon: "wifi.slash", title: "No F509 on this network",
                       detail: "Join the router's Wi-Fi. This updates by itself once it is found.")
            case .needsPassword(let problem):
                SignInView(monitor: monitor, problem: problem)
            case .unreachable:
                Notice(icon: "wifi.exclamationmark", title: "The router isn't answering", detail: "Trying again automatically.")
            case .sessionTaken(let retry):
                Notice(icon: "person.2", title: "Signed out by the router",
                       detail: "This usually means its web page is in use. Resuming at \(retry.formatted(date: .omitted, time: .shortened)).")
                Button("Reconnect Now") { monitor.reconnect() }
            case .steppedAside(let retry):
                Notice(icon: "pause.circle", title: "Paused for the router's page",
                       detail: "F509 Bar signed out so you can sign in there. Resuming at \(retry.formatted(date: .omitted, time: .shortened)), which signs the page out.")
                Button("Resume Now") { monitor.reconnect() }
            case .signInDelayed(let retry):
                Notice(icon: "hourglass", title: "Waiting to sign in again",
                       detail: "The router may still be starting up. Trying again at \(retry.formatted(date: .omitted, time: .shortened)).")
                Button("Try Now") { monitor.reconnect() }
            case .locked(let until):
                Notice(icon: "lock", title: "The router has locked sign-in",
                       detail: "Too many wrong passwords. It unlocks at \(until.formatted(date: .omitted, time: .shortened)).")
            case .identityChanged:
                Notice(icon: "exclamationmark.shield", title: "This isn't the router you signed in to",
                       detail: "Its certificate has changed. That can follow a firmware update or factory reset. Your password was not sent.")
                Button("Sign In Again…") { Task { await monitor.forget() } }
            default:
                if let s = monitor.snapshot { StatusView(snapshot: s, esims: monitor.esims, active: monitor.activeESIM); ModeRow(monitor: monitor, snapshot: s) }
            }
            Divider()
            UpdateRow(checker: Updates.shared.checker)
            Footer(monitor: monitor, checker: Updates.shared.checker)
        }
        .padding(14)
        .frame(width: 320)
        .fitsWindowHeight()
    }
}

struct Notice: View {
    let icon, title, detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.title2).foregroundStyle(.secondary).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SignInView: View {
    let monitor: Monitor
    let problem: String?
    @State private var password = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sign in to the router").font(.headline)
            if let host = monitor.host { Text("F509 found at \(host)").font(.callout).foregroundStyle(.secondary) }
            SecureField("Admin password", text: $password).textFieldStyle(.roundedBorder).onSubmit(submit)
            if let problem { Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if monitor.hasSavedPassword {
                    Button("Use Saved Password") { monitor.useSavedPassword() }.disabled(monitor.isSigningIn)
                } else {
                    Text("Saved in your Keychain").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(monitor.isSigningIn ? "Signing In…" : "Sign In", action: submit)
                    .keyboardShortcut(.defaultAction).disabled(password.isEmpty || monitor.isSigningIn)
            }
        }
    }
    private func submit() {
        let p = password
        password = ""
        Task { await monitor.signIn(p) }
    }
}

struct StatusView: View {
    let snapshot: Snapshot
    let esims: [ESIM]
    let active: ESIM?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "cellularbars", variableValue: snapshot.link == .connected ? Double(snapshot.bars ?? 0) / 4 : 0)
                .font(.title).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(snapshot.operatorName ?? "No operator").font(.headline)
                Text([snapshot.link.label, snapshot.networkType, snapshot.isRoaming ? "Roaming" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if let b = snapshot.battery, let p = b.percent {
                Label("\(p)%", systemImage: b.charging ? "battery.100percent.bolt" : batteryIcon(p))
                    .fixedSize()
                    .foregroundStyle(p <= 15 && !b.charging ? .red : .primary)
                    .help(b.charging ? "Charging" : "On battery")
            }
        }

        if snapshot.link == .connected, !snapshot.bands.isEmpty {
            Group {
                SectionTitle("Signal", trailing: snapshot.quality?.label)
                ForEach(Array(snapshot.bands.enumerated()), id: \.offset) { _, b in
                    Row([b.technology, b.name].compactMap { $0 }.joined(separator: " "),
                        [b.rsrp.map { "\(Int($0)) dBm" }, b.sinr.map { "SINR \(Int($0)) dB" }].compactMap { $0 }.joined(separator: " · "))
                }
                if let t = snapshot.connectedSeconds, t > 0 { Row("Connected for", Format.duration(t)) }
            }
        }

        if let t = snapshot.traffic {
            SectionTitle("Data")
            if t.downlink != nil || t.uplink != nil { Row("Speed now", "↓ \(t.downlink ?? "–")   ↑ \(t.uplink ?? "–")") }
            if t.monthlyEnabled, let m = t.monthlyBytes {
                Row("This month", Format.bytes(m) + (t.monthlyAllowance.map { " of \(Format.bytes($0))" } ?? ""))
                if let a = t.monthlyAllowance { ProgressView(value: min(m / a, 1)) }
            }
            if let total = t.totalBytes { Row("Router total", Format.bytes(total)) }
        }

        if !esims.isEmpty {
            SectionTitle("eSIM")
            ForEach(esims) { e in
                HStack {
                    Image(systemName: e == active ? "checkmark.circle.fill" : "circle").foregroundStyle(e == active ? .green : .secondary)
                    Text(e.name)
                    Spacer()
                    Text([e.carrier == e.name ? nil : e.carrier, e.iccidTail.map { "…\($0)" }].compactMap { $0 }.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }.font(.callout)
            }
        }
    }

    private var tint: Color {
        switch snapshot.quality {
        case .excellent, .good: .green
        case .fair: .orange
        case .poor: .red
        case nil: .secondary
        }
    }
    private func batteryIcon(_ p: Int) -> String {
        p > 87 ? "battery.100percent" : p > 62 ? "battery.75percent" : p > 37 ? "battery.50percent" : p > 12 ? "battery.25percent" : "battery.0percent"
    }
}

struct ModeRow: View {
    let monitor: Monitor
    let snapshot: Snapshot
    var body: some View {
        if !snapshot.modes.isEmpty {
            Divider()
            HStack {
                Text("Network mode").font(.subheadline.weight(.semibold))
                Spacer()
                if let next = monitor.changingMode {
                    ProgressView().controlSize(.mini)
                    Text("Changing to \(next.label)…").font(.callout).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                } else {
                    Menu(snapshot.mode?.label ?? "Unknown") {
                        ForEach(snapshot.modes) { m in
                            Toggle(m.label, isOn: Binding(get: { snapshot.mode == m }, set: { _ in Task { await monitor.setMode(m) } }))
                        }
                    }
                    .fixedSize().disabled(monitor.phase != .online)
                    .help("Which mobile networks the router may use. Changing it can interrupt the connection briefly.")
                }
            }
            if let p = monitor.modeProblem {
                Text(p).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SectionTitle: View {
    let title: String, trailing: String?
    init(_ title: String, trailing: String? = nil) { self.title = title; self.trailing = trailing }
    var body: some View {
        HStack { Text(title); Spacer(); if let trailing { Text(trailing) } }.font(.subheadline.weight(.semibold))
    }
}

struct Row: View {
    let label, value: String
    init(_ label: String, _ value: String) { self.label = label; self.value = value }
    var body: some View {
        HStack { Text(label).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit() }.font(.callout)
    }
}

struct UpdateRow: View {
    @ObservedObject var checker: UpdateChecker
    var body: some View {
        if let v = checker.availableVersion {
            HStack {
                Label("Version \(v) is available", systemImage: "arrow.down.circle").font(.callout)
                Spacer()
                Button("Update…") { Updates.shared.checkNow() }.disabled(checker.isInstalling)
            }
        }
    }
}

struct Footer: View {
    let monitor: Monitor
    @ObservedObject var checker: UpdateChecker
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    var body: some View {
        HStack {
            if let u = monitor.updated {
                Text("Updated \(u.formatted(date: .omitted, time: .standard))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                if let h = monitor.host { 
                    Button("Open Router Page") {
                        Task { await monitor.stepAside(); NSWorkspace.shared.open(URL(string: "https://\(h)")!) }
                    }
                }
                Toggle("Open at Login", isOn: $atLogin)
                Button("Forget Password") { Task { await monitor.forget() } }
                Divider()
                Text("F509 Bar \(checker.currentVersion)")
                Button("Check for Updates…") { Updates.shared.checkNow() }
                Toggle("Check for Updates Daily", isOn: Binding(
                    get: { checker.automaticallyChecks }, set: { checker.automaticallyChecks = $0 }))
                Button("About F509 Bar") { About.show() }
                Divider()
                Button("Quit F509 Bar") { NSApp.terminate(nil) }
            } label: { Image(systemName: "gearshape") }
                .menuStyle(.borderlessButton).fixedSize()
        }
        .onChange(of: atLogin) { _, on in
            do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { atLogin = SMAppService.mainApp.status == .enabled }
        }
    }
}
