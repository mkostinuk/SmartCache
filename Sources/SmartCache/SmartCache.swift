import Foundation

/// A cache that keeps track of what each value cost to obtain.
///
/// Every entry carries a ``CacheCost`` — how long a refetch would take — and
/// the number of times it has been read. When the cache runs out of budget it
/// ranks entries by cost, size and use through an ``EvictionPolicy``, so an
/// image that takes two seconds to download again outlives one that takes five
/// milliseconds to read from disk.
///
/// Eviction is not a yes-or-no decision either. Before an entry is dropped it
/// is pushed down the ``StorageTier`` ladder: decoded in memory, encoded in
/// memory, a file on disk, gone. For decoded images that ladder is worth a lot
/// of memory.
///
/// The ladder is cost-aware too: an entry that is cheaper to fetch again than
/// to read back from disk is dropped instead of being written out.
///
/// ```swift
/// let cache = SmartCache<String, Data>()
/// await cache.insert(payload, for: "profile", cost: CacheCost(seconds: 0.4))
/// let cached = await cache.value(for: "profile")
/// ```
///
/// The type is an `actor`, so concurrent lookups and inserts are safe without
/// any locking on the caller's side.
public actor SmartCache<Key: Hashable & Sendable, Value: SmartCacheValue>{
    /// Limits and rules this instance runs by.
    public let configuration: SmartCacheConfiguration

    var entries: [Key: CacheEntry<Value>] = [:]
    var counters = SmartCacheStatistics()
    var inflation: Double = 0
    var memoryBytes = 0
    var diskBytes = 0
    var diskReadSeconds: TimeInterval = 0.005
    var diskReadSamples = 0
    let disk: DiskStore?

    /// Creates a cache.
    /// - Parameter configuration: Limits and rules; ``SmartCacheConfiguration/default`` allows 32 MB in memory.
    public init(configuration: SmartCacheConfiguration = .default){
        self.configuration = configuration

        var store: DiskStore?
        if configuration.tiers.contains(.disk), configuration.diskLimit > 0{
            let url = configuration.diskDirectory ?? DiskStore.defaultDirectory(name: configuration.name)
            if let url{
                let candidate = DiskStore(directory: url)
                candidate.prepare(clearing: configuration.diskDirectory == nil)
                store = candidate
            }
        }
        self.disk = store
    }

    // MARK: - Reading

    /// Returns the cached value, or `nil` on a miss.
    /// - Parameter key: Key to look up.
    public func value(for key: Key) -> Value?{
        read(key)
    }

    /// Whether the key is cached.
    /// - Parameter key: Key to look up.
    public func contains(_ key: Key) -> Bool{
        entries[key] != nil
    }

    /// How many entries are cached.
    public var count: Int{
        entries.count
    }

    /// Whether the cache holds nothing at all.
    public var isEmpty: Bool{
        entries.isEmpty
    }

    /// The tier the key currently sits on, or `nil` if it is not cached.
    /// - Parameter key: Key to look up.
    public func tier(of key: Key) -> StorageTier?{
        entries[key]?.tier
    }

    /// What the cache did since it was created, or since the last ``resetStatistics()``.
    public var statistics: SmartCacheStatistics{
        var snapshot = counters
        snapshot.memoryBytes = memoryBytes
        snapshot.diskBytes = diskBytes
        return snapshot
    }

    /// Zeroes the counters without touching the cached values.
    public func resetStatistics(){
        counters = SmartCacheStatistics()
    }

    // MARK: - Writing

    /// Caches a value you already have.
    /// - Parameters:
    ///   - value: Value to cache.
    ///   - key: Key to cache it under.
    ///   - cost: What a refetch would cost; ``SmartCacheConfiguration/defaultCost`` when omitted.
    public func insert(_ value: Value, for key: Key, cost: CacheCost? = nil){
        remove(key, countingAsEviction: false)

        let size = max(1, value.cacheByteSize)
        entries[key] = CacheEntry(
            payload: .value(value),
            tier: .memory,
            memoryBytes: size,
            diskBytes: 0,
            decodedBytes: size,
            cost: cost ?? configuration.defaultCost,
            frequency: 1,
            lastAccess: Date(),
            inflation: inflation
        )
        memoryBytes += size

        if configuration.tiers.first != .memory{
            demoteOrEvict(key)
        }
        enforceLimits()
    }

    /// Drops the entry for a key.
    /// - Parameter key: Key to drop.
    public func remove(_ key: Key){
        remove(key, countingAsEviction: false)
    }

    /// Drops every entry.
    public func removeAll(){
        entries.removeAll()
        memoryBytes = 0
        diskBytes = 0
        inflation = 0
        disk?.clear()
    }

    // MARK: - Hits

    private func read(_ key: Key) -> Value?{
        guard let entry = entries[key] else{
            return nil
        }

        switch entry.payload{
        case .value(let value):
            counters.memoryHits += 1
            counters.secondsSaved += entry.cost.seconds
            touch(key)
            return value

        case .data(let data):
            guard let value = try? Value.decoded(from: data) else{
                remove(key, countingAsEviction: true)
                return nil
            }
            counters.compressedHits += 1
            counters.secondsSaved += entry.cost.seconds
            promote(key, to: value)
            return value

        case .file(let url):
            guard let disk else{
                remove(key, countingAsEviction: true)
                return nil
            }
            let clock = ContinuousClock()
            let start = clock.now
            guard let data = try? disk.read(url), let value = try? Value.decoded(from: data) else{
                remove(key, countingAsEviction: true)
                return nil
            }
            recordDiskRead((clock.now - start).seconds)
            counters.diskHits += 1
            counters.secondsSaved += max(0, entry.cost.seconds - diskReadSeconds)
            promote(key, to: value)
            return value
        }
    }

    private func touch(_ key: Key){
        guard var entry = entries[key] else{
            return
        }
        entry.frequency += 1
        entry.lastAccess = Date()
        entry.inflation = inflation
        entries[key] = entry
    }

    private func promote(_ key: Key, to value: Value){
        guard var entry = entries[key] else{
            return
        }

        entry.frequency += 1
        entry.lastAccess = Date()
        entry.inflation = inflation

        let canHoldDecoded = configuration.tiers.contains(.memory) && entry.decodedBytes <= configuration.memoryLimit
        guard canHoldDecoded else{
            entries[key] = entry
            return
        }

        if case .file(let url) = entry.payload{
            disk?.remove(url)
            diskBytes -= entry.diskBytes
            entry.diskBytes = 0
        }

        memoryBytes -= entry.memoryBytes
        entry.payload = .value(value)
        entry.tier = .memory
        entry.memoryBytes = entry.decodedBytes
        memoryBytes += entry.decodedBytes
        entries[key] = entry

        enforceLimits()
    }

    private func recordDiskRead(_ seconds: TimeInterval){
        diskReadSamples += 1
        let weight = 1.0 / Double(min(diskReadSamples, 20))
        diskReadSeconds += (seconds - diskReadSeconds) * weight
    }
}

extension Duration{
    var seconds: Double{
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
