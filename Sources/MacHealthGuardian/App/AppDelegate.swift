import AppKit
import SwiftUI
import MacHealthGuardianCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let monitor = SystemMonitor()
    private let model: MonitorModel
    private var customRenderer: StatusImageRenderer?
    private let login = LaunchAtLoginController()
    private let updater = UpdateController()
    private lazy var nativeMenu = NativeStatusMenu(model: model, login: login)
    private var item: NSStatusItem?
    private let pop = MenuPresenter()
    private var primary: MonitorWindow?
    private var dashboard: MonitorWindow? { primary?.mode == .detail ? primary : nil }
    private var overview: MonitorWindow? { primary?.mode == .detail ? nil : primary }
    private var linksWindow: NSWindow?
    private var floating: NSPanel?
    private var tiles = [Bool: MovablePanel]()
    private var bridge = WidgetBridge()

    override convenience init() {
        self.init(model: MonitorModel())
    }

    init(model: MonitorModel) {
        self.model = model
        super.init()
    }

    func configureStatusItem(_ status: NSStatusItem) {
        item = status
        pop.onClose = { [weak self] in self?.updateCadence() }
        model.action = { [weak self] in self?.perform($0) }
        model.render = { [weak self] in self?.render() }
        model.loginEnabled = login.isEnabled
        render()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureStatusItem(NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength))
        if CommandLine.arguments.contains("--enable-event-processes") { model.preferences.names = true }
        let notifications = NSWorkspace.shared.notificationCenter
        notifications.addObserver(
            self, selector: #selector(screenSleep), name: NSWorkspace.screensDidSleepNotification, object: nil
        )
        notifications.addObserver(
            self, selector: #selector(screenWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        model.start()
        monitor.onSnapshot = { [weak self] snapshot in
            guard let self else { return }
            self.model.ingest(snapshot)
            self.bridge.publish(snapshot)
        }
        monitor.start()
        if CommandLine.arguments.contains("--overview") { showOverview() }
        if model.preferences.restorePin == true { perform(.pin) }
        if model.preferences.restoreOverview == true { addTile(false, restoring: true) }
        if model.preferences.restoreNetwork == true { addTile(true, restoring: true) }
    }
    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        primary?.remember()
        monitor.stop()
        model.stop()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show(.metric(.temperature))
        return true
    }
    @objc private func screenSleep(_ note: Notification) {
        model.setScreenAwake(false)
        pop.dismiss()
        updateCadence()
    }
    @objc private func screenWake(_ note: Notification) {
        model.setScreenAwake(true)
        monitor.refresh()
    }
    private func updateCadence() {
        let active =
            nativeMenu.isOpen || pop.isShown
            || (primary?.isVisible == true && primary?.isMiniaturized == false) || floating != nil
        monitor.changeInterval(
            active && model.screenAwake ? 1 : Double(model.preferences.backgroundInterval))
    }
    private func render() {
        updateCadence()
        guard model.screenAwake, let item, let button = item.button else { return }
        guard model.preferences.usesCustomBar else {
            if customRenderer != nil {
                pop.dismiss()
                pop.untrack(button)
                customRenderer = nil
                button.action = nil
                button.target = nil
                button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            }
            nativeMenu.render(on: item)
            return
        }
        if customRenderer == nil {
            item.menu = nil
            item.length = NSStatusItem.variableLength
            button.target = self
            button.action = #selector(togglePanel)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            pop.track(button, model: model)
            customRenderer = StatusImageRenderer()
        }
        let width = button.window?.screen?.frame.width ?? 1200
        customRenderer?.apply(to: button, model: model, maximum: min(520, width * 0.28))
    }
    @objc private func togglePanel() {
        let event = NSApp.currentEvent
        handleStatusClick(rightClick: event?.type == .rightMouseUp, modifiers: event?.modifierFlags ?? [])
    }
    private func handleStatusClick(rightClick: Bool, modifiers: NSEvent.ModifierFlags) {
        guard let button = item?.button else { return }
        if rightClick || modifiers.contains(.control) {
            show(.appearance)
            return
        }
        let preferred = model.preferences.menuClick
        let action = modifiers.contains(.option) ? preferred.alternate : preferred
        if pop.visibleMode == action {
            pop.dismiss()
        } else {
            presentMenu(action, from: button)
        }
    }
    private func presentMenu(_ mode: MenuClick, from button: NSStatusBarButton) {
        if mode == .panel { model.loginEnabled = login.isEnabled }
        pop.present(from: button, model: model, mode: mode)
        updateCadence()
    }
    private var grid: Bool { model.preferences.overviewGrid == true }
    private func show(_ screen: Screen) {
        model.selectScreen(screen)
        present(.detail)
    }
    private func showOverview() {
        present(grid ? .grid : .list)
    }

    private func present(_ mode: MonitorLayout) {
        pop.dismiss()
        if mode != .detail, dashboard != nil {
            model.setVisible("window", false)
            model.stopProbe()
        }
        let window = primary ?? MonitorWindow(model: model, mode: mode)
        if primary == nil {
            window.delegate = self
            primary = window
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.transition(to: mode)
        if !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
        if mode == .detail { model.setVisible("window", true) }
        updateCadence()
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
    }
    func windowWillEnterFullScreen(_ notification: Notification) {
        if notification.object as? NSWindow === primary { primary?.remember() }
    }
    func windowDidExitFullScreen(_ notification: Notification) {
        if notification.object as? NSWindow === primary { primary?.restoreAfterFullScreen() }
    }
    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow else { return }
        if w === linksWindow {
            linksWindow = nil
            return
        }
        if w === primary {
            primary?.remember()
            model.setVisible("window", false)
            model.stopProbe()
            primary = nil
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
        let windows: [NSWindow?] = [primary, floating, tiles[true], tiles[false]]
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
        case .menuPanel:
            if let button = item?.button { presentMenu(.panel, from: button) }
        case .bookmark: model.bookmark()
        case .downloads:
            pop.dismiss()
            DownloadsFolderMenuItem.open()
        case .detachMenuOverview:
            if let mode = pop.detachOverview() { present(mode) }
        case .menuOverview:
            if let button = item?.button { presentMenu(.overview, from: button) }
        case .overview: showOverview()
        case .menuOverviewLayout:
            if let button = item?.button { pop.switchOverviewLayout(from: button) }
        case .overviewLayout:
            if let overview {
                overview.transition(to: overview.mode == .grid ? .list : .grid, keepCorner: true)
            }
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
            updater.checkForUpdates(menuItem: nativeMenu.updateItem)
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
            if let url = model.quickLinks.link(at: index)?.url {
                NSWorkspace.shared.open(url)
            } else {
                editLinks(addingAt: index)
            }
        case .editLinks: editLinks()
        }
    }

    private func editLinks(addingAt index: Int? = nil) {
        pop.dismiss()
        if linksWindow == nil {
            let w = QuickLinkWindow(model: model, addingAt: index)
            w.delegate = self
            linksWindow = w
        }
        linksWindow?.deminiaturize(nil)
        linksWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
