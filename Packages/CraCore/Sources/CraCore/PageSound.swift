import Foundation

/// Which of a page's players make sound, on an engine that doesn't say (stock CEF, docs/macos12.md): its tab had no
/// speaker and no card in the sidebar player, and tab sleeping could close it while it played.
///
/// DevTools' Media domain names every player the page makes, one in no document too (`new Audio()`), and tells when
/// something happens to it. What it does then is asked of its element (`question`), which knows of muting, volume and videos
/// without sound. Not heard: Web Audio without an element, and players in a frame from another site.
///
/// A new player is announced before Chromium has noted its element. Turned off and on, the domain lists every player it knows,
/// each with its element (`Next.list`).
public struct PageSound: Equatable, Sendable {
    /// What an element answers.
    public enum Answer: Int, Sendable {
        /// Paused, at its end, or without sound to play.
        case quiet
        /// Plays muted: it is asked again, since turning its sound on sends no event.
        case muted
        /// A sound of 5 s or less, to Chrome a transient one: a speaker, but no player card (GitHub #411).
        case ding
        case media
    }

    /// The function called on an element (`Runtime.callFunctionOn`).
    public static let question = """
        function () {
          if (this.paused || this.ended || this.readyState < 3) return 0;
          const live = this.srcObject;
          const sound = live ? live.getAudioTracks?.().some(t => t.enabled && t.readyState === 'live') : this.webkitAudioDecodedByteCount !== 0;
          if (!sound) return 0;
          return this.muted || !this.volume ? 1 : !live && this.duration <= 5 ? 2 : 3;
        }
        """

    /// What an event asks for.
    public enum Next: Equatable, Sendable {
        /// The element (DOM.BackendNodeId) to put the question to.
        case ask(Int)
        /// Media.disable, then Media.enable.
        case list
    }

    /// The element behind each player, by the Media domain's id for the player.
    private var players: [String: Int] = [:]
    /// The players announced without one.
    private var unnamed: Set<String> = []
    private var answers: [Int: Answer] = [:]
    /// The ones that play muted, latest last.
    private var muted: [Int] = []
    /// The elements making sound now, else the ones that did last: what the card's Play goes to.
    public private(set) var latest: [Int] = []

    public init() {}

    /// The elements making sound now.
    public var elements: [Int] { answers.keys.sorted() }

    /// The elements to ask again every `interval`, since a page mutes one, turns its sound on or drops it without an event: the
    /// ones making sound, and of those that play muted the last few (a page can be full of pictures that move).
    public var watched: [Int] { elements + muted.suffix(4) }
    public static let interval: TimeInterval = 2

    public var isPlaying: Bool { !answers.isEmpty }
    public var isOnlyDing: Bool { isPlaying && !answers.values.contains(.media) }

    /// An event of the Media domain; nil when nothing follows from it.
    public mutating func event(_ method: String, params: String) -> Next? {
        guard method.hasPrefix("Media."), let object = (try? JSONSerialization.jsonObject(with: Data(params.utf8))) as? [String: Any] else { return nil }
        if method == "Media.playerCreated" {
            guard let player = object["player"] as? [String: Any], let id = player["playerId"] as? String else { return nil }
            guard let element = player["domNodeId"] as? Int else { return unnamed.insert(id).inserted ? .list : nil }
            unnamed.remove(id)
            players[id] = element
            return .ask(element)
        }
        guard method == "Media.playerEventsAdded", let id = object["playerId"] as? String, let element = players[id] else { return nil }
        let events = (object["events"] as? [[String: Any]] ?? []).compactMap { $0["value"] as? String }
        if events.contains(where: { $0.contains("kWebMediaPlayerDestroyed") }) { players[id] = nil }
        return .ask(element)
    }

    /// What an element answered; nil when it is gone.
    public mutating func answered(_ element: Int, _ answer: Answer?) {
        muted.removeAll { $0 == element }
        if answer == .muted { muted.append(element) }
        answers[element] = answer == .ding || answer == .media ? answer : nil
        if !answers.isEmpty { latest = elements }
    }
}
