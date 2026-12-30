import Foundation

/// A page that came without some of its own files because its site held them back.
///
/// Cloudflare lets a new visitor's page through and answers a style sheet or a script of it with a question only a whole page can
/// be asked (403, `cf-mitigated: challenge`). The page stands there bare, or without its buttons. A session that is new each time,
/// an incognito window's, met that most (redpocket.com's log-in form, 30 Dec 2026). The site's own check runs in the page and is
/// passed a few seconds later; the files come then, but nothing in the page asks for them again. Cra does: it loads the page once
/// more, as the person would. It answers nothing for them, and a site that goes on refusing is left alone.
public struct HeldBackFiles: Equatable, Sendable {
    /// What Cloudflare says with such an answer (its docs, "Detect a Challenge Page response").
    public static func isHeldBack(status: Int, mitigated: String) -> Bool {
        [403, 429, 503].contains(status) && mitigated.trimmingCharacters(in: .whitespaces).lowercased() == "challenge"
    }

    /// The check was passed: its cookie is on its way.
    public static let afterCheck: TimeInterval = 1
    /// No check was seen in the page.
    public static let withoutCheck: TimeInterval = 6
    /// A page that never ends loading is taken as it is.
    public static let loading: TimeInterval = 15

    /// The page they belong to (CraBrowser.navigationStarts), and how many there were.
    private var page = 0
    public private(set) var count = 0
    private var first: Date?
    private var passed: Date?

    public init() {}

    public mutating func heldBack(page: Int, now: Date) {
        if page != self.page || first == nil { self = HeldBackFiles(page: page, first: now) }
        count += 1
    }

    public mutating func passedCheck(page: Int, now: Date) {
        if page == self.page, first != nil, passed == nil { passed = now }
    }

    public enum Step: Equatable, Sendable {
        /// Nothing was held back, or another page is on screen since.
        case nothing
        case wait(TimeInterval)
        /// Now a load brings the rest.
        case load
    }

    public func step(page: Int, isLoading: Bool, now: Date) -> Step {
        guard page == self.page, let first else { return .nothing }
        if isLoading, now < first.addingTimeInterval(Self.loading) { return .wait(1) }
        let due = passed?.addingTimeInterval(Self.afterCheck) ?? first.addingTimeInterval(Self.withoutCheck)
        return now >= due ? .load : .wait(max(0.1, due.timeIntervalSince(now)))
    }

    private init(page: Int, first: Date) {
        self.page = page
        self.first = first
    }

    /// How often: a site that refuses a second time after its own check won't be talked round by a third load.
    public struct Budget: Equatable, Sendable {
        public static let loads = 2
        public static let within: TimeInterval = 10 * 60
        private var taken: [String: [Date]] = [:]

        public init() {}

        /// Whether a page of `site` may be loaded again now, and if so, that it was.
        public mutating func take(_ site: String, now: Date) -> Bool {
            taken = taken.compactMapValues { dates in
                let recent = dates.filter { now.timeIntervalSince($0) < Self.within }
                return recent.isEmpty ? nil : recent
            }
            guard taken[site, default: []].count < Self.loads else { return false }
            taken[site, default: []].append(now)
            return true
        }
    }
}
