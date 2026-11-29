import Foundation

/// Limits and rules one ``SmartCache`` instance runs by.
public struct SmartCacheConfiguration: Sendable{
    /// How many bytes may be held in memory, across the decoded and compressed tiers.
    public var memoryLimit: Int

    /// How many bytes may be held on disk.
    public var diskLimit: Int

    /// Tiers the cache is allowed to use, fastest first.
    ///
    /// Drop ``StorageTier/disk`` for a memory-only cache, or drop
    /// ``StorageTier/compressed`` if encoding your values is expensive enough
    /// that you would rather refetch them.
    public var tiers: [StorageTier]

    /// Folder for the disk tier.
    ///
    /// When `nil`, the cache uses `Caches/SmartCache/<name>` and clears it on
    /// creation, because refetch costs measured in a previous launch are no
    /// longer trustworthy.
    public var diskDirectory: URL?

    /// Name used for the default disk folder and for telling instances apart.
    public var name: String

    /// Decides which entry leaves when the cache is over budget.
    public var policy: EvictionPolicy

    /// How much more a value fetched over a metered connection is worth.
    public var meteredCostMultiplier: Double

    /// Refetch cost assumed for values inserted without one.
    public var defaultCost: CacheCost

    /// Tells the cache whether the current connection is metered.
    ///
    /// Left `nil`, nothing is treated as metered. Wire it to `NWPathMonitor`
    /// if you want cellular downloads to be kept longer.
    public var isMetered: (@Sendable () -> Bool)?

    /// Creates a configuration.
    /// - Parameters:
    ///   - memoryLimit: How many bytes the cache may hold in memory.
    ///   - diskLimit: How many bytes the cache may hold on disk.
    ///   - tiers: Tiers the cache may use; an empty list falls back to decoded memory only.
    ///   - policy: Which entry leaves first; ``EvictionPolicy/gdsf`` by default.
    ///   - diskDirectory: Folder for the disk tier, or `nil` for the default one.
    ///   - name: Name used for the default disk folder.
    ///   - meteredCostMultiplier: How much more a metered fetch is worth.
    ///   - defaultCost: Refetch cost assumed for values inserted without one.
    ///   - isMetered: Tells the cache whether the connection is metered.
    public init(
        memoryLimit: Int = 32 * 1024 * 1024,
        diskLimit: Int = 128 * 1024 * 1024,
        tiers: [StorageTier] = [.memory, .compressed, .disk],
        policy: EvictionPolicy = .gdsf,
        diskDirectory: URL? = nil,
        name: String = "default",
        meteredCostMultiplier: Double = 2,
        defaultCost: CacheCost = .unknown,
        isMetered: (@Sendable () -> Bool)? = nil
    ){
        self.memoryLimit = max(0, memoryLimit)
        self.diskLimit = max(0, diskLimit)
        self.tiers = tiers.isEmpty ? [.memory] : tiers.sorted()
        self.policy = policy
        self.diskDirectory = diskDirectory
        self.name = name
        self.meteredCostMultiplier = max(1, meteredCostMultiplier)
        self.defaultCost = defaultCost
        self.isMetered = isMetered
    }

    /// Thirty-two megabytes in memory, 128 MB on disk, all three tiers, ranked by ``EvictionPolicy/gdsf``.
    public static let `default` = SmartCacheConfiguration()

    /// A cache that only ever uses memory.
    /// - Parameters:
    ///   - limit: Byte budget for memory.
    ///   - compressing: Whether values may be kept as encoded data before being dropped.
    public static func memoryOnly(limit: Int, compressing: Bool = true) -> SmartCacheConfiguration{
        SmartCacheConfiguration(
            memoryLimit: limit,
            diskLimit: 0,
            tiers: compressing ? [.memory, .compressed] : [.memory]
        )
    }
}
