import AppKit
import SwiftUI

/// Popover coordinates belong to the clicked status item. The standalone
/// window's saved frame (which may belong to another display) is never used.
struct StatusOverviewLayout: Equatable {
    let grid: Bool
    let allowsGrid: Bool
    let size: NSSize
    let contentSize: NSSize

    init(grid requested: Bool, button: NSRect, visible: NSRect) {
        // Reserve space for AppKit's arrow and screen insets. The Dock can
        // reduce the space below the menu even on a tall external display.
        let width = max(1, visible.width - 44)
        let height = max(1, min(button.minY, visible.maxY) - visible.minY - 36)
        allowsGrid = width >= OverviewWindow.minimum(grid: true).width
        grid = requested && allowsGrid
        let normal = grid ? NSSize(width: 740, height: 568) : NSSize(width: 370, height: 704)
        let minimum = OverviewWindow.minimum(grid: grid)
        size = NSSize(width: min(normal.width, width), height: min(normal.height, height))
        contentSize = NSSize(width: max(minimum.width, size.width), height: max(minimum.height, size.height))
    }

    @MainActor static func resolve(grid: Bool, anchor: NSStatusBarButton) -> Self? {
        guard let window = anchor.window, !anchor.bounds.isEmpty else { return nil }
        let button = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        guard let screen = window.screen ?? NSScreen.screens.first(where: { $0.frame.intersects(button) })
        else {
            return nil
        }
        return Self(grid: grid, button: button, visible: screen.visibleFrame)
    }
}

/// A single NSPopover owns just one of the two views. Only the ordinary
/// panel requires process rankings and is eligible for hover preloading.
struct StatusContent: View {
    let model: MonitorModel
    let overview: StatusOverviewLayout?
    var mode: MenuClick { overview == nil ? .panel : .overview }

    var body: some View {
        if let overview {
            let page = OverviewWindow(model: model, grid: overview.grid, popover: overview)
                .frame(width: overview.contentSize.width, height: overview.contentSize.height)
            Group {
                if overview.size != overview.contentSize {
                    ScrollView([.vertical, .horizontal]) { page }
                } else {
                    page
                }
            }
            .frame(width: overview.size.width, height: overview.size.height)
            .background(WindowSurface(accent: .clear, insidePopover: true))
            .monitorTheme(model.preferences)
        } else {
            MenuPanel(model: model)
        }
    }
}
