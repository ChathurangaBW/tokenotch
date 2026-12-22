import Foundation

/// Panel geometry, kept free of AppKit so the tests can check it on every screen size.
enum PanelLayout {
    /// The window is larger than the visible panel to leave room for its shadow.
    static let window = CGSize(width: 340, height: 520)
    static let panelWidth: CGFloat = 280
    static let menuBarGap: CGFloat = 5
    static let edgeGap: CGFloat = 8

    /// Frame hanging from the menu bar, centred on `anchorX`, with the visible panel kept on screen.
    /// All values are points, so it works the same at any resolution or scaling.
    static func frame(screen: CGRect, menuBar: CGFloat, anchorX: CGFloat) -> CGRect {
        let half = panelWidth / 2 + edgeGap
        let x = min(max(anchorX, screen.minX + half), screen.maxX - half)
        return CGRect(x: (x - window.width / 2).rounded(), y: (screen.maxY - menuBar - window.height).rounded(),
                      width: window.width, height: window.height)
    }
}
