import Foundation

extension SmartCache{

    func enforceLimits(){
        while memoryBytes > configuration.memoryLimit{
            guard let key = lowestScoreKey() else{
                break
            }
            let before = memoryBytes
            demoteOrEvict(key)
            if memoryBytes >= before{
                break
            }
        }
    }

    func lowestScoreKey() -> Key?{
        var best: (key: Key, score: Double)?

        for (key, entry) in entries{
            guard entry.memoryBytes > 0 else{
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
            byteSize: max(1, entry.memoryBytes),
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
        inflation = score(for: entry)

        guard let next = nextTier(after: entry.tier) else{
            remove(key, countingAsEviction: true)
            return
        }

        switch next{
        case .compressed:
            guard case .value(let value) = entry.payload,
                  let data = try? value.encodedForStorage(),
                  data.count < entry.memoryBytes else{
                remove(key, countingAsEviction: true)
                return
            }
            var updated = entry
            updated.payload = .data(data)
            updated.tier = .compressed
            updated.memoryBytes = data.count
            memoryBytes += data.count - entry.memoryBytes
            entries[key] = updated
            counters.demotions += 1

        case .memory, .disk:
            remove(key, countingAsEviction: true)
        }
    }

    func nextTier(after tier: StorageTier) -> StorageTier?{
        configuration.tiers.first{ $0 > tier }
    }

    func remove(_ key: Key, countingAsEviction: Bool){
        guard let entry = entries.removeValue(forKey: key) else{
            return
        }
        memoryBytes -= entry.memoryBytes

        if countingAsEviction{
            counters.evictions += 1
        }
    }
}
