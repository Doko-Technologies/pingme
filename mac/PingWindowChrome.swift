import AppKit
import SwiftUI

/// Tint the native title bar using the window background without replacing window chrome.
struct PingWindowChrome: NSViewRepresentable {
    let background: Color

    func makeNSView(context: Context) -> ChromeView {
        ChromeView()
    }

    func updateNSView(_ view: ChromeView, context: Context) {
        view.background = NSColor(background)
    }

    final class ChromeView: NSView {
        var background: NSColor? { didSet { applyAppearance() } }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyAppearance()
        }

        private func applyAppearance() {
            guard let window, let background else { return }
            window.backgroundColor = background
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
        }
    }
}
