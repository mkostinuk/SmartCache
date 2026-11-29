import Foundation
import Testing
@testable import SmartCache

@Suite("Cancellation and probing")
struct CancellationTests{

    @Test("Cancelling the only caller cancels the fetch and caches nothing")
    func cancellingTheOnlyCallerStopsTheFetch() async{
        let cache = SmartCache<String, Blob>(configuration: .memoryOnly(limit: 1024 * kilobyte))
        let started = CallCounter()

        let caller = Task{
            try await cache.value(for: "slow"){
                await started.bump()
                try await Task.sleep(for: .seconds(5))
                return Blob(byteSize: kilobyte, marker: 1)
            }
        }

        while await started.isIdle{
            await Task.yield()
        }
        caller.cancel()

        await #expect(throws: CancellationError.self){
            _ = try await caller.value
        }
        #expect(await cache.contains("slow") == false)
    }

    @Test("One caller leaving does not cancel a fetch others are waiting on")
    func oneLeavingDoesNotStopTheOthers() async throws{
        let cache = SmartCache<String, Blob>(configuration: .memoryOnly(limit: 1024 * kilobyte))
        let started = CallCounter()

        let fetch: @Sendable () async throws -> Blob = {
            await started.bump()
            try await Task.sleep(for: .milliseconds(300))
            return Blob(byteSize: kilobyte, marker: 9)
        }

        let stayer = Task{ try await cache.value(for: "shared", fetch: fetch) }
        while await started.isIdle{
            await Task.yield()
        }

        let leaver = Task{ try await cache.value(for: "shared", fetch: fetch) }
        try await Task.sleep(for: .milliseconds(30))
        leaver.cancel()

        let value = try await stayer.value
        #expect(value.marker == 9)
        #expect(await started.count == 1)
        #expect(await cache.contains("shared"))
    }

    @Test("peek returns the value without promoting it or counting a hit")
    func peekDoesNotDisturbTheCache() async{
        let cache = SmartCache<String, Blob>(configuration: .memoryOnly(limit: 150_000, compressing: true))
        await cache.insert(Blob(byteSize: 100_000, marker: 1), for: "a", cost: CacheCost(seconds: 2))
        await cache.insert(Blob(byteSize: 100_000, marker: 2), for: "b", cost: CacheCost(seconds: 1))
        #expect(await cache.tier(of: "b") == .compressed)

        let seen = await cache.peek(for: "b")

        #expect(seen?.marker == 2)
        #expect(await cache.tier(of: "b") == .compressed)
        #expect(await cache.entries["b"]?.frequency == 1)
        #expect(await cache.statistics.hits == 0)
        #expect(await cache.peek(for: "missing") == nil)
    }
}
