import CraCore
import Foundation
import Testing

/// A page's sound from its players, for the speaker and the sidebar player on stock CEF (docs/macos12.md). The events are
/// what its Media domain sent for an `<audio>` element.
struct PageSoundTests {
    private func created(_ player: String, _ element: Int) -> String { #"{"player":{"playerId":"\#(player)","domNodeId":\#(element)}}"# }
    private func happened(_ player: String, _ event: String) -> String {
        #"{"playerId":"\#(player)","events":[{"timestamp":214005.4,"value":"{\"event\":\"\#(event)\"}"}]}"#
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/411"))
    func aPlayerIsAskedWhenSomethingHappensToIt() {
        var sound = PageSound()
        #expect(sound.event("Media.playerEventsAdded", params: happened("A", "kPlay")) == nil, "not a player of this page")
        #expect(sound.event("Media.playerCreated", params: created("A", 5)) == PageSound.Next.ask(5))
        #expect(sound.event("Media.playerEventsAdded", params: happened("A", "kPlay")) == PageSound.Next.ask(5))
        #expect(sound.event("Media.playerPropertiesChanged", params: #"{"playerId":"A","properties":[]}"#) == nil)
        #expect(sound.event("Page.frameNavigated", params: "{}") == nil)
        #expect(!sound.isPlaying)
        sound.answered(5, .media)
        #expect(sound.isPlaying && !sound.isOnlyDing && sound.elements == [5])
        sound.answered(5, .quiet)
        #expect(!sound.isPlaying && sound.latest == [5], "Play on the card goes to the one paused")
    }

    /// A player made while Chromium is asked has no element yet: the list names it. One that never gets any is listed once.
    @Test func aNewPlayerIsNamedByTheList() {
        var sound = PageSound()
        let new = #"{"player":{"playerId":"B"}}"#
        #expect(sound.event("Media.playerCreated", params: new) == PageSound.Next.list)
        #expect(sound.event("Media.playerEventsAdded", params: happened("B", "kPlay")) == nil)
        #expect(sound.event("Media.playerCreated", params: new) == nil)
        #expect(sound.event("Media.playerCreated", params: created("B", 7)) == PageSound.Next.ask(7))
        #expect(sound.event("Media.playerEventsAdded", params: happened("B", "kPause")) == PageSound.Next.ask(7))
    }

    /// A short sound shows the speaker and makes no card; music beside it does.
    @Test func aDingIsNoMedia() {
        var sound = PageSound()
        sound.answered(1, .ding)
        #expect(sound.isPlaying && sound.isOnlyDing)
        sound.answered(2, .media)
        #expect(!sound.isOnlyDing)
        sound.answered(1, .quiet)
        #expect(sound.elements == [2])
    }

    /// A video that starts muted, and gets its sound with a click in the page: no event says so, so it is asked again.
    @Test func onePlayingMutedIsAskedAgain() {
        var sound = PageSound()
        sound.answered(5, .muted)
        #expect(!sound.isPlaying && sound.elements.isEmpty && sound.watched == [5])
        sound.answered(5, .media)
        #expect(sound.isPlaying && sound.watched == [5])
        for element in 10..<30 { sound.answered(element, .muted) }
        #expect(sound.watched == [5, 26, 27, 28, 29], "a page of moving pictures costs four questions")
        for element in 10..<30 { sound.answered(element, .quiet) }
        #expect(sound.watched == [5])
    }

    /// An element that went with its page answers nothing: the tab goes quiet.
    @Test func anElementThatIsGoneIsQuiet() {
        var sound = PageSound()
        _ = sound.event("Media.playerCreated", params: created("A", 5))
        sound.answered(5, .media)
        #expect(sound.event("Media.playerEventsAdded", params: happened("A", "kWebMediaPlayerDestroyed")) == PageSound.Next.ask(5))
        sound.answered(5, nil)
        #expect(!sound.isPlaying)
        #expect(sound.event("Media.playerEventsAdded", params: happened("A", "kPlay")) == nil)
    }
}
