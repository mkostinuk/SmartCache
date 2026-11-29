import Foundation
import SmartCache

/// Thumbnails the feed has already paid for, kept under a fixed memory budget.
///
/// Lookups go through ``SmartCache``, which times every ``PhotoService/load(_:)``
/// call and keeps the entries that were expensive to get. Remote photos cost
/// roughly eighty times what a local one costs, so when the budget is reached
/// the local thumbnails are the ones thrown away: fetching those again is
/// cheaper than the memory they occupy.
public actor ImageStore{
    /// Bytes of decoded thumbnails the store may hold.
    private static let memoryLimit = 8 * 1024 * 1024

    private let cache: SmartCache<Photo, Thumbnail>

    public init(){
        // Decoded bitmap only: `Thumbnail.encodedForStorage()` is the same bitmap
        // with a header, so a compressed tier would re-encode a megabyte to save
        // nothing, and a disk tier would spill that megabyte to a file.
        cache = SmartCache(
            configuration: .memoryOnly(limit: Self.memoryLimit, compressing: false)
        )
    }

    public func thumbnail(for photo: Photo) async throws -> Thumbnail{
        try await cache.value(for: photo){
            try await PhotoService.load(photo)
        }
    }
}

extension Thumbnail: SmartCacheValue{
    /// Bytes this thumbnail occupies while it is held decoded.
    ///
    /// The bitmap plus the JPEG data it carries alongside it, which for a
    /// 600×400 thumbnail is 960 000 + 40 000 bytes. The eviction policy divides
    /// the measured refetch cost by this number, so the two buffers that
    /// actually take up room are the ones counted; the stored width and height
    /// are left out as noise.
    public var cacheByteSize: Int{
        bitmap.count + jpeg.count
    }

    /// Both buffers behind a fixed header: width, height, JPEG length, bitmap length.
    public func encodedForStorage() throws -> Data{
        var data = Data(capacity: Self.headerSize + jpeg.count + bitmap.count)
        for field in [width, height, jpeg.count, bitmap.count]{
            guard let field = UInt32(exactly: field) else{
                throw SmartCacheError.encodingFailed
            }
            withUnsafeBytes(of: field.littleEndian){ data.append(contentsOf: $0) }
        }
        data.append(jpeg)
        data.append(contentsOf: bitmap)
        return data
    }

    public static func decoded(from data: Data) throws -> Thumbnail{
        guard data.count >= headerSize else{
            throw SmartCacheError.decodingFailed
        }
        let header = data.withUnsafeBytes{ buffer in
            (0 ..< 4).map{ index in
                Int(UInt32(littleEndian: buffer.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self)))
            }
        }
        let jpegStart = data.startIndex + headerSize
        let bitmapStart = jpegStart + header[2]
        let end = bitmapStart + header[3]
        guard end == data.endIndex else{
            throw SmartCacheError.decodingFailed
        }
        return Thumbnail(
            width: header[0],
            height: header[1],
            jpeg: data[jpegStart ..< bitmapStart],
            bitmap: [UInt8](data[bitmapStart ..< end])
        )
    }

    /// Four little-endian `UInt32` fields.
    private static var headerSize: Int{ 16 }
}
