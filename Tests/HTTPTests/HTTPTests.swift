import Foundation
import Testing
@testable import HTTP

@Suite("URLSessionHTTPClient", .serialized)
struct URLSessionHTTPClientTests {
    @Test("Sends the request it was given and returns the response")
    func sendsRequest() async throws {
        let request = URLRequest(url: URL(string: "https://api.example.com/v1/products/42")!)
        URLProtocolStub.stub = .init(data: Data("ok".utf8), status: 200, error: nil)

        let (data, response) = try await makeSUT().data(for: request)

        #expect(URLProtocolStub.observedRequest?.url == request.url)
        #expect(data == Data("ok".utf8))
        #expect(response.statusCode == 200)
    }

    @Test("Returns non-2xx responses instead of throwing")
    func returnsErrorStatus() async throws {
        URLProtocolStub.stub = .init(data: Data(), status: 404, error: nil)
        let (_, response) = try await makeSUT().data(for: anyRequest())
        #expect(response.statusCode == 404)
    }

    @Test("Fails when the session fails")
    func failsOnError() async {
        URLProtocolStub.stub = .init(data: nil, status: nil, error: URLError(.notConnectedToInternet))
        await #expect(throws: URLError.self) { try await makeSUT().data(for: anyRequest()) }
    }

    private func makeSUT() -> URLSessionHTTPClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        return URLSessionHTTPClient(session: URLSession(configuration: configuration))
    }
}

@Suite("Endpoint")
struct EndpointTests {
    @Test("Percent-encodes query values")
    func encodesQuery() {
        let request = Endpoint(path: "v1/products/search", queryItems: [URLQueryItem(name: "q", value: "milk & eggs")])
            .request(baseURL: URL(string: "https://api.example.com")!)
        #expect(request.url?.absoluteString == "https://api.example.com/v1/products/search?q=milk%20%26%20eggs")
    }

    @Test("Sets JSON headers and custom headers")
    func headers() {
        let request = Endpoint(path: "v1/orders", method: "POST", body: Data("{}".utf8), headers: ["Idempotency-Key": "k1"])
            .request(baseURL: URL(string: "https://api.example.com")!)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Idempotency-Key") == "k1")
    }
}

@Suite("Decorators")
struct DecoratorTests {
    @Test("Adds the bearer token")
    func auth() async throws {
        let spy = HTTPClientSpy(results: [.success(200)])
        let sut = AuthenticatedHTTPClient(decoratee: spy, tokenProvider: { "t0k3n" })
        _ = try await sut.data(for: anyRequest())
        #expect(spy.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer t0k3n")
    }

    @Test("Retries a GET after a 503, with backoff")
    func retriesGet() async throws {
        let spy = HTTPClientSpy(results: [.success(503), .success(503), .success(200)])
        let delays = DelayRecorder()
        let sut = RetryingHTTPClient(decoratee: spy, sleep: { await delays.record($0) })

        let (_, response) = try await sut.data(for: anyRequest())

        #expect(response.statusCode == 200)
        #expect(spy.requests.count == 3)
        #expect(await delays.values == [.milliseconds(300), .milliseconds(600)])
    }

    @Test("Never retries a POST without an idempotency key")
    func noRetryPost() async throws {
        let spy = HTTPClientSpy(results: [.success(503), .success(200)])
        var request = anyRequest()
        request.httpMethod = "POST"
        let (_, response) = try await RetryingHTTPClient(decoratee: spy, sleep: { _ in }).data(for: request)
        #expect(response.statusCode == 503)
        #expect(spy.requests.count == 1)
    }

    @Test("Retries a POST that has an idempotency key")
    func retryIdempotentPost() async throws {
        let spy = HTTPClientSpy(results: [.failure(URLError(.timedOut)), .success(201)])
        var request = anyRequest()
        request.httpMethod = "POST"
        request.setValue("key-1", forHTTPHeaderField: "Idempotency-Key")
        let (_, response) = try await RetryingHTTPClient(decoratee: spy, sleep: { _ in }).data(for: request)
        #expect(response.statusCode == 201)
    }
}

// MARK: - Helpers

func anyRequest() -> URLRequest { URLRequest(url: URL(string: "https://api.example.com/any")!) }

final class URLProtocolStub: URLProtocol, @unchecked Sendable {
    struct Stub {
        let data: Data?
        let status: Int?
        let error: Error?
    }

    nonisolated(unsafe) static var stub: Stub?
    nonisolated(unsafe) static var observedRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.observedRequest = request
        if let status = Self.stub?.status {
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        if let data = Self.stub?.data { client?.urlProtocol(self, didLoad: data) }
        if let error = Self.stub?.error {
            client?.urlProtocol(self, didFailWithError: error)
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

final class HTTPClientSpy: HTTPClient, @unchecked Sendable {
    enum Outcome {
        case success(Int)
        case failure(Error)
    }

    private var results: [Outcome]
    private(set) var requests: [URLRequest] = []

    init(results: [Outcome]) { self.results = results }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        switch results.removeFirst() {
        case .success(let status):
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        case .failure(let error):
            throw error
        }
    }
}

actor DelayRecorder {
    private(set) var values: [Duration] = []
    func record(_ duration: Duration) { values.append(duration) }
}
