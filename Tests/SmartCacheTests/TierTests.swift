import Foundation
import Testing
@testable import SmartCache

@Suite("Tier ladder")
struct TierTests{

    @Test("An entry is compressed instead of being dropped")
    func demotesToCompressedTier() async{
        let cache = SmartCache<String, Blob>(configuration: .memoryOnly(limit: 150_000, compressing: true))

        await cache.insert(Blob(byteSize: 100_000, marker: 1), for: "a", cost: CacheCost(seconds: 2))
        await cache.insert(Blob(byteSize: 100_000, marker: 2), for: "b", cost: CacheCost(seconds: 1))

        #expect(await cache.tier(of: "a") == .memory)
        #expect(await cache.tier(of: "b") == .compressed)
        #expect(await cache.statistics.demotions == 1)
        #expect(await cache.statistics.evictions == 0)
    }

    @Test("A compressed entry still answers lookups and comes back decoded")
    func readsFromCompressedTier() async{
        let cache = SmartCache<String, Blob>(configuration: .memoryOnly(limit: 150_000, compressing: true))

        await cache.insert(Blob(byteSize: 100_000, marker: 1), for: "a", cost: CacheCost(seconds: 2))
        await cache.insert(Blob(byteSize: 100_000, marker: 2), for: "b", cost: CacheCost(seconds: 1))

        let restored = await cache.value(for: "b")

        #expect(restored?.marker == 2)
        #expect(restored?.byteSize == 100_000)
        #expect(await cache.statistics.compressedHits == 1)
        #expect(await cache.tier(of: "b") == .memory)
    }

    @Test("Compression that does not shrink the entry is not worth doing")
    func skipsUselessCompression() async{
        let cache = SmartCache<String, Data>(configuration: .memoryOnly(limit: 3 * kilobyte, compressing: true))

        await cache.insert(Data(repeating: 1, count: 2 * kilobyte), for: "a", cost: CacheCost(seconds: 3))
        await cache.insert(Data(repeating: 2, count: 2 * kilobyte), for: "b", cost: CacheCost(seconds: 2))

        #expect(await cache.contains("b") == false)
        #expect(await cache.statistics.demotions == 0)
        #expect(await cache.statistics.evictions == 1)
    }

    @Test("Without the compressed tier an entry is dropped right away")
    func memoryOnlyWithoutCompression() async{
        let cache = SmartCache<String, Blob>(configuration: .memoryOnly(limit: 150_000, compressing: false))

        await cache.insert(Blob(byteSize: 100_000, marker: 1), for: "a", cost: CacheCost(seconds: 2))
        await cache.insert(Blob(byteSize: 100_000, marker: 2), for: "b", cost: CacheCost(seconds: 1))

        #expect(await cache.contains("b") == false)
        #expect(await cache.statistics.demotions == 0)
        #expect(await cache.statistics.evictions == 1)
    }

    @Test("Data that does not compress goes straight to disk")
    func incompressibleDataGoesToDisk() async{
        let configuration = SmartCacheConfiguration(
            memoryLimit: 3 * kilobyte,
            diskLimit: 1024 * kilobyte,
            diskDirectory: temporaryDirectory()
        )
        let cache = SmartCache<String, Data>(configuration: configuration)

        await cache.insert(Data(repeating: 1, count: 2 * kilobyte), for: "a", cost: CacheCost(seconds: 3))
        await cache.insert(Data(repeating: 2, count: 2 * kilobyte), for: "b", cost: CacheCost(seconds: 2))

        #expect(await cache.tier(of: "b") == .disk)
        #expect(await cache.statistics.diskBytes == 2 * kilobyte)

        let restored = await cache.value(for: "b")

        #expect(restored?.count == 2 * kilobyte)
        #expect(await cache.statistics.diskHits == 1)
    }

    @Test("A cheap entry is dropped rather than written to disk")
    func doesNotSpendDiskOnCheapEntries() async{
        let configuration = SmartCacheConfiguration(
            memoryLimit: kilobyte,
            diskLimit: 1024 * kilobyte,
            tiers: [.memory, .disk],
            diskDirectory: temporaryDirectory()
        )
        let cache = SmartCache<String, Data>(configuration: configuration)

        await cache.insert(Data(repeating: 1, count: 2 * kilobyte), for: "cheap", cost: CacheCost(seconds: 0.001))

        #expect(await cache.contains("cheap") == false)
        #expect(await cache.statistics.diskBytes == 0)
        #expect(await cache.statistics.evictions == 1)
    }

    @Test("An expensive entry is kept on disk and read back")
    func keepsExpensiveEntryOnDisk() async{
        let configuration = SmartCacheConfiguration(
            memoryLimit: kilobyte,
            diskLimit: 1024 * kilobyte,
            tiers: [.memory, .disk],
            diskDirectory: temporaryDirectory()
        )
        let cache = SmartCache<String, Data>(configuration: configuration)

        await cache.insert(Data(repeating: 7, count: 2 * kilobyte), for: "expensive", cost: CacheCost(seconds: 2))

        #expect(await cache.tier(of: "expensive") == .disk)
        #expect(await cache.value(for: "expensive")?.first == 7)
    }

    @Test("The disk budget is enforced too")
    func enforcesDiskLimit() async{
        let configuration = SmartCacheConfiguration(
            memoryLimit: kilobyte,
            diskLimit: 2 * kilobyte,
            tiers: [.memory, .disk],
            diskDirectory: temporaryDirectory()
        )
        let cache = SmartCache<String, Data>(configuration: configuration)

        await cache.insert(Data(repeating: 1, count: 2 * kilobyte), for: "a", cost: CacheCost(seconds: 3))
        await cache.insert(Data(repeating: 2, count: 2 * kilobyte), for: "b", cost: CacheCost(seconds: 2))

        #expect(await cache.count == 1)
        #expect(await cache.statistics.diskBytes == 2 * kilobyte)
    }

    @Test("Removing everything clears memory and disk")
    func removeAllClearsEverything() async{
        let configuration = SmartCacheConfiguration(
            memoryLimit: kilobyte,
            diskLimit: 1024 * kilobyte,
            tiers: [.memory, .disk],
            diskDirectory: temporaryDirectory()
        )
        let cache = SmartCache<String, Data>(configuration: configuration)

        await cache.insert(Data(repeating: 1, count: 2 * kilobyte), for: "a", cost: CacheCost(seconds: 3))
        await cache.removeAll()

        #expect(await cache.isEmpty)
        #expect(await cache.statistics.diskBytes == 0)
        #expect(await cache.statistics.memoryBytes == 0)
    }
}
