import AppKit
import Combine
import SwiftUI

@MainActor enum WindowMotion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static func animate(
        for duration: Double, _ changes: () -> Void,
        completion: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        guard !reduced else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                changes()
            }
            completion()
            return
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.78, 0.24, 1)
            changes()
        } completionHandler: {
            Task { @MainActor in completion() }
        }
    }

    /// One composited fade, no snapshots and no resizing the charts on every frame.
    static func reveal(_ view: NSView) {
        guard let layer = view.layer else { return }
        layer.removeAnimation(forKey: "layoutFade")
        guard !reduced else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.72
        fade.toValue = 1
        fade.duration = 0.14
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "layoutFade")
    }
}

/// Keep one short-lived hosting controller for quick reopen. An inactive popover
/// keeps its measured layout briefly, then releases both view and controller.
@MainActor final class MenuPresenter: NSObject, NSPopoverDelegate {
    private let panel = NSPopover()
    private var cached: NSHostingController<StatusContent>?
    private var expiry: Task<Void, Never>?
    private var sampling: Task<Void, Never>?
    private var closing = false
    private var closeDeadline: Task<Void, Never>?
    private var token = 0
    private weak var model: MonitorModel?
    var onClose: (() -> Void)?
    var isShown: Bool { panel.isShown && !closing }

    override init() {
        super.init()
        panel.behavior = .transient
        panel.animates = false
        panel.delegate = self
    }

    private var preparing: Task<Void, Never>?
    private var trackingArea: NSTrackingArea?
    private var clickPreference: AnyCancellable?
    private var buttonResize: AnyCancellable?
    var hasCachedPanel: Bool { cached?.rootView.mode == .panel }
    var visibleMode: MenuClick? { isShown ? cached?.rootView.mode : nil }
    var overviewLayout: StatusOverviewLayout? { cached?.rootView.overview }
    var presentedFrame: NSRect? { isShown ? cached?.view.window?.frame : nil }
    var presentedContentSize: NSSize? { isShown ? cached?.view.bounds.size : nil }
    func track(_ button: NSStatusBarButton, model: MonitorModel) {
        self.model = model
        clickPreference = model.$preferences.map(\.menuClick).removeDuplicates().sink { [weak self] click in
            if click == .overview { self?.releaseIfHidden() }
        }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self,
            userInfo: nil)
        trackingArea = area
        button.addTrackingArea(area)
    }
    func untrack(_ button: NSStatusBarButton) {
        if let trackingArea { button.removeTrackingArea(trackingArea) }
        trackingArea = nil
        clickPreference = nil
        releaseIfHidden()
    }
    // AppKit resizes the status item and moves its window in separate passes.
    // Re-anchor after both settle, and only while a popover is visible.
    private func follow(_ button: NSStatusBarButton) {
        guard let window = button.window else { return }
        button.postsFrameChangedNotifications = true
        let notifications = NotificationCenter.default
        buttonResize = notifications.publisher(for: NSView.frameDidChangeNotification, object: button)
            .merge(with: notifications.publisher(for: NSWindow.didMoveNotification, object: window))
            .debounce(for: .milliseconds(90), scheduler: RunLoop.main)
            .sink { [weak self, weak button] _ in
                guard let self, self.isShown, let button, button.window != nil, !button.bounds.isEmpty else {
                    return
                }
                self.panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            }
    }

    @objc func mouseEntered(with event: NSEvent) {
        guard model?.screenAwake == true, model?.preferences.menuClick == .panel, !panel.isShown,
            cached == nil
        else { return }
        preparing?.cancel()
        preparing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled, let self, !self.panel.isShown, self.cached == nil,
                let model = self.model,
                model.screenAwake, model.preferences.menuClick == .panel
            else { return }
            _ = self.makeHost(model)
            self.scheduleRelease()
        }
    }
    @objc func mouseExited(with event: NSEvent) { preparing?.cancel() }
    private func makeHost(_ model: MonitorModel, overview: StatusOverviewLayout? = nil)
        -> NSHostingController<StatusContent>
    {
        let content = StatusContent(model: model, overview: overview)
        let host: NSHostingController<StatusContent>
        if let cached {
            if cached.rootView.overview == overview { return cached }
            host = cached
            host.rootView = content
        } else {
            host = NSHostingController(rootView: content)
            host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
            cached = host
            panel.contentViewController = host
        }
        panel.contentSize = overview?.size ?? host.view.fittingSize
        return host
    }

    func switchOverviewLayout(from anchor: NSStatusBarButton) {
        guard visibleMode == .overview, let model, let old = overviewLayout, old.allowsGrid,
            let next = StatusOverviewLayout.resolve(grid: !old.grid, anchor: anchor)
        else { return }
        model.preferences.overviewGrid = next.grid
        let host = makeHost(model, overview: next)
        panel.positioningRect = anchor.bounds
        WindowMotion.reveal(host.view)
    }

    func present(from anchor: NSStatusBarButton, model: MonitorModel, mode: MenuClick = .panel) {
        let overview: StatusOverviewLayout?
        if mode == .overview {
            guard
                let layout = StatusOverviewLayout.resolve(
                    grid: model.preferences.overviewGrid == true, anchor: anchor)
            else { return }
            overview = layout
        } else {
            overview = nil
        }
        let switching = isShown
        preparing?.cancel()
        self.model = model
        expiry?.cancel()
        closeDeadline?.cancel()
        sampling?.cancel()
        token += 1
        closing = false
        if mode == .overview { model.setVisible("pop", false) }
        let host = makeHost(model, overview: overview)
        if !panel.isShown {
            panel.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        } else {
            panel.positioningRect = anchor.bounds
        }
        if panel.isShown { follow(anchor) }
        if switching {
            WindowMotion.reveal(host.view)
        } else if let window = host.view.window {
            window.alphaValue = WindowMotion.reduced ? 1 : 0.14
            WindowMotion.animate(for: 0.155) { window.animator().alphaValue = 1 }
        }
        if mode == .overview {
            if !panel.isShown { releaseIfHidden() }
            return
        }
        let revision = token
        sampling = Task { [weak self, weak model] in
            try? await Task.sleep(for: .milliseconds(175))
            guard !Task.isCancelled, let self, self.token == revision else { return }
            guard self.isShown else {
                self.releaseIfHidden()
                return
            }
            model?.setVisible("pop", true)
        }
    }

    /// Close before opening the regular window so the two chart hosts never
    /// crossfade. Use the actual visible layout (narrow screens can fall back to a list).
    func detachOverview() -> MonitorLayout? {
        guard visibleMode == .overview, let layout = overviewLayout else { return nil }
        panel.close()
        return layout.grid ? .grid : .list
    }

    func dismiss() {
        guard isShown else { return }
        closing = true
        token += 1
        sampling?.cancel()
        model?.setVisible("pop", false)
        let revision = token
        guard let window = cached?.view.window, !WindowMotion.reduced else {
            panel.close()
            return
        }
        // A sleeping display can defer the animation completion indefinitely.
        // Bind both ways of finishing to this close, never to the next opening.
        let finish: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, self.token == revision, self.closing else { return }
            self.panel.close()
        }
        closeDeadline = Task {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            finish()
        }
        WindowMotion.animate(
            for: 0.105,
            {
                window.animator().alphaValue = 0
            }, completion: finish)
    }
    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        if WindowMotion.reduced { return true }
        dismiss()
        return false
    }
    func popoverDidClose(_ notification: Notification) {
        buttonResize = nil
        closeDeadline?.cancel()
        closeDeadline = nil
        sampling?.cancel()
        model?.setVisible("pop", false)
        cached?.view.window?.alphaValue = 1
        closing = false
        onClose?()
        scheduleRelease()
    }
    private func releaseIfHidden() {
        preparing?.cancel()
        expiry?.cancel()
        guard !panel.isShown, cached != nil else { return }
        panel.contentViewController = nil
        cached = nil
    }
    private func scheduleRelease() {
        expiry?.cancel()
        if overviewLayout != nil || model?.preferences.menuClick == .overview || model?.screenAwake == false {
            releaseIfHidden()
            return
        }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, !self.panel.isShown else { return }
            self.releaseIfHidden()
        }
    }
}
