import AppKit

@MainActor
enum DownloadsWindowOpener {
    static let scriptSource = """
    with timeout of 15 seconds
        set downloadsFolder to path to downloads folder
        tell application id "com.apple.finder"
            set downloadsWindow to make new Finder window to downloadsFolder
            set downloadsWindowID to id of downloadsWindow
            activate
            return downloadsWindowID
        end tell
    end timeout
    """

    @discardableResult
    static func openNewWindow() throws -> Int32 {
        guard let script = NSAppleScript(source: scriptSource) else {
            throw OpenError.failed("无法准备下载窗口，请稍后重试。")
        }

        var details: NSDictionary?
        let reply = script.executeAndReturnError(&details)
        if let details { throw failure(from: details) }

        let windowID = reply.int32Value
        guard windowID > 0 else {
            throw OpenError.failed("Finder 未确认创建新窗口，请稍后重试。")
        }
        return windowID
    }

    static func failure(from details: NSDictionary) -> OpenError {
        switch (details[NSAppleScript.errorNumber] as? NSNumber)?.intValue {
        case -1743:
            .automationDenied
        case -1712:
            .timedOut
        default:
            .failed(details[NSAppleScript.errorMessage] as? String ?? "Finder 暂时无法新建下载窗口，请稍后重试。")
        }
    }

    enum OpenError: LocalizedError, Equatable {
        case automationDenied
        case timedOut
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .automationDenied:
                "请在“系统设置 > 隐私与安全性 > 自动化”中，允许“动动枪赛博体温计”控制“访达”，然后重试。"
            case .timedOut:
                "Finder 响应超时，请稍后重试。"
            case .failed(let message):
                message
            }
        }
    }
}
