import Foundation

extension SmartCache{

    func enforceLimits(){
        while memoryBytes > configuration.memoryLimit{
            guard let key = lowestScoreKey(onMemoryTiers: true) else{
                break
            }
            let before = memoryBytes
            demoteOrEvict(key)
            if memoryBytes >= before{
                break
            }
        }

        while diskBytes > configuration.diskLimit{
            guard let key = lowestScoreKey(onMemoryTiers: false) else{
                break
            }
            let before = diskBytes
            if let entry = entries[key]{
                inflation = max(inflation, score(for: entry))
            }
            remove(key, countingAsEviction: true)
            if diskBytes >= before{
                break
            }
        }
    }

    func lowestScoreKey(onMemoryTiers: Bool) -> Key?{
        var best: (key: Key, score: Double)?

        for (key, entry) in entries{
            guard entry.tier.usesMemoryBudget == onMemoryTiers else{
                continue
            }
            let bytes = onMemoryTiers ? entry.memoryBytes : entry.diskBytes
            guard bytes > 0 else{
                continue
            }
            let value = score(for: entry)
            if let current = best{
                if value < current.score{
                    best = (key, value)
                }
            } else{
                best = (key, value)
            }
        }

        return best?.key
    }

    func score(for entry: CacheEntry<Value>) -> Double{
        let weighted = entry.cost.isMetered
            ? entry.cost.seconds * configuration.meteredCostMultiplier
            : entry.cost.seconds
        let candidate = EvictionPolicy.Candidate(
            byteSize: max(1, entry.tier.usesMemoryBudget ? entry.memoryBytes : entry.diskBytes),
            costSeconds: weighted,
            isMetered: entry.cost.isMetered,
            frequency: entry.frequency,
            lastAccess: entry.lastAccess,
            tier: entry.tier
        )
        return configuration.policy.score(candidate, entry.inflation)
    }

    func demoteOrEvict(_ key: Key){
        guard let entry = entries[key] else{
            return
        }
        inflation = max(inflation, score(for: entry))

        guard let next = nextTier(after: entry.tier) else{
            remove(key, countingAsEviction: true)
            return
        }

        switch next{
        case .compressed:
            guard case .value(let value) = entry.payload,
                  let data = try? value.encodedForStorage(),
                  data.count < entry.memoryBytes else{
                moveToDisk(key)
                return
            }
            var updated = entry
            updated.payload = .data(data)
            updated.tier = .compressed
            updated.memoryBytes = data.count
            memoryBytes += data.count - entry.memoryBytes
            entries[key] = updated
            counters.demotions += 1

        case .memory:
            remove(key, countingAsEviction: true)

        case .disk:
            moveToDisk(key)
        }
    }

    func moveToDisk(_ key: Key){
        guard let entry = entries[key],
              let disk,
              configuration.tiers.contains(.disk),
              configuration.diskLimit > 0,
              entry.cost.seconds > diskReadSeconds else{
            remove(key, countingAsEviction: true)
            return
        }

        let data: Data
        switch entry.payload{
        case .value(let value):
            guard let encoded = try? value.encodedForStorage() else{
                remove(key, countingAsEviction: true)
                return
            }
            data = encoded
        case .data(let stored):
            data = stored
        case .file:
            return
        }

        guard data.count <= configuration.diskLimit, let url = try? disk.write(data) else{
            remove(key, countingAsEviction: true)
            return
        }

        var updated = entry
        updated.payload = .file(url)
        updated.tier = .disk
        updated.memoryBytes = 0
        updated.diskBytes = data.count
        memoryBytes -= entry.memoryBytes
        diskBytes += data.count
        entries[key] = updated
        counters.demotions += 1
    }

    func nextTier(after tier: StorageTier) -> StorageTier?{
        configuration.tiers.first{ $0 > tier }
    }

    func remove(_ key: Key, countingAsEviction: Bool){
        guard let entry = entries.removeValue(forKey: key) else{
            return
        }
        if case .file(let url) = entry.payload{
            disk?.remove(url)
        }
        memoryBytes -= entry.memoryBytes
        diskBytes -= entry.diskBytes

        if countingAsEviction{
            counters.evictions += 1
        }
    }
}
