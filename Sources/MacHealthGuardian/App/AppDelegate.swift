import AppKit
import SwiftUI
import MacHealthGuardianCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let monitor = SystemMonitor()
    private let model = MonitorModel()
    private let renderer = StatusImageRenderer()
    private let login = LaunchAtLoginController()
    private let updater = UpdateController()
    private let updateItem = NSMenuItem(title: "检查更新…", action: nil, keyEquivalent: "")
    private var item: NSStatusItem?
    private let pop = MenuPresenter()
    private var resizeRevision = 0
    private var dashboard: NSWindow?
    private var overview: NSWindow?
    private var linksWindow: NSWindow?
    private var floating: NSPanel?
    private var tiles = [Bool: MovablePanel]()
    private var bridge = WidgetBridge()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = status
        guard let button = status.button else { return }
        button.target = self
        button.action = #selector(togglePanel)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.title = "雪鸡"
        pop.track(button, model: model)
        pop.onClose = { [weak self] in self?.updateCadence() }
        model.action = { [weak self] in self?.perform($0) }
        model.render = { [weak self] in self?.render() }
        model.loginEnabled = login.isEnabled
        if CommandLine.arguments.contains("--enable-event-processes") { model.preferences.names = true }
        model.start()
        monitor.onSnapshot = { [weak self] snapshot in
            guard let self else { return }
            self.model.ingest(snapshot)
            self.bridge.publish(snapshot)
        }
        updateCadence()
        monitor.start()
        if CommandLine.arguments.contains("--overview") { showOverview() }
        if model.preferences.restorePin == true { perform(.pin) }
        if model.preferences.restoreOverview == true { addTile(false, restoring: true) }
        if model.preferences.restoreNetwork == true { addTile(true, restoring: true) }
    }
    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
        model.stop()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show(.metric(.temperature))
        return true
    }
    private func updateCadence() {
        let active =
            pop.isShown || dashboard?.isVisible == true && dashboard?.isMiniaturized == false
            || (overview?.isVisible == true && overview?.isMiniaturized == false) || floating != nil
        monitor.changeInterval(active ? 1 : Double(model.preferences.backgroundSeconds ?? 2))
    }
    private func render() {
        updateCadence()
        guard let button = item?.button else { return }
        let width = button.window?.screen?.frame.width ?? 1200
        renderer.apply(to: button, model: model, maximum: min(520, width * 0.28))
    }
    @objc private func togglePanel() {
        guard let button = item?.button else { return }
        if pop.isShown {
            pop.dismiss()
            return
        }
        if NSApp.currentEvent?.type == .rightMouseUp {
            show(.appearance)
            return
        }
        model.loginEnabled = login.isEnabled
        pop.present(from: button, model: model)
        updateCadence()
    }
    private func show(_ screen: Screen) {
        pop.dismiss()
        let outgoing = overview
        if let outgoing {
            rememberOverview(outgoing)
            overview = nil
        }
        model.screen = screen
        if dashboard == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 930, height: 640),
                styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.isOpaque = false
            w.backgroundColor = .clear
            w.isMovableByWindowBackground = true
            w.titleVisibility = .hidden
            w.title = "赛博体温计"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentView = NSHostingView(rootView: Dashboard(model: model))
            w.contentMinSize = NSSize(width: 770, height: 548)
            w.setContentSize(NSSize(width: 930, height: 640))
            w.center()
            if !w.setFrameAutosaveName("DDQ.Monitor") { w.center() }
            dashboard = w
        }
        dashboard?.deminiaturize(nil)
        if let dashboard { WindowMotion.reveal(dashboard, replacing: outgoing) }
        model.setVisible("window", true)
        updateCadence()
        NSApp.activate(ignoringOtherApps: true)
    }
    private var grid: Bool { model.preferences.overviewGrid == true }
    private func showOverview() {
        pop.dismiss()
        let outgoing = dashboard
        if outgoing != nil {
            model.setVisible("window", false)
            model.stopProbe()
            dashboard = nil
        }
        if overview == nil {
            let w = NSWindow(
                contentRect: NSRect(origin: .zero, size: OverviewWindow.size(grid: grid)),
                styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            w.title = "简约总览"
            w.titlebarSeparatorStyle = .none
            w.isReleasedWhenClosed = false
            w.isMovableByWindowBackground = true
            w.delegate = self
            w.isOpaque = false
            w.backgroundColor = .clear
            w.titlebarAppearsTransparent = true
            w.contentView = NSHostingView(rootView: OverviewWindow(model: model))
            w.level = model.preferences.overviewPinned == true ? .floating : .normal
            overview = w
            resizeOverview(initial: true)
        }
        overview?.deminiaturize(nil)
        if let overview { WindowMotion.reveal(overview, replacing: outgoing) }
        updateCadence()
        NSApp.activate(ignoringOtherApps: true)
    }
    private func rememberOverview(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen), !window.isMiniaturized else { return }
        let key = grid ? "DDQ.grid.frame" : "DDQ.list.frame"
        model.defaults.set(NSStringFromRect(window.frame), forKey: key)
    }
    private func resizeOverview(initial: Bool) {
        guard let w = overview, !w.styleMask.contains(.fullScreen) else { return }
        resizeRevision += 1
        let revision = resizeRevision
        let visible = w.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? w.frame
        let before = w.frame
        let key = grid ? "DDQ.grid.frame" : "DDQ.list.frame"
        let minSize = OverviewWindow.minimum(grid: grid)
        let saved = model.defaults.string(forKey: key).map { NSRectFromString($0) }
        var frame =
            saved ?? w.frameRect(forContentRect: NSRect(origin: .zero, size: OverviewWindow.size(grid: grid)))
        if !initial {
            frame.origin = NSPoint(x: before.maxX - frame.width, y: before.maxY - frame.height)
        } else if saved == nil {
            frame.origin = NSPoint(x: visible.maxX - frame.width - 16, y: visible.maxY - frame.height - 12)
        }
        frame.size.height = min(max(minSize.height, frame.height), visible.height - 8)
        frame.size.width = min(max(minSize.width, frame.width), visible.width - 8)
        frame = TilePlacement.clamped(frame, in: visible)
        if initial || WindowMotion.reduced {
            w.contentMinSize = minSize
            w.setFrame(frame, display: true)
        } else {
            w.contentMinSize = NSSize(width: 334, height: 510)
            WindowMotion.animate(for: WindowMotion.reflowDuration) {
                w.animator().setFrame(frame, display: true)
            } completion: { [weak self, weak w] in
                guard let self, self.resizeRevision == revision, let w, self.overview === w else { return }
                w.contentMinSize = minSize
            }
        }
    }
    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === overview {
            if let overview { rememberOverview(overview) }
            overview = nil
            updateCadence()
            return
        }
        guard let w = notification.object as? NSWindow else { return }
        if w === linksWindow {
            linksWindow = nil
            return
        }
        if w === dashboard {
            model.setVisible("window", false)
            model.stopProbe()
            dashboard = nil
        }
        if w === floating {
            floating = nil
            model.preferences.restorePin = false
        }
        if w === tiles[true] {
            tiles[true] = nil
            model.preferences.restoreNetwork = false
        }
        if w === tiles[false] {
            tiles[false] = nil
            model.preferences.restoreOverview = false
        }
        updateCadence()
    }
    func windowDidMiniaturize(_ notification: Notification) {
        if notification.object as? NSWindow === dashboard {
            model.setVisible("window", false)
            model.stopProbe()
        }
        updateCadence()
    }
    func windowDidDeminiaturize(_ notification: Notification) {
        if notification.object as? NSWindow === dashboard { model.setVisible("window", true) }
        updateCadence()
    }

    private func obstacles(except panel: NSPanel? = nil) -> [NSRect] {
        let windows: [NSWindow?] = [overview, dashboard, floating, tiles[true], tiles[false]]
        return windows.compactMap { $0 }.filter { $0 !== panel && $0.isVisible }.map(\.frame)
    }

    private func addTile(_ network: Bool, restoring: Bool) {
        let tile = panel(
            DesktopTile(model: model, network: network), desktop: true, name: network ? "network" : "overview"
        )
        tiles[network] = tile
        tile.pinned = (network ? model.preferences.pinnedNetwork : model.preferences.pinnedSystem) == true
        tile.present(temporarily: !restoring)
        if !restoring {
            if network {
                model.preferences.restoreNetwork = true
            } else {
                model.preferences.restoreOverview = true
            }
        }
    }

    private func panel<V: View>(_ view: V, desktop: Bool, name: String) -> MovablePanel {
        let w = MovablePanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        let host = NSHostingView(rootView: view)
        w.isReleasedWhenClosed = false
        w.hidesOnDeactivate = false
        w.isMovable = true
        w.isMovableByWindowBackground = true
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        w.hasShadow = true
        w.isOpaque = false
        w.backgroundColor = .clear
        w.contentView = host
        w.setContentSize(host.fittingSize)
        w.delegate = self
        w.coordinateKey = "DDQ.PanelOrigin." + name
        w.place(avoiding: obstacles(), preferSaved: true)
        if !desktop {
            w.pinned = true
            w.present(temporarily: false)
        }
        return w
    }
    private func perform(_ command: MonitorCommand) {
        switch command {
        case .open(let page): show(page)
        case .overview: showOverview()
        case .overviewLayout:
            if let overview { rememberOverview(overview) }
            let next = !grid
            withAnimation(WindowMotion.reflow) { model.preferences.overviewGrid = next }
            resizeOverview(initial: false)
        case .overviewPin:
            let pinned = model.preferences.overviewPinned != true
            model.preferences.overviewPinned = pinned
            overview?.level = pinned ? .floating : .normal
        case .pin:
            pop.dismiss()
            if let floating {
                floating.orderFrontRegardless()
            } else {
                floating = panel(FloatingMonitor(model: model), desktop: false, name: "live")
                model.preferences.restorePin = true
            }
        case .closePin: floating?.close()
        case .widget(let network):
            if let tile = tiles[network] { tile.close() } else { addTile(network, restoring: false) }
        case .pinTile(let network):
            guard let tile = tiles[network] else { return }
            tile.pinned.toggle()
            if network {
                model.preferences.pinnedNetwork = tile.pinned
            } else {
                model.preferences.pinnedSystem = tile.pinned
            }
            tile.present(temporarily: false)
        case .showTile(let network):
            guard let tile = tiles[network] else { return }
            tile.present(temporarily: true)
            if !NSScreen.screens.contains(where: { $0.visibleFrame.contains(tile.frame) }) {
                tile.place(avoiding: obstacles(except: tile), preferSaved: false)
            }
        case .quit: NSApp.terminate(nil)
        case .update:
            pop.dismiss()
            updater.checkForUpdates(menuItem: updateItem)
        case .refresh: monitor.refresh()
        case .diagnose:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(
                AppDiagnosticReport.text(snapshot: model.snapshot), forType: .string)
            model.notice = "诊断信息已复制"
        case .login:
            do { try login.setEnabled(!login.isEnabled) } catch {
                let a = NSAlert(error: error)
                a.runModal()
            }
            model.loginEnabled = login.isEnabled
        case .openLink(let index):
            if let url = model.quickLinks.link(at: index)?.url { NSWorkspace.shared.open(url) }
        case .editLinks:
            pop.dismiss()
            if linksWindow == nil {
                let w = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 546, height: 446),
                    styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered,
                    defer: false)
                w.isReleasedWhenClosed = false
                w.delegate = self
                w.title = "管理快捷入口"
                w.contentView = NSHostingView(
                    rootView: QuickLinkEditor(model.quickLinks).monitorTheme(model.preferences))
                w.contentMinSize = NSSize(width: 480, height: 375)
                w.setContentSize(NSSize(width: 546, height: 446))
                w.center()
                linksWindow = w
            }
            linksWindow?.deminiaturize(nil)
            linksWindow?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
