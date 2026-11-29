import Foundation

struct CacheEntry<Value: SmartCacheValue>{
    enum Payload{
        case value(Value)
        case data(Data)
    }

    var payload: Payload
    var tier: StorageTier
    var memoryBytes: Int
    var decodedBytes: Int
    var cost: CacheCost
    var frequency: Int
    var lastAccess: Date
    var inflation: Double
}
