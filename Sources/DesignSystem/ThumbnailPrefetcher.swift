import Foundation
import CoreModels

/// Starts thumbnail loads for rows just below the screen, so their images are ready when they scroll in.
/// The loader shares and caches downloads, so a prefetch nobody ends up needing only warms the cache:
/// there's nothing worth cancelling.
@MainActor
public final class ThumbnailPrefetcher {
    private let loader: ImageLoading
    private var requested: Set<String> = []

    public init(loader: ImageLoading) {
        self.loader = loader
    }

    public func prefetch(_ urls: [URL], maxPixelSize: Int) {
        for url in urls where requested.insert("\(url.absoluteString)@\(maxPixelSize)").inserted {
            Task { [loader] in _ = try? await loader.thumbnail(for: url, maxPixelSize: maxPixelSize) }
        }
    }
}
