import AppKit
import CraEngine
import QuartzCore
import SwiftUI

// AppKit and Core Animation names from macOS 13 and 14 that upstream's code uses, for the macOS 12 build. A member of
// this module wins over the SDK's of the same name, so the code that calls them stays as upstream wrote it.

extension NSApplication {
    /// macOS 14's cooperative activation. Before it, an app that wants the front takes it.
    func activate() { activate(ignoringOtherApps: true) }
    func yieldActivation(to application: NSRunningApplication) {}
}

extension NSRunningApplication {
    @discardableResult
    func activate(from application: NSRunningApplication, options: NSApplication.ActivationOptions) -> Bool {
        activate(options: options.union(.activateIgnoringOtherApps))
    }
}

extension NSMenuItem {
    /// macOS 14's section title: small, bold and grey, never chosen.
    static func sectionHeader(title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold),
            .foregroundColor: NSColor.tertiaryLabelColor,
        ])
        item.isEnabled = false
        objc_setAssociatedObject(item, &sectionHeaderKey, true, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return item
    }

    var isSectionHeader: Bool { objc_getAssociatedObject(self, &sectionHeaderKey) != nil }
}

nonisolated(unsafe) private var sectionHeaderKey: UInt8 = 0

extension NSBezierPath {
    /// macOS 14's way from Core Graphics.
    convenience init(cgPath: CGPath) {
        self.init()
        cgPath.applyWithBlock { element in
            let p = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: self.move(to: p[0])
            case .addLineToPoint: self.line(to: p[0])
            case .addQuadCurveToPoint:
                // The same curve as a cubic one.
                let from = self.currentPoint
                self.curve(to: p[1], controlPoint1: NSPoint(x: from.x + (p[0].x - from.x) * 2 / 3, y: from.y + (p[0].y - from.y) * 2 / 3),
                           controlPoint2: NSPoint(x: p[1].x + (p[0].x - p[1].x) * 2 / 3, y: p[1].y + (p[0].y - p[1].y) * 2 / 3))
            case .addCurveToPoint: self.curve(to: p[2], controlPoint1: p[0], controlPoint2: p[1])
            case .closeSubpath: self.close()
            @unknown default: break
            }
        }
    }
}

/// The Share row of a menu: macOS 13 makes it itself, before that its submenu is filled from the services.
@MainActor
enum ShareMenu {
    static func item(for items: [Any]) -> NSMenuItem {
        if #available(macOS 13.0, *) { return NSSharingServicePicker(items: items).standardShareMenuItem }
        let row = NSMenuItem(title: "Share", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        for service in NSSharingService.sharingServices(forItems: items) {
            let target = ShareAction(service: service, items: items)
            let choice = NSMenuItem(title: service.menuItemTitle, action: #selector(ShareAction.share), keyEquivalent: "")
            choice.target = target
            // The menu keeps only a weak target.
            choice.representedObject = target
            choice.image = service.image
            choice.image?.size = NSSize(width: 16, height: 16)
            menu.addItem(choice)
        }
        row.submenu = menu
        row.isEnabled = menu.numberOfItems > 0
        return row
    }

    private final class ShareAction: NSObject {
        let service: NSSharingService
        let items: [Any]
        init(service: NSSharingService, items: [Any]) { (self.service, self.items) = (service, items) }
        @objc func share() { service.perform(withItems: items) }
    }
}

extension CASpringAnimation {
    /// macOS 14's spring by duration and bounce: the same curve, from its stiffness and damping.
    convenience init(perceptualDuration: CFTimeInterval, bounce: CGFloat) {
        self.init()
        let omega = 2 * Double.pi / max(0.05, perceptualDuration)
        // SwiftUI's Spring: a bounce below 0 is overdamped by 1 / (1 + bounce).
        let ratio = bounce >= 0 ? 1 - Double(bounce) : 1 / (1 + max(-0.95, Double(bounce)))
        mass = 1
        stiffness = CGFloat(omega * omega)
        damping = CGFloat(2 * max(0.05, ratio) * omega)
    }
}

/// macOS 13's `sizingOptions`. On macOS 12 a hosting view always offers its SwiftUI size to Auto Layout; `[]` lets
/// everything around it win, so the window or superview keeps its own size.
struct HostSizing: OptionSet {
    let rawValue: Int
    static let minSize = HostSizing(rawValue: 1)
    static let intrinsicContentSize = HostSizing(rawValue: 2)
    static let maxSize = HostSizing(rawValue: 4)
    static let preferredContentSize = HostSizing(rawValue: 8)
    static let standardBounds: HostSizing = [.minSize, .intrinsicContentSize, .maxSize]
}

private func applySizing(_ sizing: HostSizing, to view: NSView) {
    let priority: NSLayoutConstraint.Priority = sizing.isEmpty ? .init(1) : .defaultLow
    for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
        view.setContentHuggingPriority(priority, for: axis)
        view.setContentCompressionResistancePriority(sizing.isEmpty ? .init(1) : .defaultHigh, for: axis)
    }
}

extension NSHostingView {
    var sizingOptions: HostSizing {
        get { .standardBounds }
        set { applySizing(newValue, to: self) }
    }

    /// macOS 13.3's `safeAreaRegions`: with none, a title bar over the view doesn't push its SwiftUI content down.
    var safeAreaRegions: SafeAreaRegions {
        get { CraMonterey.ignoresSafeArea(self) ? [] : .all }
        set { CraMonterey.setIgnoresSafeArea(newValue.isEmpty, for: self) }
    }
}

/// The view a hosting controller on macOS 12 gets around its SwiftUI one: it takes the size it is given. The hosting view
/// itself passes its content's size on to the window or popover it fills (Settings grew to 2322 pt on a long pane).
private final class HostingRoom: NSView {}

extension NSHostingController {
    var sizingOptions: HostSizing {
        get { view is HostingRoom ? [] : .preferredContentSize }
        set {
            guard newValue.isEmpty, !(view is HostingRoom) else { return }
            let hosting = view
            let room = HostingRoom(frame: hosting.frame)
            view = room
            hosting.translatesAutoresizingMaskIntoConstraints = true
            hosting.autoresizingMask = [.width, .height]
            hosting.frame = room.bounds
            room.addSubview(hosting)
        }
    }

    var safeAreaRegions: SafeAreaRegions {
        get { CraMonterey.ignoresSafeArea(hostingView) ? [] : .all }
        set { CraMonterey.setIgnoresSafeArea(newValue.isEmpty, for: hostingView) }
    }

    private var hostingView: NSView { (view as? HostingRoom)?.subviews.first ?? view }
}
