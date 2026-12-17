import Foundation
import CoreModels
import DesignSystem
import HTTP

/// Downloads product images and keeps decoded thumbnails in memory, keyed by URL and size.
actor ThumbnailLoader: ImageLoading {
    private let client: HTTPClient
    private var cache: [String: Data] = [:]

    init(client: HTTPClient) {
        self.client = client
    }

    func thumbnail(for url: URL, maxPixelSize: Int) async throws -> Data {
        let key = "\(url.absoluteString)@\(maxPixelSize)"
        if let cached = cache[key] { return cached }
        let (data, response) = try await client.data(for: URLRequest(url: url))
        guard response.statusCode == 200,
              let thumbnail = ThumbnailDecoder.thumbnailData(from: data, maxPixelSize: maxPixelSize) else {
            throw URLError(.cannotDecodeContentData)
        }
        cache[key] = thumbnail
        return thumbnail
    }
}
