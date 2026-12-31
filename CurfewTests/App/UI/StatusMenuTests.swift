import AppKit
@testable import Curfew
import CurfewAtmosphere
import Foundation
import Testing

/// The menu bar menu is a real `NSMenu`: Curfew's status card on top, then
/// native items the system draws, highlights and binds to shortcuts.
@MainActor
struct StatusMenuTests {
    /// The card has its own edge on every side; a separator under it would
    /// draw a second border.
    @Test("Native commands follow the status card directly, with Quit after its own separator")
    func entriesWhileQuitIsAllowed() {
        #expect(CurfewStatusMenu.entries(allowsQuit: true) == [
            .status, .command(.openCurfew), .command(.settings), .separator, .command(.quit)
        ])
    }

    @Test("While a lock withholds Quit the menu ends at Settings…")
    func entriesWhileQuitIsWithheld() {
        #expect(CurfewStatusMenu.entries(allowsQuit: false) == [
            .status, .command(.openCurfew), .command(.settings)
        ])
    }

    @Test("Pause for today appears only outside lockout and opens more input")
    func pauseForTodayEntriesAndTitle() {
        #expect(CurfewStatusMenu.entries(allowsQuit: true, allowsPauseForToday: true) == [
            .status, .command(.openCurfew), .command(.pauseForToday),
            .command(.settings), .separator, .command(.quit)
        ])
        #expect(CurfewStatusMenu.entries(allowsQuit: false, allowsPauseForToday: false) == [
            .status, .command(.openCurfew), .command(.settings)
        ])
        #expect(StatusMenuCommand.pauseForToday.title == "Pause for today\u{2026}")
        #expect(StatusMenuCommand.pauseForToday.keyEquivalent.isEmpty)
    }

    @Test("Commands use the system's titles and shortcuts")
    func commandTitlesAndShortcuts() {
        #expect(StatusMenuCommand.openCurfew.title == "Open Curfew")
        #expect(StatusMenuCommand.openCurfew.keyEquivalent.isEmpty)
        // A command that opens a window asking for more input ends in an
        // ellipsis, as every native Settings… item does.
        #expect(StatusMenuCommand.settings.title == "Settings\u{2026}")
        #expect(StatusMenuCommand.settings.keyEquivalent == ",")
        #expect(StatusMenuCommand.quit.title == "Quit Curfew")
        #expect(StatusMenuCommand.quit.keyEquivalent == "q")
    }

    @Test("The built menu is native items under exactly one hosted view")
    func builtMenu() throws {
        let menu = NSMenu()
        let statusView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        CurfewStatusMenu.populate(
            menu, entries: CurfewStatusMenu.entries(allowsQuit: true),
            statusView: statusView, target: nil
        )
        #expect(menu.items.count == 5)
        #expect(menu.items[0].view === statusView)
        #expect(menu.items.dropFirst().allSatisfy { $0.view == nil })
        #expect(menu.items.filter(\.isSeparatorItem).count == 1)
        #expect(menu.items[3].isSeparatorItem)
        let commands = menu.items.filter { !$0.isSeparatorItem && $0.view == nil }
        #expect(commands.map(\.title) == [
            "Open Curfew", "Settings\u{2026}", "Quit Curfew"
        ])
        let settings = try #require(menu.items.first { $0.title == "Settings\u{2026}" })
        #expect(settings.keyEquivalent == ",")
        #expect(settings.keyEquivalentModifierMask == .command)
        // Plain titles, as native menu-bar menus write commands.
        #expect(settings.image == nil)
    }

    @Test("The menu keeps no padding above the card, so the sky meets its top edge")
    func noTopPadding() throws {
        let menu = NSMenu()
        let getter = NSSelectorFromString("_hasPaddingOnEdge:")
        try #require(menu.responds(to: getter))
        typealias HasPadding = @convention(c) (AnyObject, Selector, UInt) -> Bool
        let hasPadding = unsafeBitCast(menu.method(for: getter), to: HasPadding.self)
        let top = NSRectEdge.maxY.rawValue
        #expect(hasPadding(menu, getter, top))
        CurfewStatusMenu.removeTopPadding(from: menu)
        #expect(!hasPadding(menu, getter, top))
    }

    @Test("Rebuilding for a lock removes Quit from a menu that had it")
    func rebuildDropsQuit() {
        let menu = NSMenu()
        let statusView = NSView()
        CurfewStatusMenu.populate(
            menu, entries: CurfewStatusMenu.entries(allowsQuit: true),
            statusView: statusView, target: nil
        )
        CurfewStatusMenu.populate(
            menu, entries: CurfewStatusMenu.entries(allowsQuit: false),
            statusView: statusView, target: nil
        )
        #expect(menu.items.count == 3)
        #expect(!menu.items.contains { $0.title == "Quit Curfew" })
    }
}

/// The status card is the top of the menu itself: the sky runs to the menu's
/// edges under the menu's own corners, and its text starts on the same edge
/// as the native titles below it.
@MainActor
struct MenuStatusCardLayoutTests {
    @Test("The sky is flush with the menu: full width, the menu's own top corners, no inset")
    func skyIsFlush() {
        #expect(MenuStatusCard.width == MenuStatusCard.menuWidth)
        #expect(MenuStatusCard.topCornerRadius == MenuStatusCard.menuCornerRadius)
    }

    @Test("Card text starts on the leading edge of the native menu titles")
    func sharesTitleEdge() {
        #expect(MenuStatusCard.contentInset == MenuStatusCard.nativeTitleLeading)
    }

    @Test("Every block shares one leading edge, and the actions span the text column")
    func textRegions() throws {
        let size = MenuStatusCard.skySize(forCardHeight: MenuStatusCard.tallestCardHeight)
        let regions = MenuStatusCard.textRegions(in: size)
        let leading = Double(MenuStatusCard.contentInset / MenuStatusCard.width)
        let oneThing = try #require(regions.oneThing)
        let actions = try #require(regions.actions)
        for region in [regions.numerals, regions.line, oneThing, actions] {
            #expect(abs(region.minX - leading) < 0.001)
        }
        #expect(abs(actions.maxX - (1 - leading)) < 0.001)
        #expect(oneThing.minY > actions.maxY)
        #expect(oneThing.maxY < regions.line.minY)
        #expect(regions.line.maxY < regions.numerals.minY + 0.02)
        // The card is all sky: the actions sit on its bottom inset, above the horizon.
        #expect(actions.minY > HorizonGeometry.horizon)
    }

    /// A 320-point card has no open sky: wherever the sun or moon stands, it
    /// lands on the countdown, the one thing or an action at some hour.
    @Test("The card keeps the sky's colour and bands but draws no sun or moon")
    func skyWithoutBodies() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let frame = HorizonMoment(
            now: start.addingTimeInterval(3 * 3600), dayStart: start,
            curfew: start.addingTimeInterval(11 * 3600),
            nextUnlock: start.addingTimeInterval(24 * 3600)
        ).frame
        let sky = MenuStatusCard.sky(for: frame)
        #expect(frame.sunWeight > 0)
        #expect(sky.sunWeight == 0)
        #expect(sky.moonWeight == 0)
        #expect(sky.elevation == frame.elevation)
    }
}
