import Foundation
import Testing
@testable import SmartCache

@Suite("Measured fetching")
struct FetchTests{
    @Test("The cache measures how long a fetch took")
    func measuresRefetchCost() async throws{
        let cache = SmartCache<String, Blob>(configuration: .memoryOnly(limit: 1024 * kilobyte))

        _ = try await cache.value(for: "slow"){
            try await Task.sleep(for: .milliseconds(40))
            return Blob(byteSize: kilobyte, marker: 1)
        }
        _ = try await cache.value(for: "slow"){
            Blob(byteSize: kilobyte, marker: 1)
        }

        let statistics = await cache.statistics
        #expect(statistics.misses == 1)
        #expect(statistics.memoryHits == 1)
        #expect(statistics.secondsSaved >= 0.03)
    }

    @Test("Parallel lookups for one key run the fetch once")
    func coalescesConcurrentFetches() async throws{
        let cache = SmartCache<String, Blob>(configuration: .memoryOnly(limit: 1024 * kilobyte))
        let counter = CallCounter()

        await withTaskGroup(of: Void.self){ group in
            for _ in 0..<10{
                group.addTask{
                    _ = try? await cache.value(for: "shared"){
                        await counter.bump()
                        try await Task.sleep(for: .milliseconds(60))
                        return Blob(byteSize: kilobyte, marker: 1)
                    }
                }
            }
        }

        #expect(await counter.count == 1)
        #expect(await cache.statistics.coalescedFetches == 9)
    }

    @Test("A failed fetch caches nothing and is rethrown")
    func propagatesFetchError() async throws{
        let cache = SmartCache<String, Blob>(configuration: .memoryOnly(limit: 1024 * kilobyte))

        await #expect(throws: SmartCacheError.decodingFailed){
            _ = try await cache.value(for: "broken"){
                throw SmartCacheError.decodingFailed
            }
        }

        #expect(await cache.contains("broken") == false)
        #expect(await cache.statistics.misses == 1)
    }

    @Test("Statistics report the hit rate")
    func reportsHitRate() async throws{
        let cache = SmartCache<String, Blob>(configuration: .memoryOnly(limit: 1024 * kilobyte))

        for _ in 0..<4{
            _ = try await cache.value(for: "key"){
                Blob(byteSize: kilobyte, marker: 1)
            }
        }

        let statistics = await cache.statistics
        #expect(statistics.hits == 3)
        #expect(statistics.misses == 1)
        #expect(abs(statistics.hitRate - 0.75) < 0.0001)
    }

    @Test("Resetting statistics keeps the cached values")
    func resetKeepsValues() async throws{
        let cache = SmartCache<String, Blob>(configuration: .memoryOnly(limit: 1024 * kilobyte))

        await cache.insert(Blob(byteSize: kilobyte, marker: 1), for: "key")
        await cache.resetStatistics()

        #expect(await cache.contains("key"))
        #expect(await cache.statistics.hits == 0)
        #expect(await cache.statistics.memoryBytes == kilobyte)
    }
}
