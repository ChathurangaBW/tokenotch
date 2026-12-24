import AppKit

/// A menu that is open must keep what it showed when it opened: rebuilding it would close its submenu.
@MainActor func menuTests() {
    func expect(_ n: String, _ ok: Bool) { check(n, ok ? 1 : 0, 1) }
    let menus = OpenMenus(), center = NotificationCenter.default, menu = NSMenu()
    expect("a closed menu follows the numbers", menus.held("10%") == "10%" && menus.held("11%") == "11%")
    center.post(name: NSMenu.didBeginTrackingNotification, object: menu)
    expect("an open menu stays as it was", menus.isOpen && menus.held("12%") == "11%" && menus.held("13%") == "11%")
    expect("menus are kept apart", menus.held(1) == 1 && menus.held(2) == 1)
    center.post(name: NSMenu.didEndTrackingNotification, object: menu)
    expect("it catches up after closing", !menus.isOpen && menus.held("14%") == "14%")
}
