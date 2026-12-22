import CraCore
import Testing

/// Nothing dead on stock CEF (docs/macos12.md): what its engine can't do isn't in a menu, the command bar or Settings.
struct EngineOffersTests {
    private let own = EngineOffers(ownEngine: true), stock = EngineOffers(ownEngine: false)

    @Test func aCommandWithNothingBehindItIsNotThere() {
        #expect(own.command("installApp") && !stock.command("installApp"))
        #expect(stock.command("savePageAs") && stock.command("print"))
        // Every section of the File menu keeps rows without it.
        #expect(FileMenu.sections.allSatisfy { !$0.filter(stock.command).isEmpty })
    }

    /// A search in Settings finds no row that isn't shown.
    @Test func settingsSearchLeavesTheRowsOut() {
        let gone = SettingsIndex.entries.filter { !stock.shows($0) }.map(\.title)
        #expect(gone == ["Sites installed as apps", "Links to other sites in apps", "Translation", "Translate with Google"])
        #expect(SettingsIndex.entries.allSatisfy(own.shows))
    }
}
