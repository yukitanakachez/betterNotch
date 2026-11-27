import AppKit

/// Where the hardware notch is on a screen, and how big it is.
struct NotchGeometry {
    let screen: NSScreen

    /// `.notched`: the built-in notched display if there is one, otherwise the
    /// main display. `.main`: the display with the menu bar.
    static func preferredScreen(_ choice: AppSettings.DisplayChoice) -> NSScreen? {
        let primary = NSScreen.screens.first
        switch choice {
        case .notched:
            return NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? primary
        case .main:
            return primary
        }
    }

    var hasHardwareNotch: Bool { screen.safeAreaInsets.top > 0 }

    /// Size of the physical notch. Screens without one get a menu-bar-height pill.
    var notchSize: CGSize {
        if hasHardwareNotch,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            return CGSize(width: width, height: screen.safeAreaInsets.top)
        }
        let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
        return CGSize(width: 180, height: max(menuBarHeight, 24))
    }
}
