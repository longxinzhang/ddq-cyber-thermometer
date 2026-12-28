import AppKit
import XCTest
@testable import MacHealthGuardian

final class DownloadsWindowOpenerTests: XCTestCase {
    @MainActor
    func testNewWindowScriptCompilesWithoutExecutingIt() async {
        let script = NSAppleScript(source: DownloadsWindowOpener.scriptSource)
        var details: NSDictionary?

        XCTAssertNotNil(script)
        XCTAssertEqual(script?.compileAndReturnError(&details), true, "\(String(describing: details))")
    }

    @MainActor
    func testAutomationDeniedProvidesSettingsInstructions() async {
        let error = DownloadsWindowOpener.failure(from: [NSAppleScript.errorNumber: NSNumber(value: -1743)])

        XCTAssertEqual(error, .automationDenied)
        XCTAssertTrue(error.localizedDescription.contains("自动化"))
        XCTAssertTrue(error.localizedDescription.contains("访达"))
    }

    @MainActor
    func testTimeoutIsRecognized() async {
        let error = DownloadsWindowOpener.failure(from: [NSAppleScript.errorNumber: NSNumber(value: -1712)])

        XCTAssertEqual(error, .timedOut)
        XCTAssertTrue(error.localizedDescription.contains("超时"))
    }

    @MainActor
    func testOtherFinderErrorsPreserveTheReportedMessage() async {
        let error = DownloadsWindowOpener.failure(from: [
            NSAppleScript.errorNumber: NSNumber(value: -1728),
            NSAppleScript.errorMessage: "无法找到下载文件夹"
        ])

        XCTAssertEqual(error, .failed("无法找到下载文件夹"))
    }

    @MainActor
    func testMissingErrorDetailsHaveAFallbackMessage() async {
        let error = DownloadsWindowOpener.failure(from: [:])

        XCTAssertEqual(error, .failed("Finder 暂时无法新建下载窗口，请稍后重试。"))
    }
}
