import Foundation

/// What the cache did since it was created.
public struct SmartCacheStatistics: Sendable, Equatable{
    /// Lookups served straight from the decoded tier.
    public var memoryHits = 0
    /// Lookups served from in-memory encoded data.
    public var compressedHits = 0
    /// Lookups served from a file.
    public var diskHits = 0
    /// Entries that were pushed to a slower tier instead of being dropped.
    public var demotions = 0
    /// Entries that were dropped to stay inside the budget.
    public var evictions = 0
    /// Refetch time avoided by hits, in seconds.
    public var secondsSaved: TimeInterval = 0
    /// Bytes currently held in memory.
    public var memoryBytes = 0
    /// Bytes currently held on disk.
    public var diskBytes = 0

    /// Creates empty statistics.
    public init(){}

    /// Hits across every tier.
    public var hits: Int{
        memoryHits + compressedHits + diskHits
    }
}
