import Foundation
import SmartCache

public actor ImageStore{
    private let cache: SmartCache<Photo, Thumbnail>

    /// Creates a store.
    /// - Parameter memoryLimit: Byte budget for decoded thumbnails held in memory.
    public init(memoryLimit: Int = 8 * 1024 * 1024){
        cache = SmartCache(
            configuration: SmartCacheConfiguration(
                memoryLimit: memoryLimit,
                // `.compressed` is left out: a thumbnail is a raw bitmap plus
                // already-compressed JPEG bytes, so its encoded form is never
                // smaller than its footprint and that tier would be skipped
                // anyway. Over budget, an entry goes straight to disk — and
                // only when refetching it costs more than a disk read, so
                // local thumbnails are dropped while remote ones are kept.
                tiers: [.memory, .disk],
                name: "PhotoFeed.thumbnails"
            )
        )
    }

    public func thumbnail(for photo: Photo) async throws -> Thumbnail{
        try await cache.value(for: photo){
            try await PhotoService.load(photo)
        }
    }

    /// Hit rates, evictions and time saved, for tuning the budget.
    public var cacheStatistics: SmartCacheStatistics{
        get async{
            await cache.statistics
        }
    }
}

extension Thumbnail: SmartCacheValue{
    /// Footprint of the thumbnail while it is kept decoded, in bytes: the
    /// bitmap plus the JPEG bytes held alongside it. The eviction policy
    /// divides the measured refetch cost by this number, so it has to be the
    /// in-memory size rather than the size of ``encodedForStorage()``.
    public var cacheByteSize: Int{
        bitmap.count + jpeg.count
    }

    private static let headerSize = 16

    /// Width, height, and the two payload lengths as little-endian `UInt32`,
    /// followed by the JPEG bytes and the bitmap.
    public func encodedForStorage() throws -> Data{
        var data = Data(capacity: Self.headerSize + jpeg.count + bitmap.count)
        for field in [width, height, jpeg.count, bitmap.count]{
            guard let value = UInt32(exactly: field) else{
                throw SmartCacheError.encodingFailed
            }
            withUnsafeBytes(of: value.littleEndian){
                data.append(contentsOf: $0)
            }
        }
        data.append(jpeg)
        data.append(contentsOf: bitmap)
        return data
    }

    public static func decoded(from data: Data) throws -> Thumbnail{
        guard data.count >= headerSize else{
            throw SmartCacheError.decodingFailed
        }

        let fields = data.withUnsafeBytes{ raw in
            (0..<4).map{
                Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self)))
            }
        }
        let jpegCount = fields[2]
        let bitmapCount = fields[3]
        guard data.count == headerSize + jpegCount + bitmapCount else{
            throw SmartCacheError.decodingFailed
        }

        let body = Data(data.dropFirst(headerSize))
        return Thumbnail(
            width: fields[0],
            height: fields[1],
            jpeg: body.prefix(jpegCount),
            bitmap: [UInt8](body.dropFirst(jpegCount))
        )
    }
}
