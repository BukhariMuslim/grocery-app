import Foundation

/// A request described as data. Built into a `URLRequest` in one place.
public struct Endpoint: Sendable {
    public var path: String
    public var method = "GET"
    public var queryItems: [URLQueryItem] = []
    public var body: Data?
    public var headers: [String: String] = [:]
    public var cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy

    public init(path: String, method: String = "GET", queryItems: [URLQueryItem] = [], body: Data? = nil,
                headers: [String: String] = [:], cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy) {
        self.path = path
        self.method = method
        self.queryItems = queryItems
        self.body = body
        self.headers = headers
        self.cachePolicy = cachePolicy
    }

    public func request(baseURL: URL) -> URLRequest {
        var url = baseURL.appending(path: path)
        if !queryItems.isEmpty {
            url = url.appending(queryItems: queryItems)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.cachePolicy = cachePolicy
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }
}
