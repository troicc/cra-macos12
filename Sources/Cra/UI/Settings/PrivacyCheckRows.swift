import Perception
import SwiftUI

/// Settings ▸ Privacy ▸ "Privacy check": what a site can tell about the space in front, looked up when the button is pressed
/// and judged by CraCore's IdentityCheck. A row that doesn't fit has the one button that puts it right.
struct PrivacyCheckRows: View {
    @Environment(SidebarStore.self) private var store
    let actions: SettingsActions
    private let privacy = NetworkPrivacy.shared

    var body: some View { WithPerceptionTracking {
        let rows = privacy.identityRows
        SettingsPlainRow("Privacy check",
                         detail: rows.isEmpty ? L10n.tr("What a site can tell about the space in front: its address, clock, languages, and what goes around the proxy.")
                                              : IdentityCheck.summary(rows),
                         trailing: {
            if privacy.identity?.isRunning == true { ProgressView().controlSize(.small) }
            else { Button(rows.isEmpty ? L10n.tr("Check") : L10n.tr("Check Again")) { privacy.checkIdentity() } }
        })
        ForEach(rows) { row in WithPerceptionTracking {
            SettingsCardDivider()
            SettingsPlainRow(row.title, detail: row.detail, trailing: {
                Text(verbatim: row.value).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: symbol(row.verdict)).foregroundColor(color(row.verdict))
                    .accessibilityLabel(Text(verbatim: spoken(row.verdict)))
                if let fix = row.fix { Button(title(fix)) { perform(fix) } }
            })
        } }
    } }

    private func symbol(_ verdict: IdentityCheck.Verdict) -> String {
        switch verdict {
        case .fits: return "checkmark.circle.fill"
        case .hint: return "info.circle"
        case .mismatch: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    private func color(_ verdict: IdentityCheck.Verdict) -> Color {
        switch verdict {
        case .fits: return .green
        case .mismatch: return .orange
        case .hint, .unknown: return .secondary
        }
    }

    private func spoken(_ verdict: IdentityCheck.Verdict) -> String {
        switch verdict {
        case .fits: return L10n.tr("Fits")
        case .hint: return L10n.tr("A hint")
        case .mismatch: return L10n.tr("Doesn’t fit")
        case .unknown: return L10n.tr("Not known")
        }
    }

    private func title(_ fix: IdentityCheck.Fix) -> String {
        switch fix {
        case .matchTimeZone: return L10n.tr("Match It")
        case .keepWebRTC: return L10n.tr("Keep It Behind")
        case .languages, .proxy: return L10n.tr("Change…")
        }
    }

    private func perform(_ fix: IdentityCheck.Fix) {
        switch fix {
        case .matchTimeZone, .keepWebRTC: Self.turnOn(fix, store: store)
        case .languages: actions.openProfilePage(BrowserLanguages.settingsPage, store.profileID(path: privacy.identity?.profilePath))
        case .proxy: actions.openSettings(SettingsPlace(.profiles))
        }
    }

    /// The fixes that are a switch of this page.
    static func turnOn(_ fix: IdentityCheck.Fix, store: SidebarStore) {
        switch fix {
        case .matchTimeZone: store.settings.matchTimeZoneToExitIP = true
        case .keepWebRTC: store.settings.webRTCAlwaysProxied = true
        case .languages, .proxy: break
        }
    }
}
