import Foundation

/// What went wrong loading something, in terms the screen can act on.
public enum LoadError: Error, Equatable, Sendable {
    case offline            // "You're offline", retry when back
    case timedOut           // "Taking longer than usual", offer retry
    case notFound           // the thing was removed
    case serverUnavailable  // 5xx: "Try again in a moment"
    case invalidData        // we couldn't read the response
    case unexpectedStatus(Int)
    case cancelled          // nobody is waiting; show nothing

    /// Maps a transport error.
    public init(_ error: Error) {
        if let loadError = error as? LoadError {
            self = loadError
            return
        }
        switch (error as? URLError)?.code {
        case .notConnectedToInternet?, .networkConnectionLost?, .dataNotAllowed?: self = .offline
        case .timedOut?: self = .timedOut
        case .cancelled?: self = .cancelled
        default: self = error is CancellationError ? .cancelled : .serverUnavailable
        }
    }

    /// Maps an HTTP status that isn't a success.
    public init(status: Int) {
        switch status {
        case 404: self = .notFound
        case 500...599: self = .serverUnavailable
        default: self = .unexpectedStatus(status)
        }
    }
}
