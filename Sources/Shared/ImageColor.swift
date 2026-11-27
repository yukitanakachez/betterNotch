import AppKit
import ImageIO
import SwiftUI

extension NSImage {
    /// Average colour of the image, lifted so it stays readable on a black notch.
    ///
    /// Draws the image into an 8×8 bitmap and averages it on the CPU: no Core Image
    /// context (which sets up GPU state and caches) for a single colour.
    func notchTint() -> Color? {
        guard let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        var red = 0, green = 0, blue = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            red += Int(pixels[i])
            green += Int(pixels[i + 1])
            blue += Int(pixels[i + 2])
        }
        let count = CGFloat(side * side) * 255
        let raw = NSColor(srgbRed: CGFloat(red) / count,
                          green: CGFloat(green) / count,
                          blue: CGFloat(blue) / count,
                          alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        raw.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let lifted = NSColor(hue: hue,
                             saturation: min(saturation, 0.75),
                             brightness: max(brightness, 0.8),
                             alpha: 1)
        return Color(nsColor: lifted)
    }

    /// Decodes a small version of encoded image data straight from the file format,
    /// without ever decoding the full-size image (ImageIO subsamples JPEGs as it reads).
    static func thumbnail(source: CGImageSource?, maxPixelSize: CGFloat) -> NSImage? {
        guard let source else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    static func thumbnail(data: Data, maxPixelSize: CGFloat) -> NSImage? {
        thumbnail(source: CGImageSourceCreateWithData(data as CFData, nil), maxPixelSize: maxPixelSize)
    }

    static func thumbnail(url: URL, maxPixelSize: CGFloat) -> NSImage? {
        thumbnail(source: CGImageSourceCreateWithURL(url as CFURL, nil), maxPixelSize: maxPixelSize)
    }

    /// A small bitmap copy, for images only ever shown small. Full-size images
    /// (artwork, app icons with 1024px representations) otherwise stay in memory.
    func downsampled(maxPixelSize: CGFloat) -> NSImage {
        let longest = max(size.width, size.height)
        guard longest > 0 else { return self }
        let scale = min(1, maxPixelSize / longest)
        let pixelSize = NSSize(width: max(1, (size.width * scale).rounded()),
                               height: max(1, (size.height * scale).rounded()))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(pixelSize.width),
                                         pixelsHigh: Int(pixelSize.height), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return self }
        rep.size = pixelSize
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        draw(in: NSRect(origin: .zero, size: pixelSize), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: pixelSize)
        image.addRepresentation(rep)
        return image
    }
}

/// Icons for apps, cached by bundle identifier.
@MainActor
enum AppIconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let hit = cache[bundleID] { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        // Shown at 12pt; keep a 32px copy instead of the full multi-size icon.
        let icon = NSWorkspace.shared.icon(forFile: url.path).downsampled(maxPixelSize: 32)
        cache[bundleID] = icon
        return icon
    }
}
