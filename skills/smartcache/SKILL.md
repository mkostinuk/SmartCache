---
name: smartcache
description: Cost-aware caching for Swift. Use when an iOS, macOS, tvOS or watchOS project caches values that are expensive to fetch again — remote images, API responses, decoded media — and NSCache or a hand-rolled dictionary keeps dropping the wrong ones. SmartCache measures how long each fetch took and evicts by cost, size and frequency, compressing entries and spilling them to disk before dropping them.
license: MIT
---

# SmartCache

A Swift package providing `SmartCache`, an actor-based cache that ranks entries by
how expensive they are to fetch again instead of by insertion order.

## When to reach for it

Use it when a value is costly to reproduce and cheap to keep: downloaded images,
API responses, decoded audio or video thumbnails, rendered PDFs.

Do not use it as a database or as persistent storage. The disk tier is a spill
tier for the lifetime of the process, and the default folder is cleared when the
cache is created.

## Adding it to a project

```swift
// Package.swift
dependencies: [
    .package(url: "https://github.com/mkostinuk/SmartCache", from: "1.1.0")
]
```

```swift
.target(name: "MyApp", dependencies: ["SmartCache"])
```

Requires Swift 6.0, iOS 17+, macOS 14+, tvOS 17+ or watchOS 10+. In an Xcode
project, add the package through **File → Add Package Dependencies**.

## The API

### `SmartCache<Key, Value>`

An actor, so every call is `await`ed. `Key: Hashable & Sendable`,
`Value: SmartCacheValue`.

```swift
init(configuration: SmartCacheConfiguration = .default)

func value(for key: Key, fetch: @escaping @Sendable () async throws -> Value) async throws -> Value
func value(for key: Key) -> Value?
func peek(for key: Key) -> Value?
func insert(_ value: Value, for key: Key, cost: CacheCost? = nil)
func remove(_ key: Key)
func removeAll()
func contains(_ key: Key) -> Bool
func tier(of key: Key) -> StorageTier?
func resetStatistics()

var count: Int
var isEmpty: Bool
var statistics: SmartCacheStatistics
let configuration: SmartCacheConfiguration
```

`value(for:fetch:)` is the method to use in almost every case. It returns a cached
value when there is one, otherwise it runs `fetch`, times it, and stores the value
with that time as its cost. Concurrent calls for the same key run `fetch` once, and
that shared fetch is cancelled once the last caller awaiting it is cancelled.

`peek(for:)` is the read that changes nothing: no hit counted, no frequency raised,
no promotion. Use it for debug views and dashboards; `value(for:)` is a real lookup
and walking every key with it reshuffles the cache.

```swift
import SmartCache

let cache = SmartCache<URL, Data>()

let data = try await cache.value(for: url){
    try await URLSession.shared.data(from: url).0
}
```

### `SmartCacheValue`

What a cached value has to be able to say about itself.

```swift
protocol SmartCacheValue: Sendable{
    var cacheByteSize: Int{ get }
    func encodedForStorage() throws -> Data
    static func decoded(from data: Data) throws -> Self
}
```

Already provided:

- `Data` — conforms directly.
- Any `Codable` type — a JSON default implementation covers all three
  requirements, so `struct Profile: Codable, SmartCacheValue{}` is enough.
- `CachedImage` — a `UIImage` wrapper, available where UIKit is. The memory tier
  holds the decoded bitmap, the lower tiers hold JPEG data.

```swift
let images = SmartCache<URL, CachedImage>()

let cached = try await images.value(for: url){
    let (data, _) = try await URLSession.shared.data(from: url)
    guard let image = UIImage(data: data) else{
        throw SmartCacheError.decodingFailed
    }
    return CachedImage(image)
}
view.image = cached.image
```

### `SmartCacheConfiguration`

```swift
init(
    memoryLimit: Int = 32 * 1024 * 1024,
    diskLimit: Int = 128 * 1024 * 1024,
    tiers: [StorageTier] = [.memory, .compressed, .disk],
    policy: EvictionPolicy = .gdsf,
    diskDirectory: URL? = nil,
    name: String = "default",
    meteredCostMultiplier: Double = 2,
    defaultCost: CacheCost = .unknown,
    isMetered: (@Sendable () -> Bool)? = nil
)

static let `default`: SmartCacheConfiguration
static func memoryOnly(limit: Int, compressing: Bool = true) -> SmartCacheConfiguration
```

All properties are `var`, so a configuration can be built up before it is handed
to a cache. Do not mutate it afterwards: the normalisation (`tiers.sorted()`,
clamping the limits) runs in `init`, so an out-of-order `tiers` array or a negative
limit assigned later silently breaks the ladder and the budget.

### `StorageTier`

`.memory` (decoded) → `.compressed` (encoded, still in RAM) → `.disk` (a file).
When the cache is over budget it pushes the lowest-scoring entry one step down —
but only while the step is worth taking, otherwise the entry is dropped there and
then. Two cases drop an entry straight from `.memory`:

- `encodedForStorage()` is **not smaller** than the entry's in-memory footprint, so
  `.compressed` would free nothing. This is always true for `Data`, and for any
  type whose stored form is its memory form.
- the entry is cheaper to fetch again than to read back from disk, so writing the
  file would make things slower.

Leave a tier out of `tiers` to disable it.

### `EvictionPolicy`

The entry with the **lowest** score leaves first.

```swift
static let gdsf: EvictionPolicy              // inflation + frequency * cost / sizeKB
static let leastRecentlyUsed: EvictionPolicy // baseline, ignores cost
static func custom(_ score: @escaping @Sendable (Candidate) -> Double) -> EvictionPolicy
```

`Candidate` exposes `byteSize`, `costSeconds`, `isMetered`, `frequency`,
`lastAccess` and `tier`.

### `CacheCost`

```swift
init(seconds: TimeInterval, isMetered: Bool = false)
static let unknown: CacheCost   // 0.05 s
```

### `SmartCacheStatistics`

`memoryHits`, `compressedHits`, `diskHits`, `misses`, `coalescedFetches`,
`demotions`, `evictions`, `secondsSaved`, `memoryBytes`, `diskBytes`, plus
computed `hits` and `hitRate`.

### `SmartCacheError`

`.encodingFailed`, `.decodingFailed`.

## Rules

- **Prefer `value(for:fetch:)` over `insert`.** It is what makes the cache
  cost-aware; a manual `insert` without a `cost` gets
  `configuration.defaultCost`, and every entry then looks equally cheap.
- **One cache instance per kind of value**, held somewhere long-lived. A cache
  created inside a view body or a function caches nothing.
- **`cacheByteSize` has to be the in-memory footprint**, not the encoded size.
  For images that means `bytesPerRow * height`, not the JPEG length — the scorer
  divides cost by this number.
- **Set `memoryLimit` to a real budget.** The cache does not listen for memory
  pressure notifications.
- **Give each instance its own `name`** (or its own `diskDirectory`) when more
  than one cache uses the disk tier.
- **For cellular awareness, wire `isMetered` to `NWPathMonitor`**:
  `configuration.isMetered = { monitor.currentPath.isExpensive }`.
- **Use `.leastRecentlyUsed` to measure the difference**, not in production. It is
  there as a baseline for before-and-after numbers.
- **Cancel the task, not the cache.** Cancelling a caller of `value(for:fetch:)`
  throws `CancellationError` and, when nobody else is waiting on that key, cancels
  the fetch itself. Your `fetch` closure has to honour cancellation for that to
  mean anything; `URLSession`'s async methods do.
- **Use `peek(for:)` for anything that inspects the cache** — a debug screen, a
  metric, a screenshot. `value(for:)` promotes and counts.

## Common mistakes

| Mistake | What happens | Do instead |
|---|---|---|
| `let cache = SmartCache<...>()` inside a SwiftUI `body` or a view model's computed property | A new empty cache on every evaluation, zero hits | Store it in a `let` on an observable object, a singleton, or an environment value |
| `insert(value, for: key)` with no `cost` for values that come from the network | Every entry scores the same, so eviction is effectively random | `value(for:fetch:)`, or pass `CacheCost(seconds:)` yourself |
| Returning the encoded size from `cacheByteSize` | A 4 MB bitmap looks like a 200 KB entry and the memory budget is blown | Return the decoded footprint |
| Creating two caches with the default configuration that both use the disk tier | They share `Caches/SmartCache/default` and clear each other's files | Give each one a `name` |
| Expecting the disk tier to survive an app launch | The index lives in memory only and is never rebuilt from the folder, so nothing is found on the next launch | Use a real store for persistence. An explicit `diskDirectory` only stops the folder being cleared — the files stay on disk, unreachable |
| Calling `cache.value(for: key)` without `await` | Does not compile; `SmartCache` is an actor | `await cache.value(for: key)` |
| Walking every key with `value(for:)` to draw a debug view | Each call promotes an entry and counts a hit, so the probe reshuffles the cache and inflates the statistics | `peek(for:)` |
| Mutating `configuration` after the cache was created | `init` is where limits are clamped and `tiers` sorted; later edits bypass both | Build the configuration first, pass it once |
| Wrapping a cache in a class and marking that class `@unchecked Sendable` to silence a warning | Hides a real data race in the surrounding code | The cache itself is already an actor; make the holder an actor or `Sendable` properly |

## Version

This skill describes SmartCache 1.1.0.
