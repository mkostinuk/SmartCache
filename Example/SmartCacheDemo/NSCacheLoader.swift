import Foundation
import UIKit

actor NSCacheLoader: ImageLoading{
    private let cache = NSCache<NSNumber, UIImage>()
    private var statistics = LoaderReport()

    init(memoryLimit: Int){
        cache.totalCostLimit = memoryLimit
    }

    func image(for message: ChatMessage) async -> UIImage{
        let key = NSNumber(value: message.id)

        if let hit = cache.object(forKey: key){
            statistics.hits += 1
            return hit
        }

        let loaded = await PhotoSource.load(message)
        statistics.loads += 1
        statistics.waitedSeconds += loaded.seconds
        if message.isRemote{
            statistics.remoteLoads += 1
        }
        if loaded.usedFallback{
            statistics.offlineFallbacks += 1
        }

        cache.setObject(loaded.image, forKey: key, cost: byteSize(of: loaded.image))
        return loaded.image
    }

    func cachedImage(for message: ChatMessage) async -> UIImage?{
        cache.object(forKey: NSNumber(value: message.id))
    }

    func report() async -> LoaderReport{
        statistics
    }

    private func byteSize(of image: UIImage) -> Int{
        guard let cgImage = image.cgImage else{
            return 1
        }
        return cgImage.bytesPerRow * cgImage.height
    }
}
