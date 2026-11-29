import Foundation

/// Limits and rules one ``SmartCache`` instance runs by.
public struct SmartCacheConfiguration: Sendable{
    /// How many bytes may be held in memory, across the decoded and compressed tiers.
    public var memoryLimit: Int

    /// Tiers the cache is allowed to use, fastest first.
    ///
    /// Drop ``StorageTier/compressed`` if encoding your values is expensive
    /// enough that you would rather refetch them.
    public var tiers: [StorageTier]

    /// Decides which entry leaves when the cache is over budget.
    public var policy: EvictionPolicy

    /// How much more a value fetched over a metered connection is worth.
    public var meteredCostMultiplier: Double

    /// Refetch cost assumed for values inserted without one.
    public var defaultCost: CacheCost

    /// Creates a configuration.
    /// - Parameters:
    ///   - memoryLimit: How many bytes the cache may hold in memory.
    ///   - tiers: Tiers the cache may use; an empty list falls back to decoded memory only.
    ///   - policy: Which entry leaves first; ``EvictionPolicy/gdsf`` by default.
    ///   - meteredCostMultiplier: How much more a metered fetch is worth.
    ///   - defaultCost: Refetch cost assumed for values inserted without one.
    public init(
        memoryLimit: Int = 32 * 1024 * 1024,
        tiers: [StorageTier] = [.memory, .compressed],
        policy: EvictionPolicy = .gdsf,
        meteredCostMultiplier: Double = 2,
        defaultCost: CacheCost = .unknown
    ){
        self.memoryLimit = max(0, memoryLimit)
        self.tiers = tiers.isEmpty ? [.memory] : tiers.sorted()
        self.policy = policy
        self.meteredCostMultiplier = max(1, meteredCostMultiplier)
        self.defaultCost = defaultCost
    }

    /// Thirty-two megabytes in memory, compressing before dropping, ranked by ``EvictionPolicy/gdsf``.
    public static let `default` = SmartCacheConfiguration()

    /// A cache that only ever uses memory.
    /// - Parameters:
    ///   - limit: Byte budget for memory.
    ///   - compressing: Whether values may be kept as encoded data before being dropped.
    public static func memoryOnly(limit: Int, compressing: Bool = true) -> SmartCacheConfiguration{
        SmartCacheConfiguration(
            memoryLimit: limit,
            tiers: compressing ? [.memory, .compressed] : [.memory]
        )
    }
}
