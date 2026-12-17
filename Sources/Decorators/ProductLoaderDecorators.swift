import Foundation
import os
import CoreModels

/// Saves every product it loads. A failed save never fails the load.
public final class CachingProductLoader: ProductLoader {
    private let decoratee: ProductLoader
    private let cache: ProductCache

    public init(decoratee: ProductLoader, cache: ProductCache) {
        self.decoratee = decoratee
        self.cache = cache
    }

    public func load(_ id: ProductID) async throws(LoadError) -> Product {
        let product = try await decoratee.load(id)
        try? await cache.save(product)
        return product
    }
}

/// Loads a product from the cache only. `.notFound` when it was never cached.
public final class LocalProductLoader: ProductLoader {
    private let cache: ProductCache

    public init(cache: ProductCache) {
        self.cache = cache
    }

    public func load(_ id: ProductID) async throws(LoadError) -> Product {
        guard let product = try? await cache.product(id) else { throw .notFound }
        return product
    }
}

/// Tries the primary loader; when it fails (and the caller is still waiting), tries the fallback.
/// If the fallback can't help either, the primary's error is the one that explains what happened.
public final class FallbackProductLoader: ProductLoader {
    private let primary: ProductLoader
    private let fallback: ProductLoader

    public init(primary: ProductLoader, fallback: ProductLoader) {
        self.primary = primary
        self.fallback = fallback
    }

    public func load(_ id: ProductID) async throws(LoadError) -> Product {
        do throws(LoadError) {
            return try await primary.load(id)
        } catch {
            // URLSession reports cancellation as URLError(.cancelled), so check the task, not the error type.
            if Task.isCancelled || error == .cancelled { throw error }
            do {
                return try await fallback.load(id)
            } catch _ {
                throw error
            }
        }
    }
}

/// Logs how long each product load takes. Added by the composer in Debug builds only.
public final class LoggingProductLoader: ProductLoader {
    private let decoratee: ProductLoader
    private let logger: Logger

    public init(decoratee: ProductLoader, logger: Logger = Logger(subsystem: "com.example.grocery", category: "products")) {
        self.decoratee = decoratee
        self.logger = logger
    }

    public func load(_ id: ProductID) async throws(LoadError) -> Product {
        let start = ContinuousClock.now
        do throws(LoadError) {
            let product = try await decoratee.load(id)
            logger.debug("Loaded product \(id.rawValue, privacy: .public) in \(ContinuousClock.now - start)")
            return product
        } catch {
            logger.error("Product \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            throw error
        }
    }
}
