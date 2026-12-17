#if DEBUG
import SwiftUI
import UIKit

/// Demo aid, debug builds only. `-showTouches` draws a dot under every finger, so taps and swipes show up
/// in screen recordings of the Simulator, which leaves them out.
struct TouchIndicators: ViewModifier {
    func body(content: Content) -> some View {
        if ProcessInfo.processInfo.arguments.contains("-showTouches") {
            content.background(WindowFinder())
        } else {
            content
        }
    }
}

extension View {
    func showsTouchesOnRequest() -> some View {
        modifier(TouchIndicators())
    }
}

/// Finds the app's window once the view is on screen and starts watching its touches.
private struct WindowFinder: UIViewRepresentable {
    func makeUIView(context: Context) -> FinderView { FinderView() }
    func updateUIView(_ view: FinderView, context: Context) {}

    final class FinderView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, let scene = window.windowScene, TouchWatcher.installed == nil else { return }
            let overlay = UIWindow(windowScene: scene)
            overlay.windowLevel = .alert + 1
            // Touches go straight through to the app below.
            overlay.isUserInteractionEnabled = false
            overlay.isHidden = false
            let watcher = TouchWatcher(overlay: overlay)
            window.addGestureRecognizer(watcher)
            TouchWatcher.installed = watcher
        }
    }
}

/// Sees every touch in the window without taking part in any gesture: it never recognises, cancels or delays.
private final class TouchWatcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
    /// Keeps the overlay window alive.
    static var installed: TouchWatcher?

    private let overlay: UIWindow
    private var dots: [ObjectIdentifier: UIView] = [:]

    init(overlay: UIWindow) {
        self.overlay = overlay
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            let dot = Self.makeDot()
            dot.center = touch.location(in: overlay)
            dot.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
            overlay.addSubview(dot)
            UIView.animate(withDuration: 0.12) { dot.transform = .identity }
            dots[ObjectIdentifier(touch)] = dot
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            dots[ObjectIdentifier(touch)]?.center = touch.location(in: overlay)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches, event: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches, event: event)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    private func lift(_ touches: Set<UITouch>, event: UIEvent) {
        for touch in touches {
            guard let dot = dots.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            UIView.animate(withDuration: 0.35, delay: 0.05) {
                dot.alpha = 0
                dot.transform = CGAffineTransform(scaleX: 1.4, y: 1.4)
            } completion: { _ in
                dot.removeFromSuperview()
            }
        }
        // Done with this sequence once every finger is up; failing never blocks other gestures.
        let allUp = event.allTouches?.allSatisfy { $0.phase == .ended || $0.phase == .cancelled } ?? true
        if allUp { state = .failed }
    }

    private static func makeDot() -> UIView {
        let dot = UIView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        dot.isUserInteractionEnabled = false
        dot.backgroundColor = UIColor.white.withAlphaComponent(0.55)
        dot.layer.cornerRadius = 22
        dot.layer.borderWidth = 1.5
        dot.layer.borderColor = UIColor.black.withAlphaComponent(0.25).cgColor
        dot.layer.shadowColor = UIColor.black.cgColor
        dot.layer.shadowOpacity = 0.25
        dot.layer.shadowRadius = 4
        dot.layer.shadowOffset = .zero
        return dot
    }
}
#endif
