import AppKit

/// The warning's windows, one per display per Space the person has visited.
///
/// macOS hides a window that joins every Space for the whole Space slide and
/// brings it back about half a second after the slide ends, so a swipe
/// between desktops uncovered the screen under the dim and the notice. A
/// window that belongs to one Space slides in with that Space's content
/// instead. AppKit can only place a window on the Space the person is on, so
/// each Space gets its window the first time the person arrives there.
@MainActor
struct SpaceWindows<Key: Hashable, Window: AnyObject> {
    private var byDisplay: [Key: [Window]] = [:]
    private let isOnActiveSpace: (Window) -> Bool

    init(isOnActiveSpace: @escaping (Window) -> Bool) {
        self.isOnActiveSpace = isOnActiveSpace
    }

    var all: [Window] {
        byDisplay.values.flatMap(\.self)
    }

    var isEmpty: Bool {
        byDisplay.isEmpty
    }

    var keys: [Key] {
        Array(byDisplay.keys)
    }

    func windows(for key: Key) -> [Window] {
        byDisplay[key] ?? []
    }

    /// The display's window on the Space the person is on, made with `make`
    /// when this Space has none yet.
    mutating func windowOnActiveSpace(
        for key: Key, make: () -> Window
    ) -> (window: Window, isNew: Bool) {
        if let window = byDisplay[key]?.first(where: isOnActiveSpace) {
            return (window, false)
        }
        let window = make()
        byDisplay[key, default: []].append(window)
        return (window, true)
    }

    /// Forgets displays that are gone and hands back their windows.
    mutating func removeDisplays(except connected: Set<Key>) -> [Window] {
        let gone = byDisplay.keys.filter { !connected.contains($0) }
        return gone.flatMap { byDisplay.removeValue(forKey: $0) ?? [] }
    }

    mutating func removeAll() -> [Window] {
        defer { byDisplay.removeAll() }
        return all
    }
}

extension SpaceWindows where Window: NSWindow {
    init() {
        self.init { $0.isOnActiveSpace }
    }
}

/// Calls `onChange` after each switch of the active Space while started.
@MainActor
final class ActiveSpaceObserver {
    private let onChange: @MainActor () -> Void
    private var token: NSObjectProtocol?

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    func start() {
        guard token == nil else { return }
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange() }
        }
    }

    func stop() {
        guard let token else { return }
        NSWorkspace.shared.notificationCenter.removeObserver(token)
        self.token = nil
    }
}
