import Foundation

struct CacheEntry<Value: SmartCacheValue>{
    enum Payload{
        case value(Value)
        case data(Data)
        case file(URL)
    }

    var payload: Payload
    var tier: StorageTier
    var memoryBytes: Int
    var diskBytes: Int
    var decodedBytes: Int
    var cost: CacheCost
    var frequency: Int
    var lastAccess: Date
    var inflation: Double
}
