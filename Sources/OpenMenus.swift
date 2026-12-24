import AppKit
import Combine

/// Knows when a menu is open. SwiftUI rebuilds a menu whenever anything it shows changes, and rebuilding an open one closes
/// its submenu. New numbers can arrive at any moment with Live sync, so an open menu keeps what it showed when it opened.
@MainActor final class OpenMenus: ObservableObject {
    @Published private(set) var isOpen = false
    private var shown: [ObjectIdentifier: Any] = [:]
    private var bag: [AnyCancellable] = []

    init() {
        let center = NotificationCenter.default
        center.publisher(for: NSMenu.didBeginTrackingNotification).sink { [weak self] _ in MainActor.assumeIsolated { self?.isOpen = true } }.store(in: &bag)
        center.publisher(for: NSMenu.didEndTrackingNotification).sink { [weak self] _ in MainActor.assumeIsolated { self?.isOpen = false } }.store(in: &bag)
    }

    /// `now`, or while a menu is open, what was last shown.
    func held<Model>(_ now: Model) -> Model {
        let key = ObjectIdentifier(Model.self)
        if isOpen, let before = shown[key] as? Model { return before }
        shown[key] = now
        return now
    }
}
