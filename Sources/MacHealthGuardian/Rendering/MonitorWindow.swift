import AppKit
import SwiftUI
import MacHealthGuardianCore

enum MonitorLayout: String {
    case list, grid, detail
    var frameKey: String { "DDQ.\(rawValue).frame" }
    var minimum: NSSize {
        self == .detail ? NSSize(width: 770, height: 548) : OverviewWindow.minimum(grid: self == .grid)
    }
    var size: NSSize {
        self == .detail ? NSSize(width: 930, height: 640) : OverviewWindow.size(grid: self == .grid)
    }

    func frame(saved: NSRect?, anchor: NSRect?, visible: NSRect) -> NSRect {
        let valid = saved.flatMap { $0.isEmpty || !$0.maxX.isFinite || !$0.maxY.isFinite ? nil : $0 }
        var result = valid ?? NSRect(origin: .zero, size: size)
        result.size.width = min(max(minimum.width, result.width), visible.width)
        result.size.height = min(max(minimum.height, result.height), visible.height)
        if let anchor {
            result.origin = NSPoint(x: anchor.maxX - result.width, y: anchor.maxY - result.height)
        } else if valid == nil {
            if self == .detail {
                result.origin = NSPoint(
                    x: visible.midX - result.width / 2, y: visible.midY - result.height / 2)
            } else {
                result.origin = NSPoint(
                    x: visible.maxX - result.width - 16, y: visible.maxY - result.height - 12)
            }
        }
        return TilePlacement.clamped(result, in: visible)
    }
}

/// The material is outside the conditional content. Changing layout keeps the
/// same native backdrop, with only the visible page mounted.
struct MonitorContent: View {
    let model: MonitorModel
    let mode: MonitorLayout
    var standalone = true
    var resources: URL? = Bundle.main.resourceURL
    var body: some View {
        Group {
            if mode == .detail {
                Dashboard(model: model)
            } else {
                OverviewWindow(model: model, grid: mode == .grid, resources: resources)
            }
        }.modifier(WindowTheme(model: model, background: standalone))
    }
}

struct WindowTheme: ViewModifier {
    let model: MonitorModel
    @State private var settings: MonitorSettings
    private let background: Bool
    init(model: MonitorModel, background: Bool = true) {
        self.background = background
        self.model = model
        _settings = State(initialValue: model.preferences)
    }
    func body(content: Content) -> some View {
        content.background { if background { WindowSurface(accent: .clear).ignoresSafeArea() } }
            .monitorTheme(settings)
            .onReceive(model.$preferences.removeDuplicates()) { updated in
                if updated.windowFinish != settings.windowFinish
                    || updated.windowClarity != settings.windowClarity
                    || updated.appearance != settings.appearance
                {
                    settings = updated
                }
            }
    }
}

/// NSHostingView can reset NSWindow's minimum size after a layout pass when
/// installed directly as its contentView. Let AppKit own the window geometry.
@MainActor final class WindowContainer: NSView {
    init<Content: View>(host: NSHostingView<Content>, size: NSSize) {
        super.init(frame: NSRect(origin: .zero, size: size))
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        host.frame = bounds
        addSubview(host)
    }
    required init?(coder: NSCoder) { nil }
}

@MainActor final class MonitorWindow: NSWindow {
    private let model: MonitorModel
    // At most one host per layout. Detached pages cannot resize or composite
    // with the active page. Retain them only during a burst of quick switches.
    private var pages = [MonitorLayout: NSHostingView<MonitorContent>]()
    private var expiry: Task<Void, Never>?
    var retainedLayouts: Set<MonitorLayout> { Set(pages.keys) }
    private(set) var mode: MonitorLayout
    init(model: MonitorModel, mode: MonitorLayout) {
        self.model = model
        self.mode = mode

        super.init(
            contentRect: NSRect(origin: .zero, size: mode.size),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        isOpaque = false
        backgroundColor = .clear
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        let base = NSHostingView(rootView: Color.clear.modifier(WindowTheme(model: model)))
        contentView = WindowContainer(host: base, size: mode.size)
        configure()
        attachPage()
    }
    override func close() {
        expiry?.cancel()
        pages.removeAll()
        super.close()
    }
    func remember() {
        guard !styleMask.contains(.fullScreen), !isMiniaturized else { return }
        model.defaults.set(NSStringFromRect(frame), forKey: mode.frameKey)
    }

    /// An explicit window opening restores that layout's saved frame. Only an
    /// in-window layout toggle should keep the current upper-right corner.
    func transition(to next: MonitorLayout, keepCorner: Bool = false) {
        guard mode != next else { return }
        remember()
        let before = mode
        if #unavailable(macOS 15) { disableScreenUpdatesUntilFlush() }
        pages[before]?.removeFromSuperview()
        mode = next
        configure(anchored: keepCorner && before != .detail && mode != .detail)
        if next != .detail, (model.preferences.overviewGrid == true) != (next == .grid) {
            model.preferences.overviewGrid = next == .grid
        }
        attachPage()
        expiry?.cancel()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard let self else { return }
            self.pages = self.pages.filter { $0.key == self.mode }
            self.expiry = nil
        }
    }

    private func attachPage() {
        guard let container = contentView else { return }
        let view: NSHostingView<MonitorContent>
        if let cached = pages[mode] {
            view = cached
        } else {
            view = NSHostingView(rootView: MonitorContent(model: model, mode: mode, standalone: false))
            view.sizingOptions = []
            view.wantsLayer = true
            view.autoresizingMask = [.width, .height]
            pages[mode] = view
        }
        view.frame = container.bounds
        container.addSubview(view)
        if isVisible { WindowMotion.reveal(view) }
    }

    private func configure(anchored: Bool = false) {
        title = mode == .detail ? "赛博体温计" : "简约总览"
        titleVisibility = mode == .detail ? .hidden : .visible
        level = mode != .detail && model.preferences.overviewPinned == true ? .floating : .normal
        guard !styleMask.contains(.fullScreen) else { return }
        // Lower the constraint before shrinking. Installing the final minimum
        // first would trigger a second resize and a second layout of every chart.
        contentMinSize = .zero
        var saved = model.defaults.string(forKey: mode.frameKey).map(NSRectFromString)
        if saved == nil, mode == .detail, model.defaults === UserDefaults.standard,
            setFrameUsingName("DDQ.Monitor")
        {
            saved = frame
        }
        let visible = saved.flatMap { rect in
            NSScreen.screens.first { $0.visibleFrame.contains(NSPoint(x: rect.midX, y: rect.midY)) }?
                .visibleFrame
        }
        let current = screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? frame
        let target = mode.frame(
            saved: saved, anchor: anchored ? frame : nil, visible: anchored ? current : visible ?? current)
        if target != frame { setFrame(target, display: false) }
        contentMinSize = mode.minimum
    }

    func restoreAfterFullScreen() {
        configure()
    }
}
