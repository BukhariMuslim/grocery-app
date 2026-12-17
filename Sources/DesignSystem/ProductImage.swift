import SwiftUI
import ImageIO
import CoreModels

/// A product photo, loaded at the size it's shown and cancelled when it scrolls away.
public struct ProductImage: View {
    private let url: URL?
    private let size: CGFloat
    @Environment(\.imageLoader) private var loader
    @Environment(\.displayScale) private var scale
    @State private var image: CGImage?

    public init(url: URL?, size: CGFloat) {
        self.url = url
        self.size = size
    }

    public var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: scale).resizable().scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
        .task(id: url) {
            image = nil
            guard let url else { return }
            let pixels = Int(size * scale)
            guard let data = try? await loader.thumbnail(for: url, maxPixelSize: pixels) else { return }
            image = ThumbnailDecoder.image(from: data)
        }
    }
}

/// Decodes image data into a `CGImage`. Works on iOS and macOS.
public enum ThumbnailDecoder {
    public static func image(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Decodes at `maxPixelSize` on the longest side, so a large photo doesn't use full-size memory.
    public static func thumbnailData(from data: Data, maxPixelSize: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, thumbnail, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

/// Returns no image. The default before the app injects a real loader, and in previews.
public struct NoImages: ImageLoading {
    public init() {}
    public func thumbnail(for url: URL, maxPixelSize: Int) async throws -> Data { throw URLError(.fileDoesNotExist) }
}

public extension EnvironmentValues {
    @Entry var imageLoader: any ImageLoading = NoImages()
}
