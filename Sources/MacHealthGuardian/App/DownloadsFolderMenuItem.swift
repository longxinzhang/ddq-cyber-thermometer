import AppKit

@MainActor
final class DownloadsFolderMenuItem: NSMenuItem {
    init() {
        super.init(title: "打开访达下载文件夹", action: #selector(openDownloads), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func openDownloads() {
        Self.open()
    }

    static func open() {
        do {
            try DownloadsWindowOpener.openNewWindow()
        } catch {
            Self.showError(error.localizedDescription)
        }
    }

    private static func showError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "无法新建下载窗口"
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
