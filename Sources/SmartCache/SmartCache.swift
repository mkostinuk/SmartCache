import Foundation

/// A cache that decides what to keep by how expensive it is to get back.
///
/// `NSCache` drops whatever it feels like: an image that takes two seconds to
/// download again and an image that takes five milliseconds to read from disk
/// look the same to it. `SmartCache` measures the refetch time itself and
/// ranks entries by cost, size and how often they are used, so the expensive
/// ones survive the longest.
///
/// It also does not treat eviction as a yes-or-no decision. Before an entry is
/// dropped it is pushed down the ``StorageTier`` ladder: decoded in memory,
/// encoded in memory, a file on disk, gone. For decoded images that ladder is
/// worth a lot of memory.
///
/// ```swift
/// let cache = SmartCache<URL, Data>()
///
/// let data = try await cache.value(for: url){
///     try await URLSession.shared.data(from: url).0
/// }
/// ```
///
/// The fetch closure is timed, and that time becomes the entry's
/// ``CacheCost``. Nothing else has to be configured. Two concurrent lookups
/// for the same key run the closure once, and the shared fetch is cancelled
/// when the last caller waiting on it goes away.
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
    var running: [Key: Task<FetchOutcome, Error>] = [:]
    var crowds: [Key: FetchCrowd] = [:]
    let disk: DiskStore?

    struct FetchOutcome: Sendable{
        let value: Value
        let seconds: TimeInterval
    }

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

    /// Returns the cached value, or loads it and caches it with the refetch time it just measured.
    ///
    /// - Parameters:
    ///   - key: Key to look up.
    ///   - fetch: Runs only on a miss. The time it takes becomes the entry's ``CacheCost``.
    /// - Returns: The cached or freshly loaded value.
    /// - Throws: Whatever `fetch` throws.
    public func value(for key: Key, fetch: @escaping @Sendable () async throws -> Value) async throws -> Value{
        if let hit = read(key){
            return hit
        }

        if let inFlight = running[key], let crowd = crowds[key]{
            counters.coalescedFetches += 1
            return try await wait(on: inFlight, with: crowd).value
        }

        let metered = configuration.isMetered?() ?? false
        let task = Task.detached{ () throws -> FetchOutcome in
            let clock = ContinuousClock()
            let start = clock.now
            let value = try await fetch()
            try Task.checkCancellation()
            return FetchOutcome(value: value, seconds: (clock.now - start).seconds)
        }
        let crowd = FetchCrowd()
        running[key] = task
        crowds[key] = crowd

        do{
            let outcome = try await wait(on: task, with: crowd)
            forgetFetch(key)
            counters.misses += 1
            insert(outcome.value, for: key, cost: CacheCost(seconds: outcome.seconds, isMetered: metered))
            return outcome.value
        } catch{
            forgetFetch(key)
            counters.misses += 1
            throw error
        }
    }

    private nonisolated func wait(
        on task: Task<FetchOutcome, Error>,
        with crowd: FetchCrowd
    ) async throws -> FetchOutcome{
        let ticket = crowd.join()
        defer{
            ticket.release()
        }

        return try await withTaskCancellationHandler{
            try await task.value
        } onCancel: {
            if ticket.release(){
                task.cancel()
            }
        }
    }

    private func forgetFetch(_ key: Key){
        running[key] = nil
        crowds[key] = nil
    }

    /// Returns the cached value without loading anything.
    /// - Parameter key: Key to look up.
    /// - Returns: The value, decoded if it was on a lower tier, or `nil` on a miss.
    public func value(for key: Key) -> Value?{
        read(key)
    }

    /// Returns the cached value without promoting it, counting a hit or changing its ranking.
    ///
    /// ``value(for:)`` is a real lookup: it raises the entry's frequency and
    /// pulls it back up the ladder. A debug view or a dashboard that only wants
    /// to show what is cached right now must not do that, so it uses this.
    /// - Parameter key: Key to look up.
    /// - Returns: The value, decoded if it sits on a lower tier, or `nil` on a miss.
    public func peek(for key: Key) -> Value?{
        guard let entry = entries[key] else{
            return nil
        }

        switch entry.payload{
        case .value(let value):
            return value

        case .data(let data):
            return try? Value.decoded(from: data)

        case .file(let url):
            guard let disk, let data = try? disk.read(url) else{
                return nil
            }
            return try? Value.decoded(from: data)
        }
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
        running.removeAll()
        crowds.removeAll()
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
