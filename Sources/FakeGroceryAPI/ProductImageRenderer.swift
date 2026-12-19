import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#endif

/// Draws a simple placeholder product photo (a coloured tile with a circle), the same for the same ID.
enum ProductImageRenderer {
    static func png(for id: String, size: Int = 600) -> Data? {
        #if canImport(CoreGraphics)
        let hue = CGFloat(abs(id.unicodeScalars.reduce(7) { ($0 &* 31) &+ Int($1.value) }) % 360) / 360
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(color(hue: hue, saturation: 0.25, brightness: 0.97))
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        context.setFillColor(color(hue: hue, saturation: 0.6, brightness: 0.85))
        let inset = CGFloat(size) * 0.22
        context.fillEllipse(in: CGRect(x: inset, y: inset, width: CGFloat(size) - 2 * inset, height: CGFloat(size) - 2 * inset))
        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
        #else
        return nil
        #endif
    }

    #if canImport(CoreGraphics)
    private static func color(hue: CGFloat, saturation: CGFloat, brightness: CGFloat) -> CGColor {
        // HSB → RGB
        let h = hue * 6, i = floor(h), f = h - i
        let p = brightness * (1 - saturation), q = brightness * (1 - saturation * f), t = brightness * (1 - saturation * (1 - f))
        let (r, g, b): (CGFloat, CGFloat, CGFloat) = switch Int(i) % 6 {
        case 0: (brightness, t, p)
        case 1: (q, brightness, p)
        case 2: (p, brightness, t)
        case 3: (p, q, brightness)
        case 4: (t, p, brightness)
        default: (brightness, p, q)
        }
        return CGColor(red: r, green: g, blue: b, alpha: 1)
    }
    #endif
}
