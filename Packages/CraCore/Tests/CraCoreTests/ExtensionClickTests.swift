import CraCore
import Foundation
import Testing

/// A click on an extension's button on stock CEF (docs/macos12.md), by the preferences Chromium 150 wrote for a test extension.
struct ExtensionClickTests {
    private let id = "oadhdmgacbdmfpcjhndafinijnnobhae"

    private func click(_ json: String, panel: String? = "panel.html") throws -> ExtensionClick {
        let own = try JSONSerialization.jsonObject(with: Data(json.utf8))
        return ExtensionClick(id, settings: [id: own], panelPath: panel)
    }

    /// Asked for the action of an extension that is off or gone, the engine crashed, and Cra with it.
    @Test(.bug("https://github.com/crabrowser/cra/issues/41"))
    func oneThatIsOffIsNeverRun() throws {
        #expect(try click(#"{"disable_reasons": [1], "open_side_panel_on_icon_click": true}"#) == .nothing)
        #expect(ExtensionClick(id, settings: [:], panelPath: nil) == .nothing)
        #expect(try click(#"{"disable_reasons": []}"#) == .action)
        #expect(ExtensionClick(id, settings: nil, panelPath: nil) == .action)
    }

    /// Its button did nothing: Chrome's side panel opened in a window Cra never shows.
    @Test func aSidePanelsButtonOpensCrasPanel() throws {
        let panel = #"{"disable_reasons": [], "open_side_panel_on_icon_click": true}"#
        #expect(try click(panel) == .sidePanel("chrome-extension://\(id)/panel.html"))
        #expect(try click(panel, panel: "/ui/side.html?a=1") == .sidePanel("chrome-extension://\(id)/ui/side.html?a=1"))
        #expect(try click(panel, panel: nil) == .action)
        #expect(try click(#"{"open_side_panel_on_icon_click": false}"#) == .action)
    }
}
