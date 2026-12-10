import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Rasterizes the flat geometry used by The Ping. Typography lives in the SVG wordmarks.
private struct ArtworkError: Error {}

private final class Artwork: NSObject, XMLParserDelegate {
    private let context: CGContext
    private let pixels: Int
    var failed = false

    init(context: CGContext, pixels: Int) {
        self.context = context
        self.pixels = pixels
    }

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        do {
            try draw(element, attributes)
        } catch {
            failed = true
            parser.abortParsing()
        }
    }

    private func draw(_ element: String, _ attributes: [String: String]) throws {
        func number(_ key: String, default fallback: Double? = nil) throws -> CGFloat {
            let value = attributes[key].flatMap(Double.init) ?? fallback
            guard let value, value.isFinite else { throw ArtworkError() }
            return CGFloat(value)
        }

        let path: CGPath
        switch element {
        case "svg":
            let box = (attributes["viewBox"] ?? "").split(separator: " ").compactMap { Double($0) }
            guard box.count == 4, box.allSatisfy(\.isFinite), box[2] > 0, box[3] > 0 else {
                throw ArtworkError()
            }
            context.translateBy(x: 0, y: CGFloat(pixels))
            context.scaleBy(x: CGFloat(pixels) / box[2], y: -CGFloat(pixels) / box[3])
            context.translateBy(x: -box[0], y: -box[1])
            return
        case "rect":
            let rect = try CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
            let radius = try number("rx", default: 0)
            path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case "circle":
            let radius = try number("r")
            let rect = try CGRect(x: number("cx") - radius, y: number("cy") - radius,
                                  width: 2 * radius, height: 2 * radius)
            path = CGPath(ellipseIn: rect, transform: nil)
        case "path":
            path = try makePath(attributes["d"] ?? "")
        default:
            throw ArtworkError()
        }

        if let fill = try color(attributes["fill"]) {
            context.setFillColor(fill)
            context.addPath(path)
            context.fillPath()
        }
        if let stroke = try color(attributes["stroke"]) {
            context.setStrokeColor(stroke)
            context.setLineWidth(try number("stroke-width", default: 1))
            context.setLineCap(attributes["stroke-linecap"] == "round" ? .round : .butt)
            context.setLineJoin(attributes["stroke-linejoin"] == "round" ? .round : .miter)
            context.addPath(path)
            context.strokePath()
        }
    }

    private func makePath(_ source: String) throws -> CGPath {
        let tokens = source.replacingOccurrences(of: "[MVHC]", with: " $0 ", options: .regularExpression)
            .split(whereSeparator: { $0.isWhitespace || $0 == "," })
        var index = 0
        var point = CGPoint.zero
        let path = CGMutablePath()

        func readNumber() throws -> CGFloat {
            guard index < tokens.count, let value = Double(tokens[index]), value.isFinite else {
                throw ArtworkError()
            }
            index += 1
            return CGFloat(value)
        }

        func readPoint() throws -> CGPoint {
            try CGPoint(x: readNumber(), y: readNumber())
        }

        while index < tokens.count {
            let command = tokens[index]
            index += 1
            switch command {
            case "M":
                point = try readPoint()
                path.move(to: point)
            case "V":
                point.y = try readNumber()
                path.addLine(to: point)
            case "H":
                point.x = try readNumber()
                path.addLine(to: point)
            case "C":
                let first = try readPoint()
                let second = try readPoint()
                point = try readPoint()
                path.addCurve(to: point, control1: first, control2: second)
            default:
                throw ArtworkError()
            }
        }
        return path
    }

    private func color(_ source: String?) throws -> CGColor? {
        guard let source, source != "none" else { return nil }
        guard source.first == "#", source.count == 7, let rgb = UInt32(source.dropFirst(), radix: 16) else {
            throw ArtworkError()
        }
        let rgba: [CGFloat] = [CGFloat((rgb >> 16) & 255) / 255, CGFloat((rgb >> 8) & 255) / 255,
                               CGFloat(rgb & 255) / 255, 1]
        guard let space = context.colorSpace, let color = CGColor(colorSpace: space, components: rgba) else {
            throw ArtworkError()
        }
        return color
    }
}

private func rasterize(_ source: URL, pixels: Int) throws -> CGImage {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let parser = XMLParser(contentsOf: source) else { throw ArtworkError() }
    let artwork = Artwork(context: context, pixels: pixels)
    parser.delegate = artwork
    guard parser.parse(), !artwork.failed, let image = context.makeImage() else { throw ArtworkError() }
    return image
}

private func render(from source: URL, to destination: URL, size: String) throws {
    if size == "icns" {
        let points = [16, 32, 128, 256, 512]
        guard let writer = CGImageDestinationCreateWithURL(destination as CFURL, UTType.icns.identifier as CFString,
                                                           points.count * 2, nil) else { throw ArtworkError() }
        for pointSize in points {
            for scale in [1, 2] {
                let image = try rasterize(source, pixels: pointSize * scale)
                let dpi = 72 * scale
                CGImageDestinationAddImage(writer, image, [
                    kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi
                ] as CFDictionary)
            }
        }
        guard CGImageDestinationFinalize(writer) else { throw ArtworkError() }
    } else {
        guard let pixels = Int(size), (1...1024).contains(pixels),
              let writer = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString,
                                                           1, nil) else { throw ArtworkError() }
        CGImageDestinationAddImage(writer, try rasterize(source, pixels: pixels), nil)
        guard CGImageDestinationFinalize(writer) else { throw ArtworkError() }
    }
}

do {
    let args = CommandLine.arguments
    guard args.count == 4 else { throw ArtworkError() }
    try render(from: URL(fileURLWithPath: args[1]), to: URL(fileURLWithPath: args[2]), size: args[3])
} catch {
    FileHandle.standardError.write(Data("Could not render PingMe SVG artwork.\n".utf8))
    exit(1)
}
