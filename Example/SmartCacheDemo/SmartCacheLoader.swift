import Foundation
import SmartCache
import UIKit

actor SmartCacheLoader: ImageLoading{
    private let cache: SmartCache<Int, CachedImage>
    private var statistics = LoaderReport()

    init(memoryLimit: Int, compressing: Bool){
        cache = SmartCache(configuration: .memoryOnly(limit: memoryLimit, compressing: compressing))
    }

    func image(for message: ChatMessage) async -> UIImage{
        let cached = try? await cache.value(for: message.id){
            let loaded = await PhotoSource.load(message)
            await self.record(loaded, remote: message.isRemote)
            return CachedImage(loaded.image, compressionQuality: 0.8)
        }

        return cached?.image ?? Conversation.drawPlaceholder(for: message)
    }

    private func record(_ loaded: LoadedPhoto, remote: Bool){
        statistics.loads += 1
        statistics.waitedSeconds += loaded.seconds
        if remote{
            statistics.remoteLoads += 1
        }
        if loaded.usedFallback{
            statistics.offlineFallbacks += 1
        }
    }

    func cachedImage(for message: ChatMessage) async -> UIImage?{
        await cache.value(for: message.id)?.image
    }

    func report() async -> LoaderReport{
        var merged = statistics
        let cacheStatistics = await cache.statistics
        merged.hits = cacheStatistics.hits
        merged.memoryBytes = cacheStatistics.memoryBytes

        var decoded = 0
        var compressed = 0
        for message in Conversation.messages{
            switch await cache.tier(of: message.id){
            case .memory: decoded += 1
            case .compressed: compressed += 1
            default: break
            }
        }
        merged.decodedEntries = decoded
        merged.compressedEntries = compressed

        return merged
    }
}
