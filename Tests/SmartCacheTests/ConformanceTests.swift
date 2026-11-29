import Foundation
import Testing
@testable import SmartCache

@Suite("Conformances")
struct ConformanceTests{

    struct Profile: Codable, SmartCacheValue, Equatable{
        let id: Int
        let name: String
    }

    @Test("Data reports its own length as its footprint")
    func dataReportsItsLength(){
        #expect(Data(repeating: 0, count: 300).cacheByteSize == 300)
        #expect(Data().cacheByteSize == 0)
    }

    @Test("A Codable value stores itself as JSON")
    func codableRoundTrip() throws{
        let profile = Profile(id: 7, name: "max")
        let data = try profile.encodedForStorage()

        #expect(try Profile.decoded(from: data) == profile)
        #expect(profile.cacheByteSize == data.count)
    }

    @Test("A Codable value survives a trip to the disk tier")
    func codableSurvivesTheDiskTier() async{
        let configuration = SmartCacheConfiguration(
            memoryLimit: 1,
            diskLimit: 1024 * kilobyte,
            tiers: [.memory, .disk],
            diskDirectory: temporaryDirectory()
        )
        let cache = SmartCache<String, Profile>(configuration: configuration)

        await cache.insert(Profile(id: 7, name: "max"), for: "me", cost: CacheCost(seconds: 1))

        #expect(await cache.tier(of: "me") == .disk)
        #expect(await cache.value(for: "me") == Profile(id: 7, name: "max"))
    }
}
