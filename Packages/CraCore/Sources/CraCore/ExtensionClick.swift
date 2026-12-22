import Foundation

/// What a click on an extension's button may do on stock CEF (docs/macos12.md), by what Chromium's preferences say of the
/// extension at that moment (`extensions.settings` of the page's profile). Cra's own engine answers both cases itself.
public enum ExtensionClick: Equatable, Sendable {
    /// Turned off or removed: asked for the action of one, this engine ends the whole app.
    case nothing
    /// The button opens the extension's side panel (`openPanelOnActionClick`), which this engine would open where nobody sees
    /// it: Cra opens its own on this page of the extension.
    case sidePanel(String)
    /// Chromium's action: the popup, or the extension's own handler.
    case action

    /// `panelPath`: the manifest's side_panel.default_path. nil settings (the profile isn't loaded) say nothing against the action.
    public init(_ id: String, settings: [String: Any]?, panelPath: String?) {
        guard let settings else { self = .action; return }
        guard let own = settings[id] as? [String: Any], (own["disable_reasons"] as? [Any] ?? []).isEmpty else { self = .nothing; return }
        let path = panelPath.map { $0.hasPrefix("/") ? String($0.dropFirst()) : $0 } ?? ""
        self = own["open_side_panel_on_icon_click"] as? Bool == true && !path.isEmpty ? .sidePanel("chrome-extension://\(id)/\(path)") : .action
    }
}
