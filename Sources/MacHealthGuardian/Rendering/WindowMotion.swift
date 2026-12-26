import AppKit
import SwiftUI

@MainActor enum WindowMotion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static let reflowDuration = 0.32
    static var reflow: Animation? {
        reduced ? nil : .timingCurve(0.22, 0.78, 0.24, 1, duration: reflowDuration)
    }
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

    static func reveal(_ incoming: NSWindow, replacing outgoing: NSWindow?) {
        guard let outgoing, outgoing.isVisible, !reduced else {
            outgoing?.close()
            incoming.alphaValue = 1
            incoming.makeKeyAndOrderFront(nil)
            return
        }
        outgoing.ignoresMouseEvents = true
        incoming.alphaValue = 0
        incoming.makeKeyAndOrderFront(nil)
        animate(for: 0.18) {
            incoming.animator().alphaValue = 1
            outgoing.animator().alphaValue = 0
        } completion: {
            outgoing.close()
        }
    }
}

/// Keep one short-lived hosting controller for quick reopen. An inactive popover
/// keeps its measured layout briefly, then releases both view and controller.
@MainActor final class MenuPresenter: NSObject, NSPopoverDelegate {
    private let panel = NSPopover()
    private var cached: NSHostingController<MenuPanel>?
    private var expiry: Task<Void, Never>?
    private var sampling: Task<Void, Never>?
    private var closing = false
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
    func track(_ button: NSStatusBarButton, model: MonitorModel) {
        self.model = model
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self,
            userInfo: nil)
        button.addTrackingArea(area)
    }
    @objc func mouseEntered(with event: NSEvent) {
        guard !panel.isShown, cached == nil else { return }
        preparing?.cancel()
        preparing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled, let self, !self.panel.isShown, self.cached == nil, let model = self.model
            else { return }
            _ = self.makeHost(model)
            self.scheduleRelease()
        }
    }
    @objc func mouseExited(with event: NSEvent) { preparing?.cancel() }
    private func makeHost(_ model: MonitorModel) -> NSHostingController<MenuPanel> {
        if let cached { return cached }
        let host = NSHostingController(rootView: MenuPanel(model: model))
        host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        cached = host
        panel.contentViewController = host
        panel.contentSize = host.view.fittingSize
        return host
    }
    func present(from anchor: NSStatusBarButton, model: MonitorModel) {
        preparing?.cancel()
        self.model = model
        expiry?.cancel()
        token += 1
        closing = false
        let host = makeHost(model)
        if !panel.isShown {
            panel.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        }
        if let window = host.view.window {
            window.alphaValue = WindowMotion.reduced ? 1 : 0.14
            WindowMotion.animate(for: 0.155) { window.animator().alphaValue = 1 }
        }
        let revision = token
        sampling?.cancel()
        sampling = Task { [weak self, weak model] in
            try? await Task.sleep(for: .milliseconds(175))
            guard !Task.isCancelled, let self, self.token == revision, self.isShown else { return }
            model?.setVisible("pop", true)
        }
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
        WindowMotion.animate(for: 0.105) {
            window.animator().alphaValue = 0
        } completion: { [weak self] in
            guard let self, self.token == revision, self.closing else { return }
            self.panel.close()
        }
    }
    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        if WindowMotion.reduced { return true }
        dismiss()
        return false
    }
    func popoverDidClose(_ notification: Notification) {
        sampling?.cancel()
        model?.setVisible("pop", false)
        cached?.view.window?.alphaValue = 1
        closing = false
        onClose?()
        scheduleRelease()
    }
    private func scheduleRelease() {
        expiry?.cancel()
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, !self.panel.isShown else { return }
            self.panel.contentViewController = nil
            self.cached = nil
        }
    }
}
