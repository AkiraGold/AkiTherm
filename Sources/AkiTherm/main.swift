import AppKit
import ServiceManagement
import SwiftUI

// MARK: - Model

enum Health {
    case ok, warn, offline
}

struct FanStatus {
    var online = false
    var hostname: String = ""
    var pkgC: Int?
    var outRPM: Int?
    var inRPM: Int?
    var manual: Int?
    var svc: String = ""
    var warnings: [String] = []
    var updated: Date?

    var displayName: String {
        let host = hostname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !host.isEmpty { return host }
        let alias = Settings.shared.sshHost.trimmingCharacters(in: .whitespacesAndNewlines)
        return alias.isEmpty ? "Host" : alias
    }

    var health: Health {
        guard online, let pkg = pkgC else { return .offline }
        if pkg >= 85 || svc != "active" || !warnings.isEmpty { return .warn }
        if let out = outRPM, let inn = inRPM, out >= 1800, inn < 1200 { return .warn }
        return .ok
    }

    var modeText: String {
        manual == 1 ? "fanctl (manual)" : "SMC automatic"
    }
}

// MARK: - Settings

final class Settings: ObservableObject {
    nonisolated(unsafe) static let shared = Settings()

    @Published var sshHost: String {
        didSet { UserDefaults.standard.set(sshHost, forKey: "sshHost") }
    }

    private init() {
        if UserDefaults.standard.object(forKey: "sshHost") == nil {
            for old in ["local.akimaccheck", "local.minifanbar"] {
                if let host = UserDefaults(suiteName: old)?.string(forKey: "sshHost"), !host.isEmpty {
                    UserDefaults.standard.set(host, forKey: "sshHost")
                    break
                }
            }
        }
        self.sshHost = UserDefaults.standard.string(forKey: "sshHost") ?? "macmini"
    }
}

// MARK: - Poller

final class Poller: ObservableObject {
    nonisolated(unsafe) static let shared = Poller()

    @Published var status = FanStatus()

    private init() {}

    private var timer: Timer?
    private var polling = false
    private var popoverOpen = false

    private let idleInterval: TimeInterval = 15
    private let activeInterval: TimeInterval = 0.5

    private let remoteCmd = #"""
    SMC=/sys/devices/platform/applesmc.768; ACK=/var/lib/fanhealth/acked-at; if [ -f "$ACK" ]; then SINCE="@$(cat $ACK)"; else SINCE="-2 hours"; fi; HOST=$(hostname -s 2>/dev/null || hostname); printf "host=%s\npkg=%s\nout=%s\nin=%s\nman=%s\nsvc=%s\n" "$HOST" "$(( $(cat /sys/class/hwmon/hwmon1/temp1_input) / 1000 ))" "$(cat $SMC/fan1_output)" "$(cat $SMC/fan1_input)" "$(cat $SMC/fan1_manual)" "$(systemctl is-active fanctl)"; sudo -n journalctl -t fanhealth -t fanctl-pkg.sh --since "$SINCE" --no-pager -o cat 2>/dev/null | grep -iE "MISMATCH|HOT|not-active|STALL" | tail -3 | sed 's/^/WARN|/'
    """#

    func start() {
        refresh()
        scheduleTimer(interval: idleInterval)
    }

    func setPopoverOpen(_ open: Bool) {
        guard popoverOpen != open else { return }
        popoverOpen = open
        scheduleTimer(interval: open ? activeInterval : idleInterval)
        if open { refresh() }
    }

    func clearWarnings() {
        let cmd = "sudo -n install -d /var/lib/fanhealth; date +%s | sudo -n tee /var/lib/fanhealth/acked-at >/dev/null"
        runSSHCommand(cmd) { _ in
            DispatchQueue.main.async { self.refresh() }
        }
    }

    func shutdown() {
        let cmd = "sudo shutdown -h now"
        runSSHCommand(cmd) { _ in }
    }

    func openSSHSession() {
        let host = Settings.shared.sshHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_@"))
        guard host.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return }

        let script = """
            tell application "Terminal"
                set wasRunning to running
                activate
                if wasRunning then
                    do script "ssh \(host)"
                else
                    do script "ssh \(host)" in window 1
                end if
            end tell
            """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        try? p.run()
    }

    func refresh() {
        guard !polling else { return }
        polling = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = self?.runSSH()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.polling = false
                if let result, result.online {
                    self.status = result
                } else {
                    var stale = self.status
                    stale.online = false
                    stale.updated = Date()
                    self.status = stale
                }
            }
        }
    }

    private func scheduleTimer(interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    private func runSSHCommand(_ cmd: String, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
            p.arguments = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=5",
                           "-o", "StrictHostKeyChecking=accept-new", Settings.shared.sshHost, cmd]
            p.standardOutput = Pipe()
            p.standardError = Pipe()
            do {
                try p.run()
            } catch {
                completion(false)
                return
            }
            let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 12, execute: killer)
            p.waitUntilExit()
            killer.cancel()
            completion(p.terminationStatus == 0)
        }
    }

    private func runSSH() -> FanStatus {
        var st = FanStatus()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        p.arguments = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=5",
                       "-o", "StrictHostKeyChecking=accept-new", Settings.shared.sshHost, remoteCmd]
        let outPipe = Pipe()
        let errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        do {
            try p.run()
        } catch {
            return st
        }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 12, execute: killer)
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        guard p.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            return st
        }
        for rawLine in text.split(separator: "\n") {
            let line = String(rawLine)
            if line.hasPrefix("WARN|") {
                st.warnings.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                continue
            }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq])
            let val = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            switch key {
            case "host": st.hostname = val
            case "pkg": st.pkgC = Int(val)
            case "out": st.outRPM = Int(val)
            case "in": st.inRPM = Int(val)
            case "man": st.manual = Int(val)
            case "svc": st.svc = val
            default: break
            }
        }
        st.online = st.pkgC != nil
        st.updated = Date()
        return st
    }
}

// MARK: - Popover UI (Liquid Glass)

private let popoverWidth: CGFloat = 300

final class PopoverModel: ObservableObject {
    @Published var showSettings = false
    @Published var showShutdownConfirm = false
}

struct PopoverView: View {
    @ObservedObject var poller: Poller
    @StateObject private var model = PopoverModel()

    var body: some View {
        let st = poller.status

        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 12) {
                header(st)

                if st.online {
                    onlineContent(st)
                } else {
                    offlineContent
                }

                footer(st)
            }
            .padding(12)
        }
        .frame(width: popoverWidth)
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { syncWindowHeight(geo.size.height) }
                    .onChange(of: geo.size.height) { _, height in syncWindowHeight(height) }
            }
        }
        .onAppear {
            clearPopoverWindowChrome()
            poller.setPopoverOpen(true)
        }
        .onDisappear {
            poller.setPopoverOpen(false)
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsView()
        }
        .alert("Shut Down \(st.displayName)?", isPresented: $model.showShutdownConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Shut Down", role: .destructive) { poller.shutdown() }
        } message: {
            Text("\(st.displayName) will power off immediately. It can’t be turned back on remotely.")
        }
    }

    // MARK: Header

    private func header(_ st: FanStatus) -> some View {
        let health = st.health
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: headerSymbol(for: health))
                .font(.title2)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(statusTint(for: health))
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text(st.displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text(statusSubtitle(for: health))
                    .font(.subheadline)
                    .foregroundStyle(health == .warn ? Color.orange : Color.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    // MARK: Online content

    private func onlineContent(_ st: FanStatus) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                MetricTile(
                    title: "Temperature",
                    value: st.pkgC.map { "\($0)°" } ?? "—",
                    detail: "Package",
                    systemImage: "thermometer.medium",
                    tint: temperatureTint(st.pkgC)
                )
                MetricTile(
                    title: "Fan",
                    value: st.inRPM.map(String.init) ?? "—",
                    detail: "RPM",
                    systemImage: "fanblades",
                    tint: nil
                )
            }

            VStack(spacing: 0) {
                detailRow("Commanded", st.outRPM.map { "\($0) RPM" } ?? "—")
                rowDivider
                detailRow("Controller", controllerLabel(st))
                rowDivider
                detailRow("Service", serviceLabel(st.svc))
            }
            .padding(.vertical, 2)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))

            if !st.warnings.isEmpty {
                warningsSection(st.warnings)
            }
        }
    }

    private var offlineContent: some View {
        VStack(spacing: 8) {
            Image(systemName: "laptopcomputer.trianglebadge.exclamationmark")
                .font(.system(size: 34, weight: .regular))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
            Text("\(poller.status.displayName) Unavailable")
                .font(.headline)
            Text("Make sure it’s powered on and reachable over the network.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 240)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 12)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
    }

    private func warningsSection(_ warnings: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Warnings", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                Spacer()
                Button("Clear") { poller.clearWarnings() }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .tint(.orange)
            }

            ForEach(Array(warnings.enumerated()), id: \.offset) { _, warning in
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .glassEffect(.regular.tint(.orange), in: .rect(cornerRadius: 16))
    }

    // MARK: Footer

    private func footer(_ st: FanStatus) -> some View {
        VStack(spacing: 8) {
            if let updated = st.updated {
                Text("Updated \(updated.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
            }

            HStack(spacing: 8) {
                Button {
                    model.showSettings = true
                } label: {
                    Label("Host Settings", systemImage: "gearshape")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)

                Button {
                    poller.openSSHSession()
                } label: {
                    Label("SSH", systemImage: "terminal")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }

            HStack(spacing: 8) {
                Button(role: .destructive) {
                    model.showShutdownConfirm = true
                } label: {
                    Label("Shut Down", systemImage: "power")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .tint(.red)
                .controlSize(.large)
                .disabled(!st.online)

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label("Quit", systemImage: "xmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }
        }
    }

    // MARK: Rows

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
        }
        .font(.body)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var rowDivider: some View {
        Divider().opacity(0.35).padding(.leading, 14)
    }

    // MARK: Copy / tint helpers

    private func headerSymbol(for health: Health) -> String {
        switch health {
        case .ok, .warn: return "fanblades"
        case .offline: return "fanblades.slash"
        }
    }

    private func statusSubtitle(for health: Health) -> String {
        switch health {
        case .ok: return "Normal"
        case .warn: return "Needs Attention"
        case .offline: return "Unavailable"
        }
    }

    private func statusTint(for health: Health) -> Color {
        switch health {
        case .ok: return .secondary
        case .warn: return .orange
        case .offline: return .secondary
        }
    }

    private func temperatureTint(_ pkgC: Int?) -> Color? {
        guard let pkgC else { return nil }
        if pkgC >= 85 { return .orange }
        if pkgC >= 75 { return .yellow }
        return nil
    }

    private func controllerLabel(_ st: FanStatus) -> String {
        st.manual == 1 ? "Manual" : "Automatic"
    }

    private func serviceLabel(_ svc: String) -> String {
        switch svc {
        case "active": return "Running"
        case "inactive": return "Stopped"
        case "failed": return "Failed"
        case "": return "—"
        default: return svc.capitalized
        }
    }

    private func clearPopoverWindowChrome() {
        DispatchQueue.main.async {
            for window in NSApp.windows where abs(window.frame.width - popoverWidth) < 2 {
                window.isOpaque = false
                window.backgroundColor = .clear
                window.titlebarAppearsTransparent = true
                if let content = window.contentView {
                    content.wantsLayer = true
                    content.layer?.backgroundColor = NSColor.clear.cgColor
                }
            }
        }
    }

    private func syncWindowHeight(_ height: CGFloat) {
        guard height > 0 else { return }
        let candidates = NSApp.windows.filter { abs($0.frame.width - popoverWidth) < 1 }
        guard let window = candidates.first(where: { $0.isVisible }) ?? candidates.first else { return }
        clearPopoverWindowChrome()
        if abs(window.frame.height - height) > 0.5 {
            window.setFrame(
                NSRect(
                    x: window.frame.minX,
                    y: window.frame.maxY - height,
                    width: popoverWidth,
                    height: height
                ),
                display: true
            )
        }
    }
}

private struct MetricTile: View {
    let title: String
    let value: String
    let detail: String
    let systemImage: String
    let tint: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(tint ?? Color.secondary)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)

            Text(value)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .lineLimit(1)

            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassEffect(tileGlass, in: .rect(cornerRadius: 16))
    }

    private var tileGlass: Glass {
        let base = Glass.regular.interactive()
        if let tint { return base.tint(tint) }
        return base
    }
}

struct SettingsView: View {
    @ObservedObject private var settings = Settings.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Host", text: $settings.sshHost)
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospaced())
                } header: {
                    Text("Connection")
                } footer: {
                    Text("SSH hostname or config alias used to reach the machine.")
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 320, height: 200)
    }
}

// MARK: - App

@main
struct AkiThermApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var poller = Poller.shared

    init() {
        Poller.shared.start()
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverView(poller: poller)
        } label: {
            let health = poller.status.health
            HStack(spacing: 3) {
                Image(systemName: menuBarSymbol(for: health))
                    .symbolRenderingMode(.hierarchical)
                Text(poller.status.online ? (poller.status.pkgC.map { "\($0)°" } ?? "—") : "—")
                    .monospacedDigit()
            }
            .foregroundStyle(menuBarTint(for: health))
        }
        .menuBarExtraStyle(.window)
    }

    private func menuBarSymbol(for health: Health) -> String {
        switch health {
        case .ok, .warn: return "fanblades"
        case .offline: return "fanblades.slash"
        }
    }

    private func menuBarTint(for health: Health) -> Color {
        switch health {
        case .ok: return .primary
        case .warn: return .orange
        case .offline: return .secondary
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        registerLoginItem()
    }

    private func registerLoginItem() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        do {
            try SMAppService.mainApp.register()
        } catch {
            NSLog("AkiTherm: login item registration failed: %@", error.localizedDescription)
        }
    }
}