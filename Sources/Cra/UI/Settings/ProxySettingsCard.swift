import AppKit
import CraEngine
import Perception
import SwiftUI

/// Settings ▸ Profiles ▸ Proxy (not in Arc): the profile's Chromium `proxy` pref (ProxySetting), with
/// the password of an HTTP or HTTPS proxy in the Keychain (ProxyCredentialStore). One card under the
/// profile's own: a menu (macOS settings, no proxy, a server) and, for a server, its address.
struct ProxySettingsCard: View {
    /// nil is Default.
    let profilePath: String?
    private let privacy = NetworkPrivacy.shared
    @State private var editing = false
    @State private var text = ""
    @State private var error: String?
    @FocusState private var typing: Bool

    private enum Choice: Hashable { case system, direct, server, other }

    var body: some View { WithPerceptionTracking {
        let loaded = CraEngineRuntime.loadState(ofProfile: profilePath) == 2
        let current = privacy.proxy(profilePath: profilePath)
        VStack(alignment: .leading, spacing: 0) {
            SettingsCard {
                SettingsCardRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("Proxy")).font(.system(size: Design.TypeSize.body))
                        Text(subtitle(current, loaded: loaded))
                            .font(.system(size: Design.TypeSize.caption)).foregroundStyle(.secondary)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                } trailing: {
                    Picker(L10n.tr("Proxy"), selection: choice(current)) {
                        Text(L10n.tr("macOS Settings")).tag(Choice.system)
                        Text(L10n.tr("No Proxy")).tag(Choice.direct)
                        Text(L10n.tr("Proxy Server…")).tag(Choice.server)
                        if Self.choice(of: current) == .other { Text(L10n.tr("Set Elsewhere")).tag(Choice.other) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(!loaded)
                }
                if editing {
                    SettingsCardDivider()
                    SettingsCardRow {
                        TextField(L10n.tr("Proxy server"), text: $text, prompt: Text(L10n.tr("socks5://203.0.113.7:1080 or host:port:user:password")))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: Design.TypeSize.tooltip))
                            .focused($typing)
                            .onAppear { typing = true }
                            .onSubmit { apply() }
                    } trailing: {
                        Button(L10n.tr("Cancel")) { editing = false; error = nil }
                        Button(L10n.tr("Apply")) { apply() }
                            .keyboardShortcut(.defaultAction)
                            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } else if case .server(let server) = current {
                    SettingsCardDivider()
                    SettingsCardRow {
                        Text(L10n.tr("Address")).font(.system(size: Design.TypeSize.body))
                    } trailing: {
                        Button(L10n.tr("Change…")) { startEditing(current) }
                    }
                    if server.scheme.takesCredentials {
                        SettingsCardDivider()
                        passwordRow(privacy.passwordState(profilePath: profilePath, server: server))
                    }
                }
            }
            if let error {
                SettingsFootnote(error).foregroundStyle(.red).padding(.top, 6)
            } else {
                SettingsFootnote("When the proxy is down, pages fail instead of loading without it. WebRTC, tabs in this profile’s containers, search suggestions and site icons keep to the proxy too. An HTTP or HTTPS proxy’s user name and password stay in your Keychain: Cra signs the profile in with them, so pages don’t ask. Chromium can’t sign in to SOCKS proxies.")
                    .padding(.top, 6)
            }
        }
        // Only a loaded profile's Chromium knows and changes its proxy.
        .onAppear { privacy.load(profilePath: profilePath) }
        .onChange(of: profilePath) { path in
            privacy.load(profilePath: path)
            editing = false
            error = nil
        }
    } }

    /// Whether Cra has the user name and password, and signs in by itself. Without them Chrome asked at every launch and in every
    /// incognito window, and nothing here said why.
    private func passwordRow(_ state: NetworkPrivacy.PasswordState) -> some View {
        SettingsCardRow {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.tr("Password")).font(.system(size: Design.TypeSize.body))
                Text(passwordText(state))
                    .font(.system(size: Design.TypeSize.caption))
                    .foregroundStyle(needsAttention(state) ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
        } trailing: {
            if state == .none || state == .wanted {
                Button(L10n.tr("Add…")) { privacy.typePassword(profilePath: profilePath) }
            } else {
                Button(L10n.tr("Change…")) { privacy.typePassword(profilePath: profilePath) }
                Button(L10n.tr("Remove")) { privacy.removePassword(profilePath: profilePath) }
            }
        }
    }

    private func passwordText(_ state: NetworkPrivacy.PasswordState) -> String {
        switch state {
        // Incognito windows go by the default profile's proxy, and by no other's.
        case .saved(let user): return profilePath == nil ? L10n.tr("Signs in as \(user), in incognito windows too.") : L10n.tr("Signs in as \(user).")
        case .turnedAway(let user): return L10n.tr("The proxy no longer takes \(user)’s password. Type the new one.")
        case .onlyUntilQuit(let user): return L10n.tr("Signs in as \(user) until Cra quits: the Keychain didn’t take the password.")
        case .wanted: return L10n.tr("Not saved, and this proxy asks for one.")
        case .none: return L10n.tr("None saved. Cra asks for one if the proxy wants it.")
        }
    }

    private func needsAttention(_ state: NetworkPrivacy.PasswordState) -> Bool {
        switch state {
        case .turnedAway, .onlyUntilQuit, .wanted: return true
        case .saved, .none: return false
        }
    }

    private func subtitle(_ current: ProxySetting, loaded: Bool) -> String {
        guard loaded else { return L10n.tr("Loading this profile…") }
        switch current {
        case .system:
            return privacy.systemProxyOn ? L10n.tr("Pages follow macOS’s proxy settings (a proxy is on).") : L10n.tr("Pages follow macOS’s proxy settings (none is set).")
        case .direct:
            return L10n.tr("Pages connect directly, even when macOS has a proxy.")
        case .server(let s):
            return s.chromiumServer
        case .other(let s):
            return L10n.tr("\(s), set by an extension or Chromium’s settings.")
        }
    }

    private static func choice(of setting: ProxySetting) -> Choice {
        switch setting {
        case .system: return .system
        case .direct: return .direct
        case .server: return .server
        case .other: return .other
        }
    }

    private func choice(_ current: ProxySetting) -> Binding<Choice> {
        Binding(get: { editing ? .server : Self.choice(of: current) }, set: { picked in
            error = nil
            switch picked {
            case .system:
                editing = false
                privacy.setProxy(.system, credentials: nil, profilePath: profilePath)
            case .direct:
                editing = false
                privacy.setProxy(.direct, credentials: nil, profilePath: profilePath)
            case .server:
                startEditing(current)
            case .other:
                break
            }
        })
    }

    private func startEditing(_ current: ProxySetting) {
        if case .server(let s) = current { text = s.chromiumServer } else { text = "" }
        error = nil
        editing = true
    }

    private func apply() {
        switch ProxySetting.parse(text) {
        case .invalid(let why):
            error = why
        case .server(let server, let typed):
            // An address typed again without its password keeps the saved one.
            let credentials = typed ?? ProxyCredentialStore.shared.recall(profilePath: profilePath, server: server)
            if privacy.setProxy(.server(server), credentials: credentials, profilePath: profilePath) {
                editing = false
                error = nil
                text = ""
            } else {
                error = L10n.tr("Chromium didn’t take the proxy. An extension or a policy may be setting it.")
            }
        }
    }
}
