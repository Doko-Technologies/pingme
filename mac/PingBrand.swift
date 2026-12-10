import AppKit
import SwiftUI

@MainActor
enum PingBrand {
    private static let logoImage = load("pingme-logo")
    private static let monitoringImage = menuImage("pingme-menu")
    private static let pausedImage = menuImage("pingme-menu-paused")

    static var logo: Image {
        logoImage.map(Image.init(nsImage:)) ?? Image(systemName: "p.square.fill")
    }

    static func menuLabel(monitoring: Bool) -> some View {
        let icon = monitoring ? monitoringImage : pausedImage
        return (icon.map(Image.init(nsImage:)) ?? Image(systemName: "p.square"))
            .accessibilityLabel(monitoring ? "PingMe, monitoring on" : "PingMe, monitoring paused")
    }

    private static func load(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "png").flatMap { NSImage(contentsOf: $0) }
    }

    private static func menuImage(_ name: String) -> NSImage? {
        guard let image = load(name) else { return nil }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }
}
