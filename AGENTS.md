# Working on SmartCache

Instructions for AI agents changing this package. If you only want to *use* the
package, read `skills/smartcache/SKILL.md` instead.

## Build and test

```bash
swift build          # must finish with zero warnings
swift test           # swift-testing, 37 tests
```

SwiftLint runs as a build tool plugin on every `swift build`, so a lint violation
shows up as a build warning and an `error`-severity rule fails the build. Rules
live in `.swiftlint.yml`.

`swift build` targets macOS, where `Conformances/CachedImage.swift` is behind
`#if canImport(UIKit)` and is therefore never compiled. After touching it, build
for iOS as well, or the file is shipped unchecked:

```bash
xcodebuild -scheme SmartCache -destination 'generic/platform=iOS Simulator' \
    -skipPackagePluginValidation -skipMacroValidation build
```

## Layout

| Path | What is there |
|---|---|
| `Sources/SmartCache/SmartCache.swift` | the actor: lookups, fetching, promotion, public API |
| `Sources/SmartCache/SmartCache+Budgets.swift` | scoring, demotion, eviction, the two budgets |
| `Sources/SmartCache/EvictionPolicy.swift` | GDSF, LRU, custom scoring |
| `Sources/SmartCache/CacheEntry.swift` | internal entry, not public |
| `Sources/SmartCache/DiskStore.swift` | the disk tier, plain `FileManager` |
| `Sources/SmartCache/FetchCrowd.swift` | lock-guarded waiter count behind fetch cancellation |
| `Sources/SmartCache/Conformances/` | `Data`, `Codable`, `CachedImage` |
| `Tests/SmartCacheTests/` | vocabulary, store, eviction, tier ladder, fetching, conformances |
| `Example/` | the demo app, three cache modes on one screen |
| `skills/smartcache/SKILL.md` | the Agent Skill for users of the package |

## Code style

- Opening brace attaches to the declaration with no space: `func load(){`,
  `} else{`. The `opening_brace` lint rule is disabled for this reason, so do not
  "fix" the style.
- Every `public` symbol carries a `///` doc comment. This is checked by hand, so
  add one when you add a symbol.
- No explanatory comments inside function bodies unless the code is genuinely
  surprising; name things instead. There are currently none.
- `guard` with the early return on its own lines, not a one-liner.
- Keep `CacheEntry`, `DiskStore` and everything else internal unless a user of
  the package needs it.

## Rules that are easy to break

- **The budget counters must stay in sync.** `memoryBytes` and `diskBytes` are
  updated by hand in `insert`, `promote`, `demoteOrEvict`, `moveToDisk` and
  `remove`. Any new path that moves an entry has to update both.
- **`enforceLimits()` must make progress.** Every iteration has to reduce the
  budget it is enforcing, otherwise the loop spins. This is a real risk, not a
  theoretical one: demoting an entry whose encoded form is no smaller frees
  nothing, which is why that case falls through to `moveToDisk` and why both
  loops carry a `before` guard. Entries of zero size are skipped by
  `lowestScoreKey(onMemoryTiers:)` for the same reason.
- **`inflation` has two halves, and mixing them up silently disables aging.**
  The global floor rises when an entry *leaves* a tier
  (`inflation = max(inflation, score(for: entry))`), and every entry carries a
  *stamp* of the floor as it was when that entry was last written or read.
  `score(for:)` must pass `entry.inflation`, never the global value: the same
  global number added to every candidate cancels out in the comparison and ages
  nothing at all. `EvictionTests.inflationAgesOutAStaleFavourite` is the test
  that catches it.
- **The floor must never fall.** Memory and disk are two separate pools scanned
  by two separate loops but share one floor, so a disk victim can score below a
  floor memory just raised. Hence `max`, not plain assignment.
- **Do not hold the actor across a fetch.** The fetch closure runs in a detached
  task so that its measured time is the network time, not actor contention, and
  so that concurrent fetches are not serialised by the actor.
- **`running[key]` must be set before the first `await`.** Otherwise two callers
  both miss, both start a fetch, and request coalescing quietly stops working.
- **A cancelled caller must not cancel a fetch others still want.** `FetchCrowd`
  counts the callers awaiting a key; the cancellation handler cancels the shared
  task only when it was the last one. The handler runs outside the actor, which
  is why the count is a lock and not actor state.
- **`peek(for:)` must stay side-effect free.** It is what the demo and any debug
  view use to show the cache without reshaping it: no hit counted, no frequency
  raised, no promotion, no `enforceLimits()`.

## When the public API changes

Update, in the same change:

1. the `///` comments,
2. `README.md`,
3. `skills/smartcache/SKILL.md` — the skill has to describe the API that exists,
   including the version line at its end,
4. the version tag, following semantic versioning.

Validate the skill afterwards:

```bash
pip install skills-ref
agentskills validate skills/smartcache
```
