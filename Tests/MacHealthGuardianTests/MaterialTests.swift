import AppKit
import XCTest
@testable import MacHealthGuardian

final class MaterialTests: XCTestCase {
    func testMaterialKeepsTextLegibleAndFollowsSystemSettings() {
        for dark in [false, true] {
            for clarity in [0.0, 0.74, 1.0] {
                let p = WindowMaterialPolicy(
                    finish: .automatic, clarity: clarity, dark: dark, reduce: false, contrast: false)
                XCTAssertEqual(p.glass, WindowMaterialPolicy.supportsGlass)
                XCTAssertFalse(p.opaque)
                XCTAssertTrue((0...1).contains(p.baseOpacity))
                XCTAssertTrue((0...1).contains(p.cardOpacity))
                let frosted = WindowMaterialPolicy(
                    finish: .frost, clarity: clarity, dark: dark, reduce: false, contrast: false)
                XCTAssertFalse(frosted.glass)
                XCTAssertFalse(frosted.opaque)
                for scenario in [
                    (WindowFinish.opaque, false, false), (.automatic, true, false), (.frost, false, true),
                ] {
                    let forced = WindowMaterialPolicy(
                        finish: scenario.0, clarity: clarity, dark: dark, reduce: scenario.1,
                        contrast: scenario.2)
                    XCTAssertTrue(forced.opaque)
                    XCTAssertFalse(forced.glass)
                    XCTAssertEqual(forced.baseOpacity, 1)
                    XCTAssertEqual(forced.cardOpacity, 1)
                }
            }
        }
    }
    func testLegacySettingsAndVersionLabel() throws {
        let old = try JSONEncoder().encode(MonitorSettings())
        var pref = try JSONDecoder().decode(MonitorSettings.self, from: old)
        XCTAssertEqual(pref.windowClarity, 0.74)
        pref.clarity = -0.1
        XCTAssertEqual(pref.windowClarity, 0)
        pref.clarity = 1.4
        XCTAssertEqual(pref.windowClarity, 1)
        XCTAssertEqual(
            AppVersion.displayText(infoDictionary: [
                "CFBundleShortVersionString": "0.8.2", "DDQLocalRevision": "R3",
            ]), "版本 0.8.2 · R3")
    }

    @MainActor func testNativeBackdropUsesWholeWindowAndSwitchesWithoutStacking() async throws {
        _ = NSApplication.shared
        let v = NativeBackdrop(frame: NSRect(x: 0, y: 0, width: 370, height: 807))
        for _ in 0..<3 {
            v.configure(glass: WindowMaterialPolicy.supportsGlass, radius: 0)
            XCTAssertEqual(v.blur.state, .active)
            XCTAssertEqual(v.blur.blendingMode, .behindWindow)
            XCTAssertEqual(v.glassLayer != nil, WindowMaterialPolicy.supportsGlass)
            v.setFrameSize(NSSize(width: 930, height: 640))
            v.layoutSubtreeIfNeeded()
            XCTAssertEqual(v.blur.frame, v.bounds)
            if let layer = v.glassLayer { XCTAssertEqual(layer.frame, v.bounds) }
            XCTAssertNil(v.hitTest(.zero))
            v.configure(glass: false, radius: 16)
            XCTAssertEqual(v.subviews.count, 1)
            XCTAssertNil(v.glassLayer)
            XCTAssertEqual(v.blur.layer?.cornerRadius, 16)
        }
    }
}
