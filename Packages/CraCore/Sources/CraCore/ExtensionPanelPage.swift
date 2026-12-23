import Foundation

/// The page Cra opens for an extension's side panel, and for its popup where there is no page to hang one from, on stock CEF
/// (docs/macos12.md). Every page is a tab in a window of its own there, this one too: a panel that asked for the page beside it
/// got itself, and a popup that asks whether it is in a tab laid itself out for one (Bitwarden's came up as a sliver, GitHub
/// #1378). In Chrome, and on Cra's own engine, it is in none.
public enum ExtensionPanelPage {
    /// Runs in it before its own scripts. The window it is beside is the one in use last, as Cra tells Chromium
    /// (ChromiumPageFocus).
    public static let startScript = """
        (() => {
          const { tabs, windows } = globalThis.chrome ?? {};
          if (!tabs?.query) return;
          tabs.getCurrent = done => done ? void setTimeout(done) : Promise.resolve();
          const query = tabs.query;
          tabs.query = (info, ...rest) => {
            const { currentWindow, windowId, ...others } = info ?? {};
            const beside = currentWindow || windowId === -2;  // chrome.windows.WINDOW_ID_CURRENT
            return query.call(tabs, beside ? { ...others, lastFocusedWindow: true } : info, ...rest);
          };
          if (windows) windows.getCurrent = windows.getLastFocused;
        })()
        """
}
