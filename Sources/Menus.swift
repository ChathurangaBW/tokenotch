import AppKit
import ServiceManagement
import SwiftUI

/// The settings behind the gear. Only redrawn when `model` changes.
struct GearMenu: View, Equatable {
    struct Model: Equatable { var liveOn: Bool; var atLogin: Bool; var update: String? }
    let model: Model
    let manager: AccountManager
    let updater: Updater
    @Binding var atLogin: Bool
    @AppStorage("secondBar") private var secondBar = "session"
    @AppStorage("cpuGraph") private var cpuGraph = true
    @AppStorage("menuBarActivity") private var menuBarActivity = false
    @AppStorage("theme") private var theme = Theme.automatic
    @AppStorage("limitAlerts") private var alerts = true
    @AppStorage("checkUpdates") private var checkUpdates = true
    nonisolated static func == (a: GearMenu, b: GearMenu) -> Bool { a.model == b.model }

    var body: some View {
        Menu {
            Text(AppInfo.versionLine)
            Button("About Tokenotch…") { (NSApp.delegate as? AppDelegate)?.close(); AppInfo.showAbout() } // the dropdown floats above ordinary windows
                .help("Version, credits and links")
            if let version = model.update { Button("Update to \(version)") { Task { await updater.install() } }.help("Downloads it, checks it and restarts Tokenotch") }
            else { Button("Check for Updates") { checkNow() }.help("Looks for a newer release now") }
            Divider()
            Picker("Menu bar shows", selection: $secondBar) {
                Text("Session and Weekly").tag("session"); Text("Weekly and Monthly").tag("month")
            }
            .help("Which two bars sit in the menu bar")
            Toggle("CPU graph", isOn: $cpuGraph).help("The live processor graph in the dropdown")
            Toggle("Activity line in menu bar", isOn: $menuBarActivity).disabled(secondBar == "month" || !cpuGraph)
                .help("Draws the last 30 seconds over the session bar\nNeeds the CPU graph and Session and Weekly")
            Picker("Theme", selection: $theme) {
                Text("Automatic").tag(Theme.automatic)
                Divider()
                ForEach(Theme.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
            }
            .help("Seasonal looks. Automatic follows the calendar")
            Toggle("Limit alerts", isOn: Binding(get: { alerts }, set: { on in
                alerts = on
                if on { Alerts.shared.ask { manager.show("Allow notifications in System Settings"); Alerts.openSettings() } }
            }))
            .help("A notification when the session or weekly limit turns orange, and again when it turns red")
            Toggle("Live sync with Claude Code", isOn: Binding(get: { model.liveOn }, set: { manager.setLive($0) }))
                .help("Updates with every reply, and shows each session's model and context\nAdds a status line to Claude Code's settings")
            Toggle("Open at login", isOn: Binding(get: { model.atLogin }, set: { on in
                do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                catch { manager.show("Couldn't change Open at login") }
                atLogin = SMAppService.mainApp.status == .enabled
                if on && SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }))
            .help("Starts Tokenotch when you log in")
            Toggle("Check for updates automatically", isOn: $checkUpdates).help("Looks for new releases on GitHub")
            Divider()
            Button("Quit") { NSApp.terminate(nil) }.help("Closes Tokenotch and removes it from the menu bar")
        } label: { Image(systemName: "gearshape") }
        .menuStyle(.button).menuIndicator(.hidden).fixedSize().help("Settings\nMenu bar, graph, theme, alerts, Live sync and more").accessibilityLabel("Settings")
    }

    private func checkNow() {
        manager.show("Checking for updates…")
        Task {
            switch await updater.check() {
            case .newest: manager.show("You have the newest version")
            case .unknown: manager.show("Couldn't check for updates")
            case .found(let version): manager.show("Version \(version) is out")
            }
        }
    }
}

/// The account name, which opens the list of accounts. Only redrawn when `model` changes.
struct AccountMenu: View, Equatable {
    struct Row: Equatable, Identifiable { var id: String; var label: String; var selected: Bool; var removable: String? }
    struct Model: Equatable { var name: String; var rows: [Row]; var canAdd: Bool }
    let model: Model
    let manager: AccountManager
    nonisolated static func == (a: AccountMenu, b: AccountMenu) -> Bool { a.model == b.model }
    private func store(_ id: String) -> UsageStore? { manager.stores.first { $0.id == id } }

    var body: some View {
        Menu {
            ForEach(model.rows) { r in
                Toggle(r.label, isOn: Binding(get: { r.selected }, set: { _ in if let s = store(r.id) { manager.select(s) } }))
            }
            Divider()
            Menu("Add Account") {
                Button("Claude Subscription…") { manager.beginSignIn() }
                Button("Single Sign-On (SSO)…") { manager.beginSignIn(sso: true) }
            }.disabled(!model.canAdd)
            let added = model.rows.filter { $0.removable != nil }
            if !added.isEmpty {
                Menu("Remove Account") {
                    ForEach(added) { r in Button(r.removable ?? "") { if let s = store(r.id) { manager.remove(s) } } }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(model.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.7)
            }.contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help("Switch, add or remove Claude accounts").accessibilityLabel("Account: \(model.name)")
    }
}
