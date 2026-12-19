import Foundation
import CoreModels
import DesignSystem
import HTTP

/// Downloads product images and keeps decoded thumbnails in memory, keyed by URL and size.
/// Rows that ask for the same image at the same time share one download.
actor ThumbnailLoader: ImageLoading {
    private enum Entry {
        case loading(Task<Data, Error>)
        case ready(Data)
    }

    private let client: HTTPClient
    private var entries: [String: Entry] = [:]

    init(client: HTTPClient) {
        self.client = client
    }

    func thumbnail(for url: URL, maxPixelSize: Int) async throws -> Data {
        let key = "\(url.absoluteString)@\(maxPixelSize)"
        switch entries[key] {
        case .ready(let thumbnail):
            return thumbnail
        case .loading(let task):
            return try await task.value
        case nil:
            // No await between the check above and storing the task, so a second caller can't start another download.
            let task = Task { [client] in try await Self.download(url, maxPixelSize: maxPixelSize, client: client) }
            entries[key] = .loading(task)
            do {
                let thumbnail = try await task.value
                entries[key] = .ready(thumbnail)
                return thumbnail
            } catch {
                entries[key] = nil      // the next caller tries again
                throw error
            }
        }
    }

    private static func download(_ url: URL, maxPixelSize: Int, client: HTTPClient) async throws -> Data {
        let (data, response) = try await client.data(for: URLRequest(url: url))
        guard response.statusCode == 200,
              let thumbnail = ThumbnailDecoder.thumbnailData(from: data, maxPixelSize: maxPixelSize) else {
            throw URLError(.cannotDecodeContentData)
        }
        return thumbnail
    }
}
