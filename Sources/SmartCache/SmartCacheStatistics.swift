import Foundation

/// What the cache did since it was created.
public struct SmartCacheStatistics: Sendable, Equatable{
    /// Lookups served straight from the decoded tier.
    public var memoryHits = 0
    /// Lookups served from in-memory encoded data.
    public var compressedHits = 0
    /// Lookups served from a file.
    public var diskHits = 0
    /// Lookups that had to run the fetch closure.
    public var misses = 0
    /// Fetches that were skipped because an identical fetch was already running.
    public var coalescedFetches = 0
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

    /// Share of lookups that were served by the cache, from `0` to `1`.
    ///
    /// Only ``hits`` and ``misses`` count. A lookup that joined a fetch already
    /// in flight is neither, so a burst of concurrent lookups for one cold key
    /// reports a low rate even though the network saw a single request.
    public var hitRate: Double{
        let total = hits + misses
        guard total > 0 else{
            return 0
        }
        return Double(hits) / Double(total)
    }
}
