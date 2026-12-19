import Foundation

/// Routes a `URLSession`'s requests to a `FakeGroceryServer`, so the real `URLSessionHTTPClient`, URL cache and
/// request encoding run end to end with no network.
///
///     let configuration = URLSessionConfiguration.ephemeral
///     FakeGroceryURLProtocol.install(server, in: configuration)
///     let client = URLSessionHTTPClient(session: URLSession(configuration: configuration))
public final class FakeGroceryURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) private static var server: FakeGroceryServer?
    private var loading: Task<Void, Never>?

    public static func install(_ server: FakeGroceryServer, in configuration: URLSessionConfiguration) {
        Self.server = server
        configuration.protocolClasses = [FakeGroceryURLProtocol.self]
    }

    override public class func canInit(with request: URLRequest) -> Bool { true }
    override public class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override public func startLoading() {
        guard let server = Self.server else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let request = self.request
        // URLProtocol calls back on its own thread; the client is only touched from finish/fail.
        let loader = UncheckedSendable(self)
        loading = Task {
            do {
                let (data, response) = try await server.data(for: request)
                loader.value.finish(data, response, for: request)
            } catch {
                loader.value.fail(error)
            }
        }
    }

    private func finish(_ data: Data, _ response: HTTPURLResponse, for request: URLRequest) {
        let real = HTTPURLResponse(url: request.url!, statusCode: response.statusCode, httpVersion: "HTTP/1.1",
                                   headerFields: response.allHeaderFields as? [String: String])!
        client?.urlProtocol(self, didReceive: real, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func fail(_ error: Error) {
        client?.urlProtocol(self, didFailWithError: error)
    }

    override public func stopLoading() {
        loading?.cancel()
    }
}

/// URLProtocol isn't Sendable, but the URL loading system serialises its callbacks for one instance.
private struct UncheckedSendable<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
