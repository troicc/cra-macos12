import Testing
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif
import CraCore

/// What a side panel's page asks Chrome about itself on stock CEF, where it is a tab (docs/macos12.md), run on a stand-in for
/// chrome.tabs and chrome.windows that keeps what it is asked.
@Suite struct ExtensionPanelPageTests {
    #if canImport(JavaScriptCore)
    private func page() throws -> JSContext {
        let js = try #require(JSContext())
        js.evaluateScript("""
            var asked = [];
            var setTimeout = work => work();
            var chrome = {
              tabs: { getCurrent: done => done({ id: 7 }), query(info, done) { asked.push(JSON.stringify(info), typeof done, this === chrome.tabs); } },
              windows: { getCurrent: () => 'its own', getLastFocused: () => 'the page\\'s' }
            };
            """)
        js.evaluateScript(ExtensionPanelPage.startScript)
        #expect(js.exception == nil, "\(String(describing: js.exception))")
        return js
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/1378"))
    func itIsInNoTab() throws {
        let js = try page()
        js.evaluateScript("var got = 'never'; chrome.tabs.getCurrent(function () { got = arguments.length + String(arguments[0]) })")
        #expect(js.objectForKeyedSubscript("got").toString() == "0undefined")
        #expect(js.evaluateScript("chrome.tabs.getCurrent() instanceof Promise").toBool())
    }

    /// `{active: true, currentWindow: true}`, which nearly every side panel asks, is the page beside it.
    @Test(arguments: [
        ("{active: true, currentWindow: true}", #"{"active":true,"lastFocusedWindow":true}"#),
        ("{active: true, windowId: -2}", #"{"active":true,"lastFocusedWindow":true}"#),
        ("{active: true, lastFocusedWindow: true}", #"{"active":true,"lastFocusedWindow":true}"#),
        ("{url: '*://*/*', windowId: 12}", #"{"url":"*://*/*","windowId":12}"#),
        ("{}", "{}"),
    ])
    func itsWindowIsThePages(asks: String, chromeHears: String) throws {
        let js = try page()
        js.evaluateScript("chrome.tabs.query(\(asks), () => {})")
        #expect(js.exception == nil)
        #expect(js.objectForKeyedSubscript("asked").toArray() as? [AnyHashable] == [chromeHears, "function", true])
        #expect(js.evaluateScript("chrome.windows.getCurrent()").toString() == "the page's")
    }

    /// A frame of another site in the panel has no such API.
    @Test func aPageWithoutTheAPIIsLeftAlone() throws {
        for start in ["", "var chrome = {}", "var chrome = { runtime: {} }"] {
            let js = try #require(JSContext())
            js.evaluateScript(start)
            js.evaluateScript(ExtensionPanelPage.startScript)
            #expect(js.exception == nil)
        }
    }
    #endif
}
