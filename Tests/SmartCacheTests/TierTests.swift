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
}
