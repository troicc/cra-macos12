import CoreGraphics

/// What the developer bar leaves out in a narrow card, so that its address keeps room and no button is pushed past the
/// card's edge. Arc's own developer bar never gets there: its window is at least 926 pt wide, where Cra's goes down to 640
/// with a sidebar of up to 500. The plain bar has the same kind of rule (ToolbarRoom, Arc's `…HasRoom`).
///
/// Everything it hides stays in reach: pinned extensions in the Extensions popover, Capture in the File menu and on the
/// address's right-click, Split View and the DevTools panels in the View menu, all with their shortcuts.
public enum DeveloperBarRoom {
    /// The address with its glyph and "http://localhost:3000" whole: what the extras make way for.
    public static let comfortableAddress: CGFloat = 180
    /// The address with its glyph and a dozen characters: what the DevTools buttons make way for.
    public static let minimumAddress: CGFloat = 100

    public enum Part: Equatable, Hashable, Sendable {
        /// The n-th pinned extension, from the front of the list as in ToolbarExtensionFit.
        case pin(Int)
        /// Capture Window and Capture, with the rule after them.
        case captures
        case split
        case network
        /// The Extensions button, with translate, blocked pop-ups and Reader beside it, and the rule before them.
        case extensions
        case inspect
        /// Copy Link, with the rule after it.
        case copy
        case console

        /// Goes as soon as the address isn't comfortable; the others stay until it is squeezed to the minimum.
        var makesWayEarly: Bool {
            switch self {
            case .pin, .captures, .split: return true
            case .network, .extensions, .inspect, .copy, .console: return false
            }
        }
    }

    /// The parts to hide, in the order they go. `room`: the address's width with every part shown (below 0 when they don't
    /// even fit without it); `needed`: the whole address's; `parts`: what the bar has, in the order it may go, with the
    /// width each one frees.
    public static func hidden(room: CGFloat, needed: CGFloat, parts: [(part: Part, width: CGFloat)]) -> [Part] {
        var space = room
        var gone: [Part] = []
        for (part, width) in parts {
            let goal = min(needed, part.makesWayEarly ? comfortableAddress : minimumAddress)
            guard space < goal else { continue }
            space += width
            gone.append(part)
        }
        return gone
    }
}
