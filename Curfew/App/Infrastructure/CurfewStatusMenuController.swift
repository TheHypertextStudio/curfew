import AppKit
import CurfewKit
import Observation
import SwiftUI

/// A native command in the menu bar menu.
enum StatusMenuCommand: Equatable {
    case openCurfew
    case pauseForToday
    case settings
    case quit

    var title: String {
        switch self {
        case .openCurfew: String(
                localized: "Open Curfew",
                comment: "Status menu command opening the main window."
            )
        case .pauseForToday: String(
                localized: "Pause for today\u{2026}",
                comment: "Status menu command pausing today's curfew."
            )
        case .settings: String(
                localized: "Settings\u{2026}",
                comment: "Status menu command opening Settings."
            )
        case .quit: String(
                localized: "Quit Curfew",
                comment: "Status menu command quitting the app."
            )
        }
    }

    /// The ⌘ shortcut the menu shows and answers to; empty for none.
    var keyEquivalent: String {
        switch self {
        case .openCurfew, .pauseForToday: ""
        case .settings: ","
        case .quit: "q"
        }
    }
}

/// One row of the menu bar menu.
enum StatusMenuEntry: Equatable {
    /// The hosted ``MenuStatusCard``.
    case status
    case separator
    case command(StatusMenuCommand)
}

/// The menu bar menu's structure, apart from the status bar so it can be
/// built and checked without one.
@MainActor
enum CurfewStatusMenu {
    /// The rows in order. The card has its own edge, so no separator follows
    /// it. Quit and its separator go while a lock withholds it.
    static func entries(
        allowsQuit: Bool, allowsPauseForToday: Bool = false
    ) -> [StatusMenuEntry] {
        var entries: [StatusMenuEntry] = [.status, .command(.openCurfew)]
        if allowsPauseForToday {
            entries.append(.command(.pauseForToday))
        }
        entries.append(.command(.settings))
        if allowsQuit {
            entries += [.separator, .command(.quit)]
        }
        return entries
    }

    /// Drops the padding a menu keeps above its first item, so the card's sky
    /// meets the menu's top edge. A view item cannot draw outside its frame,
    /// and AppKit offers no public switch for this one; on a system without
    /// it the menu keeps its few points of material above the card.
    static func removeTopPadding(from menu: NSMenu) {
        let selector = NSSelectorFromString("_setHasPadding:onEdge:")
        guard menu.responds(to: selector) else { return }
        typealias SetPadding = @convention(c) (AnyObject, Selector, Bool, UInt) -> Void
        let setPadding = unsafeBitCast(menu.method(for: selector), to: SetPadding.self)
        // The menu's coordinates are not flipped: its top is the max-Y edge.
        setPadding(menu, selector, false, NSRectEdge.maxY.rawValue)
    }

    /// Replaces `menu`'s items with `entries`. Commands send
    /// `performCommand(_:)` to `target` with the command as represented object.
    static func populate(
        _ menu: NSMenu, entries: [StatusMenuEntry], statusView: NSView, target: AnyObject?
    ) {
        menu.removeAllItems()
        for entry in entries {
            switch entry {
            case .status:
                let item = NSMenuItem()
                item.view = statusView
                menu.addItem(item)
            case .separator:
                menu.addItem(.separator())
            case .command(let command):
                let item = NSMenuItem(
                    title: command.title,
                    action: #selector(CurfewStatusMenuController.performCommand(_:)),
                    keyEquivalent: command.keyEquivalent
                )
                item.keyEquivalentModifierMask = .command
                item.representedObject = command
                item.target = target
                menu.addItem(item)
            }
        }
    }
}

/// Owns Curfew's status item and its menu: the status card in a hosted
/// view, then native items the system draws, highlights and navigates.
///
/// SwiftUI's `MenuBarExtra` offers either a menu of plain controls or a
/// window the app has to dress up as a menu; only an `NSMenu` with a
/// view-based item gives both the custom card and real menu items.
@MainActor
final class CurfewStatusMenuController: NSObject, NSMenuDelegate {
    private let model: CurfewAppModel
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private let cardHost: NSHostingView<AnyView>
    private let labelHost: PassThroughHostingView<AnyView>

    init(model: CurfewAppModel) {
        self.model = model
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // A named item keeps its own position and visibility defaults instead
        // of the generic "Item-0" slot. The old MenuBarExtra in unit-test hosts
        // hid that slot and AppKit persisted it, so the item is shown here
        // explicitly, as `MenuBarExtra(isInserted:)` used to do.
        statusItem.autosaveName = "CurfewStatusItem"
        statusItem.isVisible = true
        self.cardHost = NSHostingView(rootView: AnyView(EmptyView()))
        // The button carries the label, value and identifier below; the
        // hosted glyph only draws.
        self.labelHost = PassThroughHostingView(rootView: AnyView(
            CurfewMenuBarLabel(model: model)
                .accessibilityHidden(true)
                .curfewTheme(model)
        ))
        super.init()
        cardHost.rootView = AnyView(
            MenuStatusCard()
                .environment(model)
                .environment(\.dismissStatusMenu) { [weak self] in
                    self?.menu.cancelTracking()
                }
                .curfewTheme(model)
        )
        menu.delegate = self
        menu.autoenablesItems = false
        CurfewStatusMenu.removeTopPadding(from: menu)
        statusItem.menu = menu
        installLabel()
        trackAccessibility()
        rebuild()
    }

    @objc func performCommand(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? StatusMenuCommand else { return }
        switch command {
        case .openCurfew:
            model.appRouter.activate()
            model.appRouter.openWindow(id: MainWorkspaceSection.windowID)
        case .pauseForToday:
            model.requestWorkspaceNavigation(to: .schedule)
        case .settings:
            model.openSettings()
        case .quit:
            NSApp.terminate(nil)
        }
    }

    func menuNeedsUpdate(_: NSMenu) {
        rebuild()
    }

    private func rebuild() {
        cardHost.frame = NSRect(origin: .zero, size: cardHost.fittingSize)
        let allowsPause = model.state.phase == .working || model.state.phase == .warning
        CurfewStatusMenu.populate(
            menu,
            entries: CurfewStatusMenu.entries(
                allowsQuit: model.allowsQuit, allowsPauseForToday: allowsPause
            ),
            statusView: cardHost, target: self
        )
    }

    private func installLabel() {
        guard let button = statusItem.button else { return }
        button.setAccessibilityIdentifier("curfew-status-item")
        labelHost.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(labelHost)
        NSLayoutConstraint.activate([
            labelHost.centerXAnchor.constraint(equalTo: button.centerXAnchor),
            labelHost.centerYAnchor.constraint(equalTo: button.centerYAnchor)
        ])
        // Room for the glyph plus the padding native status items keep.
        statusItem.length = max(labelHost.fittingSize.width + 12, NSStatusItem.squareLength)
    }

    /// Keeps the item's visibility and the button's spoken label and value
    /// on the live state.
    private func trackAccessibility() {
        withObservationTracking {
            statusItem.isVisible = model.showsMenuBarIcon
            statusItem.button?.setAccessibilityLabel(model.menuBarAccessibilityLabel)
            statusItem.button?.setAccessibilityValue(model.menuBarHeaderLine)
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackAccessibility() }
        }
    }
}

/// A hosting view that draws but never takes a click, so the status
/// item's button under it still opens the menu.
private final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }
}
