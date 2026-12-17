import XCTest
import WebKit
@testable import ECG

final class IllustrationMotionTests: XCTestCase {
    @MainActor
    func testBundledIllustrationsLoadAnimateAndPause() async throws {
        for resource in ["welcome", "checkECG", "profileConnected", "notification", "vestConnected", "bluetoothAllow", "careTeam", "controlCenter", "vestSearching", "recordingComplete", "recordingProcessing"] {
            let player = IllustrationPlayer(resource: resource, fallbackName: "MotherWelcome")
            player.frame = CGRect(x: 0, y: 0, width: 340, height: 350)
            player.layoutIfNeeded()
            let web = try XCTUnwrap(player.subviews.compactMap { $0 as? WKWebView }.first)
            defer { player.stop() }
            var ready = false
            for _ in 0..<100 {
                if let value = try? await web.evaluateJavaScript("document.readyState === 'complete' && (document.images.length > 0 || document.querySelector('#art svg') !== null) && Array.from(document.images).every(i => i.complete && i.naturalWidth > 0)"), value as? Bool == true {
                    ready = true
                    break
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertTrue(ready, "All bundled vector assets must load: \(resource)")
            guard ready else { continue }
            let count = try await web.evaluateJavaScript("document.getAnimations().length") as? Int
            XCTAssertGreaterThan(count ?? 0, 0)
            let sample = "Array.from(document.querySelectorAll('[data-motion-for], [data-node-id]')).map(e => getComputedStyle(e).transform).join('|')"
            _ = try await web.evaluateJavaScript("window.setMotionActive(false); document.getAnimations().forEach(a => a.currentTime = 0); true")
            let first = try await web.evaluateJavaScript(sample) as? String
            _ = try await web.evaluateJavaScript("document.getAnimations().forEach(a => a.currentTime = 450); true")
            let second = try await web.evaluateJavaScript(sample) as? String
            XCTAssertNotEqual(first, second, "Exported Figma keyframes must move vector layers: \(resource)")
            _ = try await web.evaluateJavaScript("window.setMotionActive(true); true")
            let running = try await web.evaluateJavaScript("document.getAnimations().every(a => a.playState === 'running')") as? Bool
            XCTAssertEqual(running, true)
            _ = try await web.evaluateJavaScript("window.setMotionActive(false); true")
            let paused = try await web.evaluateJavaScript("document.getAnimations().every(a => a.playState === 'paused')") as? Bool
            XCTAssertEqual(paused, true)
            // Include the maternal blink: its closed pose is between 1597 and 1957 ms.
            for moment in [0, 450, 1200, 1800, 1999] {
                _ = try await web.evaluateJavaScript("document.getAnimations().forEach(a => a.currentTime = \(moment)); true")
                try await Task.sleep(for: .milliseconds(80))
                let snapshot = try await web.takeSnapshot(configuration: nil)
                let attachment = XCTAttachment(image: snapshot)
                attachment.name = "\(resource) — \(moment)ms"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }
}
