import Foundation

/// Adds the auth header to every request. Endpoints stay plain data.
public final class AuthenticatedHTTPClient: HTTPClient {
    private let decoratee: HTTPClient
    private let tokenProvider: @Sendable () async throws -> String

    public init(decoratee: HTTPClient, tokenProvider: @escaping @Sendable () async throws -> String) {
        self.decoratee = decoratee
        self.tokenProvider = tokenProvider
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var signed = request
        signed.setValue("Bearer \(try await tokenProvider())", forHTTPHeaderField: "Authorization")
        return try await decoratee.data(for: signed)
    }
}

/// Retries requests that are safe to repeat, for failures that might go away, with backoff.
public final class RetryingHTTPClient: HTTPClient {
    private let decoratee: HTTPClient
    private let maxAttempts: Int
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(decoratee: HTTPClient, maxAttempts: Int = 3,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.decoratee = decoratee
        self.maxAttempts = maxAttempts
        self.sleep = sleep
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var attempt = 1
        while true {
            do {
                let (data, response) = try await decoratee.data(for: request)
                guard response.statusCode >= 500, attempt < maxAttempts, isSafeToRetry(request) else {
                    return (data, response)
                }
            } catch let error as URLError where error.code == .timedOut || error.code == .networkConnectionLost {
                guard attempt < maxAttempts, isSafeToRetry(request) else { throw error }
            }
            try await sleep(.milliseconds(300 * (1 << (attempt - 1))))   // 300, 600, 1200 ms
            attempt += 1
        }
    }

    private func isSafeToRetry(_ request: URLRequest) -> Bool {
        request.httpMethod == "GET" || request.value(forHTTPHeaderField: "Idempotency-Key") != nil
    }
}
