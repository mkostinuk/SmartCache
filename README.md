# SmartCache

A cache for Swift that decides what to keep by how expensive it is to get back.

`NSCache` drops whatever it feels like. An image that takes two seconds to download
again and an image that takes five milliseconds to read from disk look exactly the
same to it, so the cheap one often survives and the expensive one does not.
SmartCache measures the refetch time itself and ranks entries by cost, size and
how often they are used.

It also does not treat eviction as a yes-or-no decision. Before an entry is thrown
away it is pushed down a ladder of tiers: decoded in memory → encoded in memory →
a file on disk → gone. For decoded images that ladder is worth a lot of memory.

## Features

- **Cost-aware eviction.** GDSF scoring (`inflation + frequency × cost / size`):
  small, expensive and popular entries outlive big, cheap and forgotten ones.
- **Costs are measured, not configured.** `value(for:fetch:)` times your fetch
  closure and stores that time as the entry's cost.
- **Four outcomes instead of two.** Keep decoded, compress, spill to disk, drop.
  An entry walks down the ladder while each step is worth taking, and is dropped
  outright when it is not: encoding that does not shrink the entry is skipped,
  and so is a disk write for something cheaper to refetch than to read back.
- **It knows when disk is pointless.** The cache tracks how long its own disk
  reads take, and an entry cheaper to refetch than to read back is simply dropped.
- **Request coalescing, with cancellation.** Two concurrent lookups for one key
  run the fetch once, and the shared fetch is cancelled when the last caller
  waiting on it goes away — a scrolled-away list keeps nothing alive.
- **Metered connections count double.** Wire `isMetered` to `NWPathMonitor` and
  cellular downloads are kept longer than Wi-Fi ones.
- **Numbers you can show.** `statistics` reports hits per tier, bytes held and
  the refetch seconds your users did not have to wait through.
- **Swappable policy.** `.gdsf`, `.leastRecentlyUsed` as a baseline, or your own
  closure.

## Requirements

| | |
|---|---|
| Swift | 6.0 or newer |
| Platforms | iOS 17+, macOS 14+, tvOS 17+, watchOS 10+ |
| Runtime dependencies | none |
| Build dependencies | SwiftLint, as a build tool plugin. SwiftPM puts it in your dependency graph too, and Xcode asks you to trust the plugin once. |

## Installation

Swift Package Manager. In Xcode: **File → Add Package Dependencies** and paste the
repository URL. Or in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/mkostinuk/SmartCache", from: "1.1.0")
]
```

```swift
.target(name: "MyApp", dependencies: ["SmartCache"])
```

## Usage

### The one method that matters

```swift
import SmartCache

let cache = SmartCache<URL, Data>()

let data = try await cache.value(for: url){
    try await URLSession.shared.data(from: url).0
}
```

The closure runs only on a miss, and the time it takes becomes the entry's cost.
Nothing else has to be set up: a slow endpoint earns its place in the cache, a
fast one does not.

### Images

`CachedImage` wraps a `UIImage` so the cache can measure the decoded bitmap and
store JPEG data on the lower tiers, which is usually five to ten times smaller.

```swift
let images = SmartCache<URL, CachedImage>(
    configuration: SmartCacheConfiguration(memoryLimit: 24 * 1024 * 1024)
)

let cached = try await images.value(for: url){
    let (data, _) = try await URLSession.shared.data(from: url)
    guard let image = UIImage(data: data) else{
        throw SmartCacheError.decodingFailed
    }
    return CachedImage(image)
}

imageView.image = cached.image
```

### Your own types

Conform to `SmartCacheValue`. A `Codable` model needs no implementation at all,
because the protocol has a JSON default:

```swift
struct Profile: Codable, SmartCacheValue{
    let id: UUID
    let name: String
}
```

For anything else, say how big it is and how to encode it:

```swift
struct Waveform: SmartCacheValue{
    let samples: [Float]

    var cacheByteSize: Int{
        samples.count * 4
    }

    func encodedForStorage() throws -> Data{
        samples.withUnsafeBytes{ Data($0) }
    }

    static func decoded(from data: Data) throws -> Waveform{
        Waveform(samples: data.withUnsafeBytes{ Array($0.bindMemory(to: Float.self)) })
    }
}
```

### Configuration

```swift
var configuration = SmartCacheConfiguration(
    memoryLimit: 32 * 1024 * 1024,
    diskLimit: 128 * 1024 * 1024,
    tiers: [.memory, .compressed, .disk],
    policy: .gdsf
)
configuration.meteredCostMultiplier = 3

let cache = SmartCache<String, Data>(configuration: configuration)
```

A cache that never touches the disk:

```swift
let cache = SmartCache<String, Data>(configuration: .memoryOnly(limit: 8 * 1024 * 1024))
```

A policy of your own, where the lowest score leaves first:

```swift
configuration.policy = .custom{ candidate in
    Double(candidate.frequency) / Double(candidate.byteSize)
}
```

### Cellular connections

```swift
let monitor = NWPathMonitor()
monitor.start(queue: .global())

configuration.isMetered = {
    monitor.currentPath.isExpensive
}
```

### Statistics

```swift
let stats = await cache.statistics

print(stats.hitRate)                    // 0.0 ... 1.0
print(stats.secondsSaved)               // refetch time the user never waited for
print(stats.memoryHits, stats.compressedHits, stats.diskHits)
print(stats.demotions, stats.evictions) // pushed down vs actually thrown away
```

`secondsSaved` is the number worth putting on a dashboard: it is the sum of the
measured refetch costs of every hit, minus the disk read time when the hit came
from a file.

To show what is cached without disturbing it, use `peek(for:)`. A normal
`value(for:)` is a real lookup: it raises the entry's frequency and pulls it back
up the ladder, so a debug view that walks every key would reshuffle the cache it
is trying to display.

```swift
let stillHere = await cache.peek(for: key)
```

## What it deliberately does not do

- **The disk tier is not persistent storage.** It is a spill tier for the lifetime
  of the process, and the default folder is cleared when the cache is created,
  because refetch costs measured in a previous launch are no longer trustworthy.
  Pass your own `diskDirectory` if you want the files left alone.
- **It does not watch memory pressure.** Set `memoryLimit` to a budget you are
  comfortable with, or call `removeAll()` from your own warning handler.
- **Disk reads and writes happen on the cache's actor.** Fine for images and JSON,
  not meant for hundreds of megabytes per second.
- **The compressed tier only helps when encoding actually shrinks the value.**
  It is skipped when `encodedForStorage()` is not smaller than the entry's
  in-memory footprint, which is always the case for `Data` and for any type whose
  stored form is its memory form. Such entries go straight to disk, or are
  dropped if a refetch is cheaper than a disk read.

## Example app

`Example/` is one iOS app that runs the same chat screen on `NSCache`, on
SmartCache, and on SmartCache with the compressed tier, all under the same 8 MB
budget. Photos the user sent are read from the device, photos they received are
downloaded over the real network, so the difference in refetch cost is part of
the scenario rather than something the demo invents. See
[Example/README.md](Example/README.md) for the measured numbers.

## For AI agents

The repository ships an [Agent Skill](https://agentskills.io/specification) at
`skills/smartcache/SKILL.md`, so an agent working in a project that depends on
SmartCache can be handed the real API instead of guessing at it.

## Development

See [AGENTS.md](AGENTS.md) for build, test and code style.

```bash
swift build
swift test
```

## License

MIT. See [LICENSE](LICENSE).
